import Foundation
import Testing
@testable import FutureCommands

@Suite("Reading events from plain language")
struct EventReadingTests {
    /// 2 December 2026, UTC.
    static let today = Date(timeIntervalSince1970: 1_796_169_600)

    static let context = EventContext(
        slots: [
            .init(name: "savings", title: "Savings", eventKinds: ["deposit", "withdraw"],
                  parameters: ["rate", "monthly"], currency: "GBP"),
            .init(name: "mortgage", title: "Mortgage", eventKinds: ["overpay"], parameters: ["rate"]),
            .init(name: "temp", title: "Clímate"),
        ],
        focused: "savings", today: today)

    // MARK: The rule reader

    @Test("The rule reader finds an amount, a direction, a repeat and a date")
    func rules() throws {
        let reader = RuleEventReader(note: "By rule")
        let parsed = try reader.reading("withdraw £6000 monthly from march 2027", context: Self.context)
        #expect(parsed.event == .money(-6000, slot: nil, at: PartialDate(year: 2027, month: 3, day: 1), every: .monthly))
        #expect(parsed.explanation == "By rule.")

        let deposit = try reader.reading("+500 from march", context: Self.context)
        #expect(deposit.event == .money(500, slot: nil, at: PartialDate(year: 2027, month: 3, day: 1), every: nil))

        let mortgage = try reader.reading("pay 2k into the mortgage", context: Self.context)
        #expect(mortgage.event == .money(-2000, slot: "mortgage"))
    }

    @Test("The rule reader says when it found no amount, and that a bare year isn't one")
    func rulesWithoutAmount() {
        let reader = RuleEventReader()
        #expect(throws: EventReadingError.self) { try reader.reading("save more in 2030", context: Self.context) }
        #expect(RuleEventReader.number("2030") == nil)
        #expect(RuleEventReader.number("£2030") == 2030)
        #expect(RuleEventReader.number("1.5m") == 1_500_000)
    }

    // MARK: Checking a model's answer

    @Test("A draft becomes an event, with names matched to the scenario's")
    func draft() throws {
        let draft = EventReadingDraft(slot: "SAVINGS", kind: "Deposit", amount: 500, year: 2027, month: 3,
                                      repeats: "monthly", explanation: "Read “payday” as monthly.")
        let parsed = try draft.parsedEvent(in: Self.context)
        #expect(parsed.event.slot == "savings")
        #expect(parsed.event.kind == "deposit")
        #expect(parsed.event.values == ["amount": Amount(500)])
        #expect(parsed.event.at == PartialDate(year: 2027, month: 3, day: nil))
        #expect(parsed.event.every == .monthly)
        #expect(parsed.explanation == "Read “payday” as monthly.")
    }

    @Test("A title matches without regard to case or accents, and no slot means the focused one")
    func slotNames() throws {
        let climate = try EventReadingDraft(slot: "climate", kind: "spike", amount: 2).parsedEvent(in: Self.context)
        #expect(climate.event.slot == "temp")
        let focused = try EventReadingDraft(kind: "withdraw", amount: 100).parsedEvent(in: Self.context)
        #expect(focused.event.slot == nil)
        #expect(focused.event.at == nil)
        #expect(focused.event.every == nil)
        #expect(focused.explanation == nil)
    }

    @Test("A set event takes a known value, and a percent as a fraction")
    func setValue() throws {
        let parsed = try EventReadingDraft(kind: "set", parameter: "Rate", value: 4.5, valueIsPercent: true, year: 2028)
            .parsedEvent(in: Self.context)
        #expect(parsed.event.kind == "set")
        #expect(parsed.event.values == ["rate": Amount(0.045, isFraction: true)])
        #expect(parsed.event.at == PartialDate(year: 2028, month: nil, day: nil))
    }

    @Test("A negative deposit is a withdrawal")
    func negativeDeposit() throws {
        let parsed = try EventReadingDraft(kind: "deposit", amount: -300).parsedEvent(in: Self.context)
        #expect(parsed.event.kind == "withdraw")
        #expect(parsed.event.values["amount"] == Amount(300))
    }

    @Test("Answers that don't fit the scenario are refused with a reason")
    func refusals() {
        let bad: [EventReadingDraft] = [
            EventReadingDraft(slot: "Pension", kind: "deposit", amount: 5),           // no such slot
            EventReadingDraft(kind: "deposit", amount: 0),                            // no amount
            EventReadingDraft(kind: "deposit", amount: .nan),
            EventReadingDraft(kind: "overpay", amount: 5),                            // Savings doesn't take it
            EventReadingDraft(kind: "set", parameter: "colour", value: 3),            // no such value
            EventReadingDraft(kind: "set", parameter: "rate"),                        // no value
            EventReadingDraft(kind: "deposit", amount: 5, year: 2027, month: 13),     // no such month
            EventReadingDraft(kind: "deposit", amount: 5, repeats: "hourly"),
        ]
        for draft in bad {
            #expect(throws: EventReadingError.self, "\(draft)") { try draft.parsedEvent(in: Self.context) }
        }
    }

    @Test("Drafts survive JSON, for models that answer in it")
    func codable() throws {
        let draft = EventReadingDraft(slot: "Savings", kind: "set", parameter: "rate", value: 5, valueIsPercent: true)
        let data = try JSONEncoder().encode(draft)
        #expect(try JSONDecoder().decode(EventReadingDraft.self, from: data) == draft)
    }

    // MARK: The prompt

    @Test("The instructions name every slot, what it takes, and today")
    func prompt() {
        let text = EventReadingPrompt.instructions(for: Self.context)
        #expect(text.contains("Today is 2026-12-02."))
        #expect(text.contains("- Savings (name savings), in focus, money in GBP. Kinds: deposit, withdraw, set. Values it can set: rate, monthly."))
        #expect(text.contains("- Mortgage (name mortgage). Kinds: overpay, set. Values it can set: rate."))
        #expect(text.contains("- Clímate (name temp). Kinds: set."))
    }
}
