import Foundation
import FutureCommands

/// Typed text read as an event by someone else, a paired device's language model (docs/DESIGN.md, 7),
/// shown under the command bar until the person adds it or lets it go (docs/UI.md, 4).
public struct PlainReading: Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        /// Waiting for an answer.
        case asking
        /// Read: what would be added, and how the text was read.
        case ready(summary: String, explanation: String?)
        /// Why it can't be added.
        case failed(String)
    }

    public let text: String
    public internal(set) var stage: Stage
    /// Who read it: "Ann's iPhone".
    public internal(set) var readBy: String?
    var request: EventRequest?

    public var canAdd: Bool {
        if case .ready = stage { return true }
        return false
    }
}

extension ScenarioStore {
    /// The scenario as the person sees it, for a reader to name slots, events and parameters by.
    public func eventContext() -> EventContext {
        EventContext(slots: slots.map { slot in
                         EventContext.Slot(name: slot.name, title: slot.title, eventKinds: slot.eventKinds,
                                           parameters: slot.parameters, currency: slot.hasMoney ? slot.currency.code : nil)
                     },
                     focused: slots.indices.contains(focusedIndex) ? focused.name : nil,
                     today: now)
    }

    /// Asks the event reader to read `text`. Nothing changes until the person adds what it read.
    package func readPlainLanguage(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let reader = eventReader, !text.isEmpty else { return }
        plainReadingTask?.cancel()
        plainReading = PlainReading(text: text, stage: .asking)
        let context = eventContext()
        plainReadingTask = Task { [weak self] in
            let result: Result<ParsedEvent, Error>
            do {
                result = .success(try await reader.read(text, context: context))
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled else { return }
            self?.receiveReading(result, of: text)
        }
    }

    func receiveReading(_ result: Result<ParsedEvent, Error>, of text: String) {
        guard plainReading?.text == text else { return }
        var reading = PlainReading(text: text, stage: .asking)
        switch result {
        case .failure(let error):
            reading.stage = .failed(String(describing: error))
        case .success(let parsed):
            reading.readBy = parsed.readBy
            reading.request = parsed.event
            // A reading with no date is for the cursor, as the command bar's events are.
            switch describe(parsed.event, now: cursor) {
            case .success(let summary): reading.stage = .ready(summary: summary, explanation: parsed.explanation)
            case .failure(let problem): reading.stage = .failed(problem.description)
            }
        }
        plainReading = reading
    }

    /// Adds what was read, and clears the command bar if it still holds the text.
    package func addPlainReading() {
        guard let reading = plainReading, reading.canAdd, let request = reading.request else { return }
        if addEvent(request, now: cursor).ok,
           commandText.trimmingCharacters(in: .whitespacesAndNewlines) == reading.text {
            commandText = ""
        }
        plainReading = nil
    }

    package func dismissPlainReading() {
        plainReadingTask?.cancel()
        plainReadingTask = nil
        if plainReading != nil { plainReading = nil }
    }
}
