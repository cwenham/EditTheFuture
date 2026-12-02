import Foundation
import FutureCommands

/// Something one paired device can lend another (docs/DESIGN.md, 7). Each is granted on its own.
public enum Capability: String, Codable, Sendable, CaseIterable, Hashable {
    /// Turning plain language into an event: "extra $500 every payday from March".
    case parseEvent = "nl.parseEvent"

    public var title: String {
        switch self {
        case .parseEvent: return "Events in plain language"
        }
    }
}

/// A device as others see it. The id is made once and kept; the name is what people see.
public struct DeviceIdentity: Codable, Sendable, Hashable {
    public var id: UUID
    public var name: String
    /// "macOS", "iOS".
    public var platform: String

    public init(id: UUID = UUID(), name: String, platform: String = DeviceIdentity.currentPlatform) {
        self.id = id
        self.name = name
        self.platform = platform
    }

    public static var currentPlatform: String {
        #if os(iOS)
        return "iOS"
        #else
        return "macOS"
        #endif
    }
}

// MARK: Lending

public struct ParseEventRequest: Codable, Sendable, Hashable {
    public var text: String
    public var context: EventContext

    public init(text: String, context: EventContext) {
        self.text = text
        self.context = context
    }
}

/// A call one device makes on another, and its answer.
public enum RemoteCall: Codable, Sendable, Hashable {
    case parseEvent(ParseEventRequest)

    public var capability: Capability {
        switch self {
        case .parseEvent: return .parseEvent
        }
    }
}

public enum RemoteResult: Codable, Sendable, Hashable {
    case parsedEvent(ParsedEvent)
    case failed(String)
}

/// Everything sent on a connection between paired devices, after TLS.
enum SessionMessage: Codable, Sendable, Hashable {
    /// Borrower → lender, first: who it is.
    case hello(device: UUID)
    /// Lender → borrower: a nonce to prove it with.
    case challenge(Data)
    /// Borrower → lender: HMAC of the nonce with the pairing's key.
    case proof(Data)
    /// Lender → borrower: who it is, and what it lends this borrower.
    case welcome(lender: DeviceIdentity, lends: [Capability])
    /// Either way: why the connection is closing.
    case refused(String)
    case request(id: UInt64, call: RemoteCall)
    case reply(id: UInt64, result: RemoteResult)
}
