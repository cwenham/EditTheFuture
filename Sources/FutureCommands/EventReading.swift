import Foundation

// What readers of plain language share (docs/DESIGN.md, 7): the rule reader the stand-in lender
// and the iOS simulator use, and the prompt and checks around a language model's answer.

/// Why a reading failed, in words to show the person.
public struct EventReadingError: Error, CustomStringConvertible, Equatable, Sendable {
    public let description: String
    public init(_ description: String) { self.description = description }
}

// MARK: The rule reader

/// Plain language by rule: an amount, whether it goes in or out, how often, and from when. Enough to
/// try the borrowing side without a language model: the stand-in lender (`etf-remote lend`) and the
/// iPhone app in the simulator use it.
public struct RuleEventReader: EventReader {
    /// Said first in every explanation, so the person knows no language model read it.
    public var note: String

    public init(note: String = "Read by rule, not with a language model") {
        self.note = note
    }

    public func read(_ text: String, context: EventContext) async throws -> ParsedEvent {
        try reading(text, context: context)
    }

    public func reading(_ text: String, context: EventContext) throws -> ParsedEvent {
        let lower = text.lowercased()
        let words = lower.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        var notes: [String] = []

        guard let (index, amount) = words.enumerated().lazy.compactMap({ offset, word in Self.number(word).map { (offset, $0) } }).first else {
            throw EventReadingError("No amount found in “\(text)”.")
        }
        let outWords = ["withdraw", "take", "spend", "pay", "less", "minus", "out"]
        let out = words[index].hasPrefix("-") || words[index].hasPrefix("−") || words.contains { outWords.contains($0) }

        var every: Repetition?
        for (offset, word) in words.enumerated() {
            if let found = Repetition(word: word), offset == 0 || words[offset - 1] != "from" {
                every = found
                break
            }
            if word.hasPrefix("payday") {
                every = .monthly
                notes.append("“payday” as monthly")
                break
            }
        }

        var at: PartialDate?
        if let from = words.firstIndex(where: { ["from", "on", "in", "starting", "at"].contains($0) }), from + 1 < words.count {
            at = Self.date(Array(words[(from + 1)...]), today: context.today)
            if at == nil { notes.append("no date understood after “\(words[from])”, so at the cursor") }
        }

        let slot = context.slots.first { lower.contains($0.title.lowercased()) || lower.contains($0.name.lowercased()) }?.name
        let event = EventRequest.money(out ? -abs(amount) : abs(amount), slot: slot, at: at, every: every)
        notes.insert(note, at: 0)
        return ParsedEvent(event: event, explanation: notes.joined(separator: "; ") + ".")
    }

    static func number(_ word: String) -> Double? {
        var text = word.trimmingCharacters(in: CharacterSet(charactersIn: "+-−$£€¥"))
        text = text.replacingOccurrences(of: ",", with: "")
        var scale = 1.0
        if text.hasSuffix("k") { scale = 1_000; text.removeLast() }
        if text.hasSuffix("m") { scale = 1_000_000; text.removeLast() }
        guard let value = Double(text), value.isFinite, word.contains(where: \.isNumber) else { return nil }
        // A bare year isn't an amount.
        if scale == 1, value >= 1900, value <= 2200, !word.contains(where: { "$£€¥+-−.".contains($0) }) { return nil }
        return value * scale
    }

    static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// "2027-03", "march 2027", or "march" (the next one).
    static func date(_ words: [String], today: Date) -> PartialDate? {
        guard let first = words.first else { return nil }
        if let date = PartialDate(first) { return date }
        guard let month = months.firstIndex(where: { first.hasPrefix($0) }).map({ $0 + 1 }) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.dateComponents([.year, .month], from: today)
        if words.count > 1, let year = Int(words[1]) { return PartialDate(year: year, month: month, day: 1) }
        let year = (now.year ?? 2026) + (month <= (now.month ?? 1) ? 1 : 0)
        return PartialDate(year: year, month: month, day: 1)
    }
}

// MARK: A language model's answer

/// What a language model fills in for text it reads as an event: plain fields, so any model can
/// give them, checked against the scenario by `parsedEvent(in:)` before anything is shown.
public struct EventReadingDraft: Codable, Sendable, Hashable {
    /// The slot's name or the title on its chip; empty for the focused slot.
    public var slot: String
    /// "deposit", "withdraw", "set", or another kind the slot takes.
    public var kind: String
    /// For money: the amount, above zero.
    public var amount: Double?
    /// For "set": the parameter's name, and its new value.
    public var parameter: String?
    public var value: Double?
    /// Whether `value` was given as a percent: 4.5 for 4.5%.
    public var valueIsPercent: Bool
    /// When it happens or first happens; 0 when not said.
    public var year: Int
    public var month: Int
    public var day: Int
    /// "once", or "daily", "weekly", "fortnightly", "monthly", "quarterly", "yearly".
    public var repeats: String
    /// A sentence on how the text was read.
    public var explanation: String

    public init(slot: String = "", kind: String, amount: Double? = nil, parameter: String? = nil, value: Double? = nil,
                valueIsPercent: Bool = false, year: Int = 0, month: Int = 0, day: Int = 0, repeats: String = "once",
                explanation: String = "") {
        self.slot = slot
        self.kind = kind
        self.amount = amount
        self.parameter = parameter
        self.value = value
        self.valueIsPercent = valueIsPercent
        self.year = year
        self.month = month
        self.day = day
        self.repeats = repeats
        self.explanation = explanation
    }

    /// The event the draft describes, with names matched to the scenario's, or why it can't be one.
    public func parsedEvent(in context: EventContext) throws -> ParsedEvent {
        func same(_ a: String, _ b: String) -> Bool {
            a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
        }
        let named = slot.trimmingCharacters(in: .whitespacesAndNewlines)
        var target: EventContext.Slot?
        if !named.isEmpty {
            target = context.slots.first { same($0.name, named) || same($0.title, named) }
            guard target != nil else { throw EventReadingError("There’s no slot called “\(named)”.") }
        } else if let focused = context.focused {
            target = context.slots.first { $0.name == focused }
        }
        let slotName = named.isEmpty ? nil : target?.name

        let kind = self.kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var values: [String: Amount] = [:]
        var eventKind = kind
        switch kind {
        case "set":
            guard let parameter = parameter?.trimmingCharacters(in: .whitespacesAndNewlines), !parameter.isEmpty,
                  let value, value.isFinite else {
                throw EventReadingError("It read a change to a value, but not which value or what to.")
            }
            let known = target?.parameters.first { same($0, parameter) }
            if let target, known == nil {
                throw EventReadingError("\(target.title) has no value called “\(parameter)”.")
            }
            values[known ?? parameter] = Amount(valueIsPercent ? value / 100 : value, isFraction: valueIsPercent)
        default:
            guard let amount, amount.isFinite, amount != 0 else {
                throw EventReadingError("It found no amount for the event.")
            }
            if let target, !target.eventKinds.isEmpty, !target.eventKinds.contains(where: { same($0, kind) }) {
                throw EventReadingError("\(target.title) doesn’t take “\(kind)” events.")
            }
            // A negative deposit is a withdrawal.
            if kind == "deposit", amount < 0 { eventKind = "withdraw" }
            values["amount"] = Amount(abs(amount))
        }

        var at: PartialDate?
        if year != 0 {
            guard let date = PartialDate(year: year, month: month == 0 ? nil : month, day: month == 0 || day == 0 ? nil : day) else {
                throw EventReadingError("It read a date that isn’t one: \(year)-\(month)-\(day).")
            }
            at = date
        }
        let repeats = self.repeats.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var every: Repetition?
        if !["", "once", "never", "none"].contains(repeats) {
            guard let found = Repetition(word: repeats) else { throw EventReadingError("It read a repeat it can’t do: “\(repeats)”.") }
            every = found
        }

        let event = EventRequest(slot: slotName, kind: eventKind, values: values, currency: nil, at: at, every: every)
        guard event.isWellFormed else { throw EventReadingError("What it read isn’t an event the app can add.") }
        let explanation = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedEvent(event: event, explanation: explanation.isEmpty ? nil : explanation)
    }
}

/// What a language model is told about the scenario before it reads text as an event: the slots by
/// the names people see, what each takes, and today's date.
public enum EventReadingPrompt {
    public static func instructions(for context: EventContext) -> String {
        var lines = [
            "You turn a short request about a financial or other projection into one event for the app Edit The Future.",
            "An event either adds or takes an amount (kinds such as deposit or withdraw), or sets one of a slot's values from a date (kind set).",
            "Use only the slots, kinds and values listed below. Leave slot empty when the text names none.",
            "Dates: give year, month and day as numbers, or 0 for any part not said. Today is \(day(context.today)).",
            "A month on its own means the next time that month comes. \"Payday\" means monthly.",
            "repeats is once unless the text says how often.",
            "explanation is one plain sentence saying how you read the text, naming any guess you made.",
            "",
            "Slots:",
        ]
        for slot in context.slots {
            var line = "- \(slot.title) (name \(slot.name))"
            if slot.name == context.focused { line += ", in focus" }
            if let currency = slot.currency { line += ", money in \(currency)" }
            line += ". Kinds: \((slot.eventKinds + ["set"]).joined(separator: ", "))."
            if !slot.parameters.isEmpty { line += " Values it can set: \(slot.parameters.joined(separator: ", "))." }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    static func day(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
    }
}
