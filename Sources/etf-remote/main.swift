// etf-remote: a stand-in lender on this Mac, for trying paired devices without an iPhone
// (docs/DESIGN.md, 7). It reads plain language with a few simple rules, not a language model.
//
//   swift run etf-remote lend [--name "Stand-in"]   lend, and pair with any Mac that asks
//   swift run etf-remote list                       the borrowers it's paired with
//   swift run etf-remote forget                     forget them all
//
// Its pairings are kept apart from the app's, under their own Keychain service.

import Foundation
import FutureCommands
import FutureRemote

setvbuf(stdout, nil, _IOLBF, 0)
let store = KeychainPairingStore(service: "com.editthefuture.pairing.stand-in")
var arguments = Array(CommandLine.arguments.dropFirst())

@MainActor func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
    defer { arguments.removeSubrange(index...(index + 1)) }
    return arguments[index + 1]
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

/// Reads lines from the terminal off the main thread, one at a time when asked.
actor Terminal {
    func line() async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: readLine()) }
        }
    }
}

let name = option("--name") ?? "Stand-in on \(Host.current().localizedName ?? "this Mac")"
switch arguments.first ?? "help" {
case "list":
    let borrowers = (try? store.devices()) ?? []
    if borrowers.isEmpty { print("Paired with nobody.") }
    for device in borrowers {
        print("\(device.peer.name) (\(device.peer.platform)), paired \(device.pairedAt.formatted()), lends: \(device.lends.map(\.rawValue).sorted().joined(separator: ", "))")
    }

case "forget":
    for device in (try? store.devices()) ?? [] { try? store.remove(device.id) }
    print("Forgot every pairing.")

case "lend":
    let me: DeviceIdentity
    do { me = try store.identity(named: name) } catch { fail("\(error)") }
    let lender = RemoteLender(identity: me, store: store, offers: [.parseEvent]) { call, borrower in
        guard case .parseEvent(let request) = call else { return .failed("The stand-in doesn't do that.") }
        print("\(borrower.peer.name) asks: “\(request.text)”")
        let result = StandInReader.read(request.text, context: request.context)
        switch result {
        case .parsedEvent(let parsed): print("  read as \(parsed.event.kind) \(parsed.event.values) \(parsed.event.at?.description ?? "at the cursor") \(parsed.event.every?.rawValue ?? "once")")
        case .failed(let why): print("  couldn't: \(why)")
        }
        return result
    }
    let listener = RemoteListener(lender: lender, store: store)
    let terminal = Terminal()
    Task {
        do {
            try await listener.start()
            print("\(me.name) lends “Events in plain language” on this network, and is ready to pair.")
            print("In Edit The Future: Settings › Paired Devices › Pair a Device…   (Ctrl-C to stop)")
            while true {
                let paired = try await listener.pairOnce(lends: [.parseEvent]) { borrower, code in
                    print("\n\(borrower.name) wants to pair. The code is  \(code)")
                    print("Type it on \(borrower.name). Allow it here? [y/N] ", terminator: "")
                    fflush(stdout)
                    return (await terminal.line())?.lowercased().hasPrefix("y") == true
                }
                print("Paired with \(paired.peer.name). Waiting for another pairing, and lending.")
            }
        } catch {
            fail("Stopped: \(error)")
        }
    }
    dispatchMain()

default:
    print("""
    etf-remote: a stand-in lender for trying paired devices without an iPhone.
      etf-remote lend [--name NAME]   lend, and pair with any Mac that asks
      etf-remote list                 the borrowers it's paired with
      etf-remote forget               forget them all
    """)
}

/// Plain language by rule: an amount, whether it goes in or out, how often, and from when. Enough
/// to try the app's side; the iPhone app uses Apple's language model instead.
enum StandInReader {
    static func read(_ text: String, context: EventContext) -> RemoteResult {
        let lower = text.lowercased()
        let words = lower.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        var notes: [String] = []

        guard let (index, amount) = words.enumerated().lazy.compactMap({ offset, word in number(word).map { (offset, $0) } }).first else {
            return .failed("The stand-in found no amount in “\(text)”.")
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
            at = date(Array(words[(from + 1)...]), today: context.today)
            if at == nil { notes.append("no date understood after “\(words[from])”, so at the cursor") }
        }

        let slot = context.slots.first { lower.contains($0.title.lowercased()) || lower.contains($0.name.lowercased()) }?.name
        let event = EventRequest.money(out ? -abs(amount) : abs(amount), slot: slot, at: at, every: every)
        notes.insert("The stand-in on a Mac read this by rule, not with a language model", at: 0)
        return .parsedEvent(ParsedEvent(event: event, explanation: notes.joined(separator: "; ") + "."))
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
        let calendar = Calendar(identifier: .gregorian)
        let now = calendar.dateComponents(in: TimeZone(identifier: "UTC")!, from: today)
        if words.count > 1, let year = Int(words[1]) { return PartialDate(year: year, month: month, day: 1) }
        let year = (now.year ?? 2026) + (month <= (now.month ?? 1) ? 1 : 0)
        return PartialDate(year: year, month: month, day: 1)
    }
}
