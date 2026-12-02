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

/// What the borrower sends with text to read: the scenario's slots as the person sees them, so the
/// lender's model can name a slot, its events and its parameters (docs/UI.md: name things as shown).
public struct EventContext: Codable, Sendable, Hashable {
    public struct Slot: Codable, Sendable, Hashable {
        /// The name formulas use, "IndexFund", and the one the chip shows, "Index fund".
        public var name: String
        public var title: String
        /// Kinds of event it handles, such as "deposit".
        public var eventKinds: [String]
        /// Parameter names, which `set` events change.
        public var parameters: [String]
        /// "GBP", or nil when it isn't money.
        public var currency: String?

        public init(name: String, title: String, eventKinds: [String] = [], parameters: [String] = [], currency: String? = nil) {
            self.name = name
            self.title = title
            self.eventKinds = eventKinds
            self.parameters = parameters
            self.currency = currency
        }
    }

    public var slots: [Slot]
    /// The slot in focus, which text that names none is about.
    public var focused: String?
    /// "Today", so "next June" means something.
    public var today: Date

    public init(slots: [Slot], focused: String? = nil, today: Date) {
        self.slots = slots
        self.focused = focused
        self.today = today
    }
}

public struct ParseEventRequest: Codable, Sendable, Hashable {
    public var text: String
    public var context: EventContext

    public init(text: String, context: EventContext) {
        self.text = text
        self.context = context
    }
}

/// The lender's reading of the text: an event for the borrower to preview. Nothing changes until
/// the person confirms it there.
public struct ParsedEvent: Codable, Sendable, Hashable {
    public var event: EventRequest
    /// A sentence on how it read the text, for the preview.
    public var explanation: String?

    public init(event: EventRequest, explanation: String? = nil) {
        self.event = event
        self.explanation = explanation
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
