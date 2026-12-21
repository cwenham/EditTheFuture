import Foundation
import FutureCommands
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Who reads plain language on this phone: Apple's on-device model where Apple Intelligence runs
/// (iOS 26 on an iPhone 15 Pro or later), a rule reader in the simulator, and nobody otherwise.
enum PhoneReaders {
    /// The reader, its name for the person, and why there's none when there isn't.
    struct Choice {
        var reader: (any EventReader)?
        /// "Apple Intelligence", or "Rules (simulator)".
        var name: String
        /// Why nothing reads plain language here, to show the person.
        var unavailable: String?
    }

    static func choose() -> Choice {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return Choice(reader: AppleModelReader(), name: "Apple Intelligence")
            case .unavailable(let reason):
                let why = describe(reason)
                #if targetEnvironment(simulator)
                return simulatorChoice(because: why)
                #else
                return Choice(name: "Apple Intelligence", unavailable: why)
                #endif
            }
        }
        #endif
        #if targetEnvironment(simulator)
        return simulatorChoice(because: "Apple Intelligence needs iOS 26.")
        #else
        return Choice(name: "Apple Intelligence", unavailable: "Reading plain language needs Apple Intelligence, which needs iOS 26 on an iPhone 15 Pro or later.")
        #endif
    }

    /// The simulator on an Intel Mac can't run Apple's model, so it reads by rule, to try lending.
    private static func simulatorChoice(because _: String) -> Choice {
        Choice(reader: RuleEventReader(note: "by rule, since the simulator can’t run Apple Intelligence"),
               name: "Rules (simulator)")
    }

    #if canImport(FoundationModels)
    @available(iOS 26, *)
    private static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible: "This iPhone can’t run Apple Intelligence. It needs an iPhone 15 Pro or later."
        case .appleIntelligenceNotEnabled: "Apple Intelligence is turned off. Turn it on in Settings › Apple Intelligence & Siri."
        case .modelNotReady: "Apple Intelligence is still getting ready. Try again once it has downloaded."
        @unknown default: "Apple Intelligence isn’t available on this iPhone."
        }
    }
    #endif
}

#if canImport(FoundationModels)
/// What the model fills in, guided by these descriptions; checked against the scenario afterwards
/// (`EventReadingDraft.parsedEvent(in:)`).
@available(iOS 26, *)
@Generable
struct GeneratedEvent {
    @Guide(description: "The slot's name or title from the list, or empty when the text names none")
    var slot: String
    @Guide(description: "The kind of event: deposit, withdraw, set, or another kind the slot takes")
    var kind: String
    @Guide(description: "For money: the amount, above zero. 0 for set")
    var amount: Double
    @Guide(description: "For set: the name of the value it changes, from the list. Empty otherwise")
    var parameter: String
    @Guide(description: "For set: the new value as written, so 4.5 for 4.5%. 0 otherwise")
    var value: Double
    @Guide(description: "Whether the new value was written as a percent")
    var valueIsPercent: Bool
    @Guide(description: "The year it happens or starts, or 0 if not said")
    var year: Int
    @Guide(description: "The month, 1 to 12, or 0 if not said")
    var month: Int
    @Guide(description: "The day of the month, or 0 if not said")
    var day: Int
    @Guide(description: "How often it repeats", .anyOf(["once", "daily", "weekly", "fortnightly", "monthly", "quarterly", "yearly"]))
    var repeats: String
    @Guide(description: "One plain sentence on how you read the text, naming any guess")
    var explanation: String
}

/// Reads text with Apple's on-device model, guided into `GeneratedEvent`.
@available(iOS 26, *)
struct AppleModelReader: EventReader {
    func read(_ text: String, context: EventContext) async throws -> ParsedEvent {
        let session = LanguageModelSession(instructions: EventReadingPrompt.instructions(for: context))
        let answer: GeneratedEvent
        do {
            answer = try await session.respond(to: text, generating: GeneratedEvent.self,
                                               options: GenerationOptions(temperature: 0)).content
        } catch let error as LanguageModelSession.GenerationError {
            throw EventReadingError("Apple Intelligence couldn’t read that: \(error.localizedDescription)")
        }
        let isSet = answer.kind.lowercased() == "set"
        let draft = EventReadingDraft(slot: answer.slot, kind: answer.kind,
                                      amount: isSet ? nil : answer.amount,
                                      parameter: isSet && !answer.parameter.isEmpty ? answer.parameter : nil,
                                      value: isSet ? answer.value : nil, valueIsPercent: answer.valueIsPercent,
                                      year: answer.year, month: answer.month, day: answer.day,
                                      repeats: answer.repeats, explanation: answer.explanation)
        return try draft.parsedEvent(in: context)
    }
}
#endif
