import Foundation

// Reading events typed in plain language (docs/DESIGN.md, 7). The types are here, with the rest of
// the vocabulary, so the store can ask for a reading without knowing who does it: a paired device
// (FutureRemote), or one day a language model on this one.

/// Reads text such as "extra $500 every payday from March" as an event.
public protocol EventReader: Sendable {
    /// Throws with a reason to show when it can't: nobody to ask, or text that isn't an event.
    func read(_ text: String, context: EventContext) async throws -> ParsedEvent
}

/// What goes with text to read: the scenario's slots as the person sees them, so the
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

/// The lender's reading of the text: an event for the borrower to preview. Nothing changes until
/// the person confirms it there.
public struct ParsedEvent: Codable, Sendable, Hashable {
    public var event: EventRequest
    /// A sentence on how it read the text, for the preview.
    public var explanation: String?
    /// Who read it, "Ann's iPhone", filled in by the borrower.
    public var readBy: String?

    public init(event: EventRequest, explanation: String? = nil, readBy: String? = nil) {
        self.event = event
        self.explanation = explanation
        self.readBy = readBy
    }
}

