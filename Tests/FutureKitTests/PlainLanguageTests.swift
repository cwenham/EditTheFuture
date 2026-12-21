import Foundation
import Testing
import FutureTestSupport
import FutureCommands
import FutureEngine
@testable import FutureKit

/// Reads "deposit N" as N into the focused slot, "withdraw N from Nowhere" as one for a slot that
/// isn't there, and fails on anything else.
private struct FakeReader: EventReader {
    func read(_ text: String, context: EventContext) async throws -> ParsedEvent {
        let words = text.split(separator: " ")
        guard let amount = words.last.flatMap({ Double($0) }) ?? words.dropFirst().first.flatMap({ Double($0) }) else {
            throw FakeProblem(description: "Ann's iPhone couldn't read “\(text)” as an event.")
        }
        let slot = text.contains("Nowhere") ? "Nowhere" : context.focused
        return ParsedEvent(event: .money(text.hasPrefix("withdraw") ? -amount : amount, slot: slot, at: PartialDate(year: 2031, month: 6)),
                           explanation: "“\(words[0])” as a one-off.", readBy: "Ann's iPhone")
    }
}

private struct FakeProblem: Error, CustomStringConvertible { let description: String }

/// Typing an event in plain language, read by a paired device (docs/DESIGN.md, 7; docs/UI.md, 4).
@MainActor
@Suite("Plain language")
struct PlainLanguageTests {
    func makeStore(reader: (any EventReader)? = FakeReader()) async throws -> ScenarioStore {
        let store = try ScenarioStore(definition: .homeAndMoney, now: utc(2026, 10, 25))
        store.eventReader = reader
        await store.waitUntilIdle()
        return store
    }

    func settle(_ store: ScenarioStore) async {
        for _ in 0..<200 where store.plainReading.map({ $0.stage == .asking }) ?? false {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    @Test("Text the command bar doesn't know is read, previewed, and added only when asked")
    func readsAndAdds() async throws {
        let store = try await makeStore()
        let before = store.configs[0].events.count
        store.commandText = "deposit 750"
        #expect(store.runCommand() == nil)
        #expect(store.plainReading?.stage == .asking)
        await settle(store)
        let reading = try #require(store.plainReading)
        guard case .ready(let summary, let explanation) = reading.stage else { Issue.record("not ready: \(reading.stage)"); return }
        #expect(summary.contains("750"))
        #expect(summary.contains(store.slots[0].title))
        #expect(explanation == "“deposit” as a one-off.")
        #expect(reading.readBy == "Ann's iPhone")
        // Nothing changes until it's added.
        #expect(store.configs[0].events.count == before)
        #expect(store.commandText == "deposit 750")

        store.addPlainReading()
        #expect(store.configs[0].events.count == before + 1)
        #expect(store.plainReading == nil)
        #expect(store.commandText.isEmpty)
        store.undo()
        #expect(store.configs[0].events.count == before)
    }

    @Test("What the reader can't read, or reads for a slot that isn't there, says why and adds nothing")
    func failures() async throws {
        let store = try await makeStore()
        store.commandText = "hello there"
        store.runCommand()
        await settle(store)
        #expect(store.plainReading?.stage == .failed("Ann's iPhone couldn't read “hello there” as an event."))
        #expect(store.plainReading?.canAdd == false)

        store.commandText = "withdraw 20 from Nowhere"
        store.runCommand()
        await settle(store)
        guard case .failed(let why) = store.plainReading?.stage else { Issue.record("should fail"); return }
        #expect(why.contains("Nowhere"))
        let before = store.configs.map(\.events.count)
        store.addPlainReading()
        #expect(store.configs.map(\.events.count) == before)
    }

    @Test("Commands the bar knows never go to the reader, and with no reader the bar says what it knows")
    func onlyWhenNeeded() async throws {
        let store = try await makeStore()
        store.commandText = "+500 from 2031-01"
        store.runCommand()
        #expect(store.plainReading == nil)

        let alone = try await makeStore(reader: nil)
        alone.commandText = "deposit 750"
        alone.runCommand()
        #expect(alone.plainReading == nil)
        #expect(alone.messageIsError)
    }

    @Test("Letting a reading go, or asking again, drops the old one")
    func dismisses() async throws {
        let store = try await makeStore()
        store.commandText = "deposit 1"
        store.runCommand()
        store.dismissPlainReading()
        #expect(store.plainReading == nil)
        await settle(store)
        try? await Task.sleep(nanoseconds: 20_000_000)
        #expect(store.plainReading == nil)

        store.commandText = "deposit 2"
        store.runCommand()
        store.commandText = "deposit 3"
        store.runCommand()
        await settle(store)
        guard case .ready(let summary, _) = store.plainReading?.stage else { Issue.record("not ready"); return }
        #expect(summary.contains("3"))
        #expect(store.plainReading?.text == "deposit 3")
    }

    @Test("The reader is told the slots by the names the person sees")
    func context() async throws {
        let store = try await makeStore()
        let context = store.eventContext()
        #expect(context.slots.map(\.title) == store.slots.map(\.title))
        #expect(context.focused == store.slots[0].name)
        #expect(context.slots[0].eventKinds == store.slots[0].eventKinds)
        #expect(context.today == utc(2026, 10, 25))
    }
}
