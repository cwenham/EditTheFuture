import CryptoKit
import Foundation
import Network
import Security

/// Paired devices on the local network (docs/DESIGN.md, 7), through Network.framework.
///
/// A lender advertises two Bonjour services: `_etf-lend._tcp`, always while it lends, over TLS-PSK
/// with each paired borrower's key; and `_etf-pair._tcp`, only while the person has asked it to
/// pair, over plain TCP, since the pairing protects itself (`Pairing`). Borrowers only connect out.
public enum RemoteNetwork {
    public static let lendService = "_etf-lend._tcp"
    public static let pairService = "_etf-pair._tcp"
    /// TXT record key holding the lender's device id, so a borrower can tell which paired device it is.
    static let idKey = "id"

    // MARK: Parameters

    /// TLS with a pre-shared key for each pairing: the borrower's id is the key's identity. ECDHE-PSK
    /// with ChaCha20-Poly1305, so a key stolen later doesn't open connections recorded before.
    static func tlsParameters(keys: [(identity: UUID, key: SymmetricKey)]) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        for entry in keys {
            let key = entry.key.withUnsafeBytes { DispatchData(bytes: $0) }
            let identity = Data(entry.identity.uuidString.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
            sec_protocol_options_add_pre_shared_key(options, key as __DispatchData, identity as __DispatchData)
        }
        sec_protocol_options_append_tls_ciphersuite(options, tls_ciphersuite_t(rawValue: UInt16(TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        let parameters = NWParameters(tls: tls, tcp: tcpOptions())
        parameters.includePeerToPeer = true
        return parameters
    }

    static func plainParameters() -> NWParameters {
        let parameters = NWParameters(tls: nil, tcp: tcpOptions())
        parameters.includePeerToPeer = true
        return parameters
    }

    private static func tcpOptions() -> NWProtocolTCP.Options {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 30
        tcp.connectionTimeout = 10
        return tcp
    }

    // MARK: Borrowing

    /// Connects to a paired lender at an endpoint found by `RemoteBrowser`, and opens a session.
    public static func connect(to endpoint: NWEndpoint, lender: PairedDevice, as me: DeviceIdentity,
                               store: any PairingStore) async throws -> RemoteConnection {
        guard let key = try store.key(for: lender.id) else { throw RemoteError.notPaired }
        let channel = try await NetworkChannel.open(NWConnection(to: endpoint, using: tlsParameters(keys: [(me.id, key)])))
        return try await RemoteConnection.open(channel, as: me, to: lender, key: key)
    }

    /// Pairs with a lender whose pairing service was found by `RemoteBrowser`, and keeps the pairing.
    public static func pair(with endpoint: NWEndpoint, as me: DeviceIdentity, store: any PairingStore,
                            code: @escaping @Sendable (DeviceIdentity) async -> String?) async throws -> PairedDevice {
        let channel = try await NetworkChannel.open(NWConnection(to: endpoint, using: plainParameters()))
        defer { channel.close() }
        let result = try await Pairing.pair(asBorrower: me, over: channel, code: code)
        let device = PairedDevice(peer: result.peer, role: .lender)
        try store.save(device, key: result.key)
        return device
    }
}

/// A Network.framework connection carrying whole messages.
public final class NetworkChannel: RemoteChannel, @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "EditTheFuture.remote.channel")
    private var reader = FrameReader()
    private var ended = false

    init(_ connection: NWConnection) {
        self.connection = connection
    }

    /// Starts a connection and waits until it's ready (TLS done, for a TLS one).
    static func open(_ connection: NWConnection) async throws -> NetworkChannel {
        let channel = NetworkChannel(connection)
        try await channel.start()
        return channel
    }

    /// Takes a connection a listener accepted, and waits until it's ready.
    static func accept(_ connection: NWConnection) async throws -> NetworkChannel {
        try await open(connection)
    }

    private func start() async throws {
        let once = Once()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.claim() { continuation.resume() }
                case .failed(let error), .waiting(let error):
                    if once.claim() { continuation.resume(throwing: RemoteError.refused(Self.describe(error))) }
                    self.connection.cancel()
                case .cancelled:
                    if once.claim() { continuation.resume(throwing: RemoteError.closed) }
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    public func send(_ message: Data) async throws {
        let framed = try FrameReader.frame(message)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: framed, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: RemoteError.refused(Self.describe(error))) } else { continuation.resume() }
            })
        }
    }

    public func receive() async throws -> Data? {
        while true {
            if let message = try queue.sync(execute: { try reader.next() }) { return message }
            if queue.sync(execute: { ended }) { return nil }
            let (bytes, isComplete) = try await readMore()
            queue.sync {
                if let bytes { reader.append(bytes) }
                if isComplete { ended = true }
            }
        }
    }

    private func readMore() async throws -> (Data?, Bool) {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                if let error {
                    // A peer hanging up reads as the end, not a failure.
                    if case .posix(let code) = error, code == .ECONNRESET || code == .ENOTCONN {
                        continuation.resume(returning: (data, true))
                    } else {
                        continuation.resume(throwing: RemoteError.refused(Self.describe(error)))
                    }
                } else {
                    continuation.resume(returning: (data, isComplete || data == nil))
                }
            }
        }
    }

    public func close() {
        connection.cancel()
    }

    static func describe(_ error: NWError) -> String {
        switch error {
        case .tls: return "The devices couldn't agree a secure connection. If one was unpaired, pair them again."
        case .posix(let code) where code == .ECONNREFUSED: return "The other device isn't accepting connections. Is Edit The Future open on it?"
        default: return "The connection failed: \(error.localizedDescription)"
        }
    }

    /// Lets a continuation be resumed once, whichever state comes first.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }
}

/// Listens for paired borrowers, and for pairing while the person allows it (docs/DESIGN.md, 7).
/// The iPhone app runs one while it's open; `etf-remote lend` runs one on a Mac.
public final class RemoteListener: @unchecked Sendable {
    private let lender: RemoteLender
    private let store: any PairingStore
    private let queue = DispatchQueue(label: "EditTheFuture.remote.listener")
    private var lendListener: NWListener?
    private var pairListener: NWListener?
    private let advertises: Bool
    private let loopbackOnly: Bool

    /// The port the lending service listens on, once it's ready.
    public private(set) var port: UInt16?
    public private(set) var pairingPort: UInt16?

    /// - Parameters:
    ///   - advertises: whether to advertise on Bonjour. Tests don't.
    ///   - loopbackOnly: listen only on this machine, for tests.
    public init(lender: RemoteLender, store: any PairingStore, advertises: Bool = true, loopbackOnly: Bool = false) {
        self.lender = lender
        self.store = store
        self.advertises = advertises
        self.loopbackOnly = loopbackOnly
    }

    /// Starts lending, or starts again with the current pairings' keys after a pairing changes.
    public func start() async throws {
        stopLending()
        let keys = try store.devices().filter { $0.role == .borrower }.compactMap { device in
            try store.key(for: device.id).map { (device.id, $0) }
        }
        // TLS-PSK needs at least one key; with none, nobody can connect anyway.
        guard !keys.isEmpty else { return }
        let parameters = RemoteNetwork.tlsParameters(keys: keys)
        if loopbackOnly { parameters.requiredInterfaceType = .loopback }
        let listener = try NWListener(using: parameters)
        if advertises {
            listener.service = NWListener.Service(name: lender.identity.name, type: RemoteNetwork.lendService,
                                                  txtRecord: txt())
        }
        listener.newConnectionHandler = { [lender] connection in
            Task {
                guard let channel = try? await NetworkChannel.accept(connection) else { return }
                await lender.serve(channel)
            }
        }
        port = try await ready(listener)
        lendListener = listener
    }

    /// Listens for one pairing. `allow` shows the code and asks the person. Returns the borrower,
    /// granted `lends`, once it's paired; lending restarts with its key.
    public func pairOnce(lends: Set<Capability>, allow: @escaping @Sendable (DeviceIdentity, String) async -> Bool,
                         started: (@Sendable (UInt16) -> Void)? = nil) async throws -> PairedDevice {
        stopPairing()
        let parameters = RemoteNetwork.plainParameters()
        if loopbackOnly { parameters.requiredInterfaceType = .loopback }
        let listener = try NWListener(using: parameters)
        if advertises {
            listener.service = NWListener.Service(name: lender.identity.name, type: RemoteNetwork.pairService, txtRecord: txt())
        }
        let accepted = AsyncStream<NWConnection> { continuation in
            listener.newConnectionHandler = { continuation.yield($0) }
        }
        let port = try await ready(listener)
        pairingPort = port
        pairListener = listener
        started?(port)
        defer { stopPairing() }

        for await connection in accepted {
            guard let channel = try? await NetworkChannel.accept(connection) else { continue }
            defer { channel.close() }
            let result = try await Pairing.pair(asLender: lender.identity, over: channel, allow: allow)
            let device = PairedDevice(peer: result.peer, role: .borrower, lends: lends)
            try store.save(device, key: result.key)
            try await start()
            return device
        }
        throw RemoteError.closed
    }

    public func stop() {
        stopLending()
        stopPairing()
    }

    private func stopLending() {
        lendListener?.cancel()
        lendListener = nil
        port = nil
    }

    private func stopPairing() {
        pairListener?.cancel()
        pairListener = nil
        pairingPort = nil
    }

    private func txt() -> NWTXTRecord {
        var record = NWTXTRecord()
        record[RemoteNetwork.idKey] = lender.identity.id.uuidString
        return record
    }

    private func ready(_ listener: NWListener) async throws -> UInt16 {
        let once = OnceFlag()
        return try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.claim() { continuation.resume(returning: listener.port?.rawValue ?? 0) }
                case .failed(let error):
                    if once.claim() { continuation.resume(throwing: RemoteError.refused(NetworkChannel.describe(error))) }
                case .cancelled:
                    if once.claim() { continuation.resume(throwing: RemoteError.closed) }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }
}

/// Finds lenders on the local network: paired ones to connect to, and ones open for pairing.
public final class RemoteBrowser: @unchecked Sendable {
    public struct Found: Sendable, Hashable {
        public var name: String
        /// The device's id, from its TXT record.
        public var id: UUID?
        public var endpoint: NWEndpoint
    }

    private let browser: NWBrowser
    private let queue = DispatchQueue(label: "EditTheFuture.remote.browser")

    /// - Parameter pairing: look for devices open for pairing, rather than lending.
    public init(pairing: Bool, changed: @escaping @Sendable ([Found]) -> Void) {
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        browser = NWBrowser(for: .bonjourWithTXTRecord(type: pairing ? RemoteNetwork.pairService : RemoteNetwork.lendService, domain: nil),
                            using: parameters)
        browser.browseResultsChangedHandler = { results, _ in
            changed(results.compactMap { result in
                guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                var id: UUID?
                if case .bonjour(let record) = result.metadata { id = record[RemoteNetwork.idKey].flatMap(UUID.init(uuidString:)) }
                return Found(name: name, id: id, endpoint: result.endpoint)
            })
        }
    }

    public func start() { browser.start(queue: queue) }
    public func stop() { browser.cancel() }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
