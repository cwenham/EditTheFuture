import Foundation
import FutureCommands
import Network

/// Borrows from paired lenders (docs/DESIGN.md, 7). It keeps a connection to each lender, opened
/// the first time it's needed and again after it drops, and reads events through the first lender
/// that lends that.
public actor RemoteBorrower: EventReader {
    /// Opens a session with a lender: over the network in the app, over memory in tests.
    public typealias Connector = @Sendable (PairedDevice) async throws -> RemoteConnection

    private let store: any PairingStore
    private let connector: Connector
    private var connections: [UUID: RemoteConnection] = [:]

    public init(store: any PairingStore, connector: @escaping Connector) {
        self.store = store
        self.connector = connector
    }

    /// The open connection to a lender, opening one if there's none.
    public func connection(to lender: PairedDevice) async throws -> RemoteConnection {
        if let open = connections[lender.id], await open.isOpen { return open }
        let made = try await connector(lender)
        connections[lender.id] = made
        return made
    }

    /// Closes the connection to a lender, after its pairing is revoked.
    public func disconnect(_ lender: UUID) async {
        await connections.removeValue(forKey: lender)?.close()
    }

    public func disconnectAll() async {
        for connection in connections.values { await connection.close() }
        connections.removeAll()
    }

    /// Asks each paired lender in turn until one that lends reading events answers. A lender that
    /// answers but can't read the text says why, and isn't passed over for the next.
    public func read(_ text: String, context: EventContext) async throws -> ParsedEvent {
        let lenders = try store.devices().filter { $0.role == .lender }
        guard !lenders.isEmpty else {
            throw RemoteError.refused("No paired device reads plain language yet. Pair an iPhone in Settings, under Paired Devices.")
        }
        var problems: [String] = []
        for lender in lenders {
            let connection: RemoteConnection
            do {
                connection = try await self.connection(to: lender)
            } catch {
                problems.append("\(lender.peer.name): \(Self.describe(error))")
                continue
            }
            guard connection.lends.contains(.parseEvent) else {
                problems.append("\(lender.peer.name) doesn't lend reading events to this Mac.")
                continue
            }
            do {
                var parsed = try await connection.parseEvent(text, context: context)
                parsed.readBy = connection.lender.name
                return parsed
            } catch RemoteError.closed {
                connections[lender.id] = nil
                problems.append("\(lender.peer.name) closed the connection.")
            } catch RemoteError.timedOut {
                problems.append("\(lender.peer.name) didn't answer in time.")
            }
        }
        throw RemoteError.refused(problems.joined(separator: " "))
    }

    static func describe(_ error: Error) -> String {
        (error as? RemoteError)?.description ?? String(describing: error)
    }
}

/// Where paired lenders are on the local network, kept up to date by Bonjour, and a connector that
/// uses it (docs/DESIGN.md, 7).
public final class LenderDirectory: @unchecked Sendable {
    private let lock = NSLock()
    private var found: [UUID: RemoteBrowser.Found] = [:]
    private var browser: RemoteBrowser?
    private let changed: @Sendable (Set<UUID>) -> Void

    /// - Parameter changed: called with the ids of the lenders that can be reached now.
    public init(changed: @escaping @Sendable (Set<UUID>) -> Void = { _ in }) {
        self.changed = changed
    }

    public func start() {
        let browser = RemoteBrowser(pairing: false) { [weak self] results in self?.update(results) }
        lock.withLock { self.browser = browser }
        browser.start()
    }

    public func stop() {
        lock.withLock {
            browser?.stop()
            browser = nil
            found = [:]
        }
    }

    public var reachable: Set<UUID> { lock.withLock { Set(found.keys) } }

    private func update(_ results: [RemoteBrowser.Found]) {
        let ids = lock.withLock {
            found = Dictionary(results.compactMap { found in found.id.map { ($0, found) } }) { first, _ in first }
            return Set(found.keys)
        }
        changed(ids)
    }

    private func endpoint(for id: UUID) -> NWEndpoint? {
        lock.withLock { found[id]?.endpoint }
    }

    /// Connects to a lender where Bonjour last saw it.
    public func connector(as me: DeviceIdentity, store: any PairingStore) -> RemoteBorrower.Connector {
        { [weak self] lender in
            guard let endpoint = self?.endpoint(for: lender.id) else {
                throw RemoteError.refused("It isn't on this network now. Open Edit The Future on it, on the same Wi-Fi as this Mac.")
            }
            return try await RemoteNetwork.connect(to: endpoint, lender: lender, as: me, store: store)
        }
    }
}
