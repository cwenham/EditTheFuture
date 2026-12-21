import Foundation
import Observation
import UIKit
import FutureCommands
import FutureRemote

/// Lending this phone's language model to paired Macs (docs/DESIGN.md, 7). While the app is open and
/// a Mac is paired, it listens on the local network for that Mac's calls; pairing listens only while
/// the person has asked to pair. iOS suspends the app soon after it leaves the screen, so lending
/// stops then and starts again when it comes back.
@MainActor
@Observable
final class Lending {
    /// A Mac asking to pair, with the code both screens show.
    struct PairingRequest: Identifiable, Equatable {
        let id = UUID()
        let device: String
        let code: String
    }

    /// One call a Mac made, for the lending screen.
    struct Call: Identifiable, Equatable {
        let id = UUID()
        let device: String
        let text: String
        var answer: String?
        var failed = false
        let at: Date
    }

    /// Who reads plain language here, or why nobody does.
    private(set) var reader: PhoneReaders.Choice
    private(set) var paired: [PairedDevice] = []
    private(set) var isListening = false
    private(set) var isPairing = false
    private(set) var pairingRequest: PairingRequest?
    /// What happened last, such as "Paired with iMac" or why lending stopped.
    private(set) var status: String?
    private(set) var calls: [Call] = []
    /// While the lending screen is up, the phone stays awake.
    var keepsAwake = false {
        didSet { UIApplication.shared.isIdleTimerDisabled = keepsAwake }
    }

    @ObservationIgnored private let store = KeychainPairingStore()
    @ObservationIgnored private var listener: RemoteListener?
    @ObservationIgnored private var pairingTask: Task<Void, Never>?
    @ObservationIgnored private var answer: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var active = false

    init() {
        reader = PhoneReaders.choose()
    }

    /// The reader for the phone's own ask bar.
    var localReader: (any EventReader)? { reader.reader }

    /// What this phone can lend now: reading events, where something here reads them.
    var offers: Set<Capability> { reader.reader == nil ? [] : [.parseEvent] }

    var lendingNote: String? {
        guard isListening, !paired.isEmpty else { return nil }
        return "Lending to " + paired.map(\.peer.name).joined(separator: ", ")
    }

    // MARK: Starting and stopping

    func becameActive() {
        active = true
        reader = PhoneReaders.choose()
        refreshPaired()
        Task { await startLending() }
    }

    func wentToBackground() {
        active = false
        cancelPairing()
        listener?.stop()
        listener = nil
        isListening = false
        keepsAwake = false
    }

    /// Listens for paired Macs, when there are any and something here reads plain language.
    private func startLending() async {
        guard active, !offers.isEmpty else {
            listener?.stop()
            listener = nil
            isListening = false
            return
        }
        guard !paired.isEmpty || isPairing else { return }
        do {
            let listener = try makeListener()
            try await listener.start()
            isListening = listener.port != nil
        } catch {
            isListening = false
            status = "Couldn’t lend on this network: \(error)"
        }
    }

    private func makeListener() throws -> RemoteListener {
        if let listener { return listener }
        let me = try store.identity(named: UIDevice.current.name)
        let reader = self.reader.reader
        let lender = RemoteLender(identity: me, store: store, offers: offers) { [weak self] call, borrower in
            guard case .parseEvent(let request) = call, let reader else {
                return .failed("This iPhone doesn’t read plain language.")
            }
            let id = await self?.began(request.text, from: borrower.peer.name)
            do {
                let parsed = try await reader.read(request.text, context: request.context)
                await self?.finished(id, answer: parsed.explanation ?? "Read it.", failed: false)
                return .parsedEvent(parsed)
            } catch {
                await self?.finished(id, answer: String(describing: error), failed: true)
                return .failed(String(describing: error))
            }
        }
        let listener = RemoteListener(lender: lender, store: store)
        self.listener = listener
        return listener
    }

    private func began(_ text: String, from device: String) -> UUID {
        let call = Call(device: device, text: text, at: Date())
        calls.insert(call, at: 0)
        if calls.count > 20 { calls.removeLast(calls.count - 20) }
        return call.id
    }

    private func finished(_ id: UUID?, answer: String, failed: Bool) {
        guard let index = calls.firstIndex(where: { $0.id == id }) else { return }
        calls[index].answer = answer
        calls[index].failed = failed
    }

    private func refreshPaired() {
        let devices = ((try? store.devices()) ?? []).filter { $0.role == .borrower }.sorted { $0.pairedAt < $1.pairedAt }
        if devices != paired { paired = devices }
    }

    // MARK: Pairing

    /// Listens for one Mac asking to pair, until it has paired or the person cancels.
    func beginPairing() {
        guard !isPairing, !offers.isEmpty else { return }
        isPairing = true
        status = nil
        pairingTask = Task { [weak self] in
            guard let self else { return }
            do {
                let listener = try self.makeListener()
                let lends = self.offers
                let device = try await listener.pairOnce(lends: lends) { [weak self] borrower, code in
                    await self?.ask(borrower.name, code: code) ?? false
                }
                self.status = "Paired with \(device.peer.name). It can borrow “\(Capability.parseEvent.title)” while this app is open."
                self.refreshPaired()
                self.isListening = listener.port != nil
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { self.status = "Pairing stopped: \(error)" }
            }
            self.isPairing = false
            self.pairingRequest = nil
            self.pairingTask = nil
        }
    }

    func cancelPairing() {
        answer?.resume(returning: false)
        answer = nil
        pairingTask?.cancel()
        pairingTask = nil
        if isPairing { isPairing = false }
        if pairingRequest != nil { pairingRequest = nil }
    }

    /// Shows the code and waits for Allow or Don't Allow.
    private func ask(_ device: String, code: String) async -> Bool {
        answer?.resume(returning: false)
        return await withCheckedContinuation { continuation in
            answer = continuation
            pairingRequest = PairingRequest(device: device, code: code)
        }
    }

    func respond(allow: Bool) {
        pairingRequest = nil
        answer?.resume(returning: allow)
        answer = nil
        if !allow { status = "Didn’t pair. The Mac can ask again while this screen waits." }
    }

    /// Forgets a Mac: it can't borrow again without pairing.
    func unpair(_ device: PairedDevice) {
        try? store.remove(device.id)
        refreshPaired()
        status = "Forgot \(device.peer.name)."
        if paired.isEmpty, !isPairing {
            listener?.stop()
            listener = nil
            isListening = false
        } else {
            Task { try? await listener?.start() }
        }
    }
}
