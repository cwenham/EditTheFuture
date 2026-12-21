// etf-remote: a stand-in lender on this Mac, for trying paired devices without an iPhone
// (docs/DESIGN.md, 7). It reads plain language with a few simple rules, not a language model.
//
//   swift run etf-remote lend [--name "Stand-in"]   lend, and pair with any Mac that asks
//   swift run etf-remote list                       the devices it's paired with
//   swift run etf-remote forget                     forget them all (both roles)
//
// It can stand in for the Mac's side too, to try a lender such as the iPhone app from a terminal:
//
//   swift run etf-remote pair [--to NAME]           pair with a lender that's waiting to pair
//   swift run etf-remote ask "500 monthly from march"   have a paired lender read the text
//
// Its pairings are kept apart from the app's, under Keychain services of their own.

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
/// Pairings made while standing in for the Mac, as a borrower.
let borrowerStore = KeychainPairingStore(service: "com.editthefuture.pairing.stand-in-borrower")

/// The built-in scenario's slots, for a lender to read text against.
let sampleContext = EventContext(slots: [
    .init(name: "savings", title: "Savings", eventKinds: ["deposit", "withdraw"], parameters: ["rate", "monthly"], currency: "GBP"),
    .init(name: "fund", title: "Index fund", eventKinds: ["deposit", "withdraw"], parameters: ["growth"], currency: "GBP"),
    .init(name: "mortgage", title: "Mortgage", eventKinds: ["overpay"], parameters: ["rate"], currency: "GBP"),
], focused: "savings", today: Date())

/// Waits up to `seconds` for Bonjour to find something, then gives up.
func waitFor<T: Sendable>(_ seconds: Double, _ what: String, _ check: @escaping @Sendable () -> T?) async -> T {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if let found = check() { return found }
        try? await Task.sleep(for: .milliseconds(200))
    }
    fail("Found no \(what) on this network within \(Int(seconds)) seconds.")
}
switch arguments.first ?? "help" {
case "list":
    let borrowers = ((try? store.devices()) ?? []) + ((try? borrowerStore.devices()) ?? [])
    if borrowers.isEmpty { print("Paired with nobody.") }
    for device in borrowers {
        print("\(device.peer.name) (\(device.peer.platform)), paired \(device.pairedAt.formatted()), lends: \(device.lends.map(\.rawValue).sorted().joined(separator: ", "))")
    }

case "forget":
    for device in (try? store.devices()) ?? [] { try? store.remove(device.id) }
    for device in (try? borrowerStore.devices()) ?? [] { try? borrowerStore.remove(device.id) }
    print("Forgot every pairing.")

case "lend":
    let me: DeviceIdentity
    do { me = try store.identity(named: name) } catch { fail("\(error)") }
    let reader = RuleEventReader(note: "The stand-in on a Mac read this by rule, not with a language model")
    let lender = RemoteLender(identity: me, store: store, offers: [.parseEvent]) { call, borrower in
        guard case .parseEvent(let request) = call else { return .failed("The stand-in doesn't do that.") }
        print("\(borrower.peer.name) asks: “\(request.text)”")
        let result: RemoteResult
        do {
            result = .parsedEvent(try reader.reading(request.text, context: request.context))
        } catch {
            result = .failed(String(describing: error))
        }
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

case "pair":
    let target = option("--to")
    let me: DeviceIdentity
    do { me = try borrowerStore.identity(named: name) } catch { fail("\(error)") }
    let lock = NSLock()
    nonisolated(unsafe) var found: [RemoteBrowser.Found] = []
    let browser = RemoteBrowser(pairing: true) { results in lock.withLock { found = results } }
    browser.start()
    let terminal = Terminal()
    Task {
        print("Looking for a device waiting to pair (on the iPhone: Lend to Mac › Pair with a Mac)…")
        _ = await waitFor(60, "device waiting to pair") { lock.withLock { found.first } }
        try? await Task.sleep(for: .seconds(2))   // the rest that are waiting too
        let candidates = lock.withLock { found }.filter { target == nil || $0.name.localizedCaseInsensitiveContains(target!) }
        guard candidates.count == 1, let lender = candidates.first else {
            let names = lock.withLock { found }.map { "  \($0.name)" }.joined(separator: "\n")
            fail(candidates.isEmpty ? "None waiting to pair is called “\(target ?? "")”. Waiting:\n\(names)"
                                    : "Several are waiting to pair; choose one with --to NAME:\n\(names)")
        }
        print("Pairing with \(lender.name)…")
        do {
            let device = try await RemoteNetwork.pair(with: lender.endpoint, as: me, store: borrowerStore) { peer in
                print("\(peer.name) shows a six-digit code. Type it here: ", terminator: "")
                fflush(stdout)
                return await terminal.line()?.trimmingCharacters(in: .whitespaces)
            }
            print("Paired with \(device.peer.name). Try: etf-remote ask \"500 monthly from march\"")
            exit(0)
        } catch {
            fail("Didn't pair: \(error)")
        }
    }
    dispatchMain()

case "ask":
    guard arguments.count > 1 else { fail("Say what to read: etf-remote ask \"500 monthly from march\"") }
    let text = arguments.dropFirst().joined(separator: " ")
    let me: DeviceIdentity
    do { me = try borrowerStore.identity(named: name) } catch { fail("\(error)") }
    let lenders = ((try? borrowerStore.devices()) ?? []).filter { $0.role == .lender }
    guard !lenders.isEmpty else { fail("Paired with no lender. Run etf-remote pair first.") }
    let directory = LenderDirectory()
    directory.start()
    Task {
        _ = await waitFor(30, "paired lender") { directory.reachable.isEmpty ? nil : true }
        let borrower = RemoteBorrower(store: borrowerStore, connector: directory.connector(as: me, store: borrowerStore))
        do {
            let parsed = try await borrower.read(text, context: sampleContext)
            let event = parsed.event
            print("\(parsed.readBy ?? "A lender") read it as \(event.kind) \(event.values.map { "\($0.key) \($0.value.value)" }.sorted().joined(separator: ", "))"
                  + " in \(event.slot ?? "the focused slot"), \(event.at?.description ?? "at the cursor"), \(event.every?.rawValue ?? "once").")
            if let why = parsed.explanation { print(why) }
            exit(0)
        } catch {
            fail("Couldn't read it: \(error)")
        }
    }
    dispatchMain()

default:
    print("""
    etf-remote: a stand-in lender for trying paired devices without an iPhone.
      etf-remote lend [--name NAME]   lend, and pair with any Mac that asks
      etf-remote list                 the devices it's paired with
      etf-remote forget               forget them all
    Standing in for the Mac's side:
      etf-remote pair [--to NAME]     pair with a lender waiting to pair, typing the code it shows
      etf-remote ask TEXT             have a paired lender read TEXT as an event
    """)
}
