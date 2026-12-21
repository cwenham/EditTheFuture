import Foundation
import FutureCommands

/// A connection that carries whole messages, in order (docs/DESIGN.md, 7). The network one frames
/// them on a TLS stream; tests use `MemoryChannel`.
public protocol RemoteChannel: Sendable {
    func send(_ message: Data) async throws
    /// The next message, or nil once the other end has closed.
    func receive() async throws -> Data?
    func close()
}

public enum RemoteError: Error, Equatable, CustomStringConvertible {
    case closed
    case tooLarge
    case unreadable(String)
    case refused(String)
    case timedOut
    case notPaired
    case pairingFailed(String)

    public var description: String {
        switch self {
        case .closed: return "The other device closed the connection."
        case .tooLarge: return "A message was too large."
        case .unreadable(let detail): return "A message couldn't be read: \(detail)"
        case .refused(let why): return why
        case .timedOut: return "The other device didn't answer in time."
        case .notPaired: return "The devices aren't paired."
        case .pairingFailed(let why): return why
        }
    }
}

/// Messages as JSON in the app's wire format (versioned, with infinity and NaN as text).
enum RemoteCoding {
    /// Requests and replies are small: a scenario's slots, a sentence, an event.
    static let maxMessageBytes = 1 << 20

    static func encode<Message: Codable>(_ message: Message) throws -> Data {
        try Wire.encode(message)
    }

    static func decode<Message: Codable>(_ type: Message.Type, from data: Data) throws -> Message {
        do {
            return try Wire.decode(type, from: data)
        } catch {
            throw RemoteError.unreadable(String(describing: error))
        }
    }

    static func send<Message: Codable>(_ message: Message, on channel: any RemoteChannel) async throws {
        try await channel.send(encode(message))
    }

    static func receive<Message: Codable>(_ type: Message.Type, on channel: any RemoteChannel) async throws -> Message {
        guard let data = try await channel.receive() else { throw RemoteError.closed }
        return try decode(type, from: data)
    }
}

/// Splits a byte stream into messages: each is its length as four bytes, high byte first, then the
/// message, as the etf tool's socket does.
struct FrameReader {
    private var buffer = Data()

    static func frame(_ message: Data) throws -> Data {
        guard message.count <= RemoteCoding.maxMessageBytes else { throw RemoteError.tooLarge }
        var length = UInt32(message.count).bigEndian
        return withUnsafeBytes(of: &length) { Data($0) } + message
    }

    mutating func append(_ bytes: Data) {
        buffer.append(bytes)
    }

    /// The next whole message, if it has all arrived.
    mutating func next() throws -> Data? {
        guard buffer.count >= 4 else { return nil }
        let start = buffer.startIndex
        let length = buffer[start..<(start + 4)].reduce(0) { ($0 << 8) | Int($1) }
        guard length <= RemoteCoding.maxMessageBytes else { throw RemoteError.tooLarge }
        guard buffer.count >= 4 + length else { return nil }
        let message = Data(buffer[(start + 4)..<(start + 4 + length)])
        buffer = Data(buffer[(start + 4 + length)...])
        return message
    }
}

/// Two ends of a connection in memory, for tests and for devices in one process.
public final class MemoryChannel: RemoteChannel, @unchecked Sendable {
    private let lock = NSLock()
    private var inbox: [Data] = []
    private var waiting: [CheckedContinuation<Data?, Error>] = []
    private var isClosed = false
    private weak var peer: MemoryChannel?

    public static func pair() -> (MemoryChannel, MemoryChannel) {
        let a = MemoryChannel(), b = MemoryChannel()
        a.peer = b
        b.peer = a
        return (a, b)
    }

    public func send(_ message: Data) async throws {
        guard let peer, !closed else { throw RemoteError.closed }
        peer.deliver(message)
    }

    public func receive() async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if !inbox.isEmpty {
                let message = inbox.removeFirst()
                lock.unlock()
                continuation.resume(returning: message)
            } else if isClosed {
                lock.unlock()
                continuation.resume(returning: nil)
            } else {
                waiting.append(continuation)
                lock.unlock()
            }
        }
    }

    public func close() {
        finish()
        peer?.finish()
    }

    private var closed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isClosed
    }

    private func deliver(_ message: Data) {
        lock.lock()
        if !waiting.isEmpty {
            let continuation = waiting.removeFirst()
            lock.unlock()
            continuation.resume(returning: message)
        } else {
            inbox.append(message)
            lock.unlock()
        }
    }

    private func finish() {
        lock.lock()
        isClosed = true
        let waiters = waiting
        waiting.removeAll()
        lock.unlock()
        for waiter in waiters { waiter.resume(returning: nil) }
    }
}
