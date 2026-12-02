import CryptoKit
import Foundation
import FutureCommands

/// Lends capabilities to paired borrowers (docs/DESIGN.md, 7): answers each connection, checks who
/// it is, and runs only the calls this device lends that borrower.
public final class RemoteLender: Sendable {
    /// Works out an answer to one call. Throwing sends the error's text back as the reason.
    public typealias Handler = @Sendable (RemoteCall, PairedDevice) async throws -> RemoteResult

    public let identity: DeviceIdentity
    private let store: any PairingStore
    private let offers: Set<Capability>
    private let handler: Handler

    /// - Parameters:
    ///   - offers: what this device can lend at all, such as `.parseEvent` where Apple Intelligence runs.
    ///     A borrower gets what's offered and also granted to it.
    public init(identity: DeviceIdentity, store: any PairingStore, offers: Set<Capability>, handler: @escaping Handler) {
        self.identity = identity
        self.store = store
        self.offers = offers
        self.handler = handler
    }

    /// Serves one connection until it closes. Returns the borrower it served, or nil if it was turned away.
    @discardableResult
    public func serve(_ channel: any RemoteChannel) async -> PairedDevice? {
        defer { channel.close() }
        do {
            let borrower = try await greet(channel)
            let lends = offers.intersection(borrower.lends)
            try await RemoteCoding.send(SessionMessage.welcome(lender: identity, lends: lends.sorted { $0.rawValue < $1.rawValue }), on: channel)
            while let data = try await channel.receive() {
                guard case .request(let id, let call) = try RemoteCoding.decode(SessionMessage.self, from: data) else { continue }
                let result: RemoteResult
                // Asked again for each call, so revoking or ungranting takes effect at once.
                if let current = try store.device(borrower.id), current.role == .borrower,
                   offers.contains(call.capability), current.lends.contains(call.capability) {
                    do {
                        result = try await handler(call, current)
                    } catch {
                        result = .failed(String(describing: error))
                    }
                } else {
                    result = .failed("\(identity.name) doesn't lend \(call.capability.title.lowercased()) to this device.")
                }
                try await RemoteCoding.send(SessionMessage.reply(id: id, result: result), on: channel)
            }
            return borrower
        } catch {
            return nil
        }
    }

    /// The borrower says who it is, and proves it with the pairing's key.
    private func greet(_ channel: any RemoteChannel) async throws -> PairedDevice {
        guard case .hello(let id) = try await RemoteCoding.receive(SessionMessage.self, on: channel) else {
            throw RemoteError.unreadable("no hello")
        }
        guard let borrower = try store.device(id), borrower.role == .borrower, let key = try store.key(for: id) else {
            try? await RemoteCoding.send(SessionMessage.refused("\(identity.name) isn't paired with this device. Pair them again."), on: channel)
            throw RemoteError.notPaired
        }
        let nonce = Pairing.nonce()
        try await RemoteCoding.send(SessionMessage.challenge(nonce), on: channel)
        guard case .proof(let proof) = try await RemoteCoding.receive(SessionMessage.self, on: channel),
              proof == RemoteSessionProof.make(key: key, nonce: nonce, lender: identity.id, borrower: id) else {
            try? await RemoteCoding.send(SessionMessage.refused("This device couldn't prove it's paired with \(identity.name)."), on: channel)
            throw RemoteError.notPaired
        }
        return borrower
    }
}

/// A connection to a lender (docs/DESIGN.md, 7), with what it lends this device.
public actor RemoteConnection {
    public nonisolated let lender: DeviceIdentity
    public nonisolated let lends: Set<Capability>
    private let channel: any RemoteChannel
    private var nextID: UInt64 = 1
    private var pending: [UInt64: CheckedContinuation<RemoteResult, Error>] = [:]
    private var isClosed = false
    private var reader: Task<Void, Never>?

    /// Says who this device is and proves it, then waits for the lender's welcome.
    public static func open(_ channel: any RemoteChannel, as me: DeviceIdentity, to lender: PairedDevice,
                            key: SymmetricKey) async throws -> RemoteConnection {
        do {
            try await RemoteCoding.send(SessionMessage.hello(device: me.id), on: channel)
            let challenge = try await RemoteCoding.receive(SessionMessage.self, on: channel)
            if case .refused(let why) = challenge { throw RemoteError.refused(why) }
            guard case .challenge(let nonce) = challenge else { throw RemoteError.unreadable("no challenge") }
            try await RemoteCoding.send(SessionMessage.proof(RemoteSessionProof.make(key: key, nonce: nonce, lender: lender.id, borrower: me.id)),
                                        on: channel)
            let welcome = try await RemoteCoding.receive(SessionMessage.self, on: channel)
            if case .refused(let why) = welcome { throw RemoteError.refused(why) }
            guard case .welcome(let identity, let lends) = welcome, identity.id == lender.id else {
                throw RemoteError.unreadable("no welcome")
            }
            let connection = RemoteConnection(lender: identity, lends: Set(lends), channel: channel)
            await connection.startReading()
            return connection
        } catch {
            channel.close()
            throw error
        }
    }

    private init(lender: DeviceIdentity, lends: Set<Capability>, channel: any RemoteChannel) {
        self.lender = lender
        self.lends = lends
        self.channel = channel
    }

    /// Asks the lender, waiting up to `timeout` seconds. A language model can take a while.
    public func call(_ call: RemoteCall, timeout: Double = 60) async throws -> RemoteResult {
        guard !isClosed else { throw RemoteError.closed }
        guard lends.contains(call.capability) else {
            throw RemoteError.refused("\(lender.name) doesn't lend \(call.capability.title.lowercased()) to this device.")
        }
        let id = nextID
        nextID += 1
        let data = try RemoteCoding.encode(SessionMessage.request(id: id, call: call))
        let timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            await self?.fail(id, with: RemoteError.timedOut)
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            Task {
                do { try await channel.send(data) } catch { self.fail(id, with: error) }
            }
        }
    }

    /// Reads text as an event, through the lender's language model.
    public func parseEvent(_ text: String, context: EventContext, timeout: Double = 60) async throws -> ParsedEvent {
        switch try await call(.parseEvent(ParseEventRequest(text: text, context: context)), timeout: timeout) {
        case .parsedEvent(let parsed): return parsed
        case .failed(let why): throw RemoteError.refused(why)
        }
    }

    public func close() {
        guard !isClosed else { return }
        isClosed = true
        reader?.cancel()
        channel.close()
        for continuation in pending.values { continuation.resume(throwing: RemoteError.closed) }
        pending.removeAll()
    }

    public var isOpen: Bool { !isClosed }

    private func startReading() {
        reader = Task { [channel] in
            while true {
                guard let data = try? await channel.receive(),
                      let message = try? RemoteCoding.decode(SessionMessage.self, from: data) else { break }
                if case .reply(let id, let result) = message { self.finish(id, with: result) }
            }
            self.close()
        }
    }

    private func finish(_ id: UInt64, with result: RemoteResult) {
        pending.removeValue(forKey: id)?.resume(returning: result)
    }

    private func fail(_ id: UInt64, with error: Error) {
        pending.removeValue(forKey: id)?.resume(throwing: error)
    }
}

/// The borrower's proof that it holds the pairing's key, bound to this connection's nonce and to
/// both devices, so it can't be replayed or passed off as another device's.
enum RemoteSessionProof {
    static func make(key: SymmetricKey, nonce: Data, lender: UUID, borrower: UUID) -> Data {
        let message = Data("etf-hello".utf8) + nonce + Data(lender.uuidString.utf8) + Data(borrower.uuidString.utf8)
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: key))
    }
}
