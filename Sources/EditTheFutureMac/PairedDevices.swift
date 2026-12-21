#if os(macOS)
import AppKit
import Foundation
import FutureCommands
import FutureRemote
import Observation

/// The devices this Mac borrows from (docs/DESIGN.md, 7): pairing with them, finding them on the
/// local network, and reading plain language through them. Pairings and keys are in the Keychain.
@MainActor @Observable
final class PairedDevices {
    /// Where pairing has got to, for Settings.
    enum PairingStep: Equatable {
        /// Looking for devices open for pairing.
        case looking([RemoteBrowser.Found])
        case connecting(String)
        /// The lender has answered and shows a code; the person types it here.
        case enterCode(String)
        case failed(String)
        case paired(String)
    }

    private(set) var lenders: [PairedDevice] = []
    /// Lenders Bonjour sees on this network now.
    private(set) var reachable: Set<UUID> = []
    private(set) var pairing: PairingStep?
    private(set) var problem: String?
    /// Called when there starts or stops being someone to read plain language.
    @ObservationIgnored var readerChanged: ((any EventReader)?) -> Void = { _ in }

    @ObservationIgnored private let store: any PairingStore
    @ObservationIgnored private var me: DeviceIdentity?
    @ObservationIgnored private var directory: LenderDirectory?
    @ObservationIgnored private var borrower: RemoteBorrower?
    @ObservationIgnored private var pairingBrowser: RemoteBrowser?
    @ObservationIgnored private var pairingTask: Task<Void, Never>?
    @ObservationIgnored private var codeWaiter: CheckedContinuation<String?, Never>?

    init(store: any PairingStore = KeychainPairingStore()) {
        self.store = store
    }

    /// What reads plain language now: the paired lenders, or nil when there are none.
    var reader: (any EventReader)? { lenders.isEmpty ? nil : borrower }

    /// Loads the pairings and, if there are any, starts looking for them on the network. With none,
    /// nothing touches the network, so the Local Network prompt waits until the person pairs.
    func start() {
        do {
            let name = Host.current().localizedName ?? "Mac"
            let me = try store.identity(named: name)
            self.me = me
            let directory = LenderDirectory { [weak self] ids in
                Task { @MainActor in self?.setReachable(ids) }
            }
            self.directory = directory
            borrower = RemoteBorrower(store: store, connector: directory.connector(as: me, store: store))
            reload()
        } catch {
            problem = String(describing: error)
        }
    }

    func isReachable(_ device: PairedDevice) -> Bool { reachable.contains(device.id) }

    private func setReachable(_ ids: Set<UUID>) {
        if ids != reachable { reachable = ids }
    }

    private func reload() {
        let wasEmpty = lenders.isEmpty
        do {
            let found = try store.devices().filter { $0.role == .lender }
            if found != lenders { lenders = found }
            if problem != nil { problem = nil }
        } catch {
            problem = String(describing: error)
        }
        if lenders.isEmpty { directory?.stop() } else if wasEmpty { directory?.start() }
        readerChanged(reader)
    }

    // MARK: Pairing

    func startPairing() {
        cancelPairing()
        pairing = .looking([])
        let browser = RemoteBrowser(pairing: true) { [weak self] found in
            Task { @MainActor in
                guard let self, case .looking(let old) = self.pairing else { return }
                let sorted = found.sorted { $0.name < $1.name }
                if sorted != old { self.pairing = .looking(sorted) }
            }
        }
        pairingBrowser = browser
        browser.start()
    }

    func pair(with device: RemoteBrowser.Found) {
        guard let me else { return }
        pairingBrowser?.stop()
        pairingBrowser = nil
        pairing = .connecting(device.name)
        let store = self.store
        pairingTask = Task { [weak self] in
            do {
                let paired = try await RemoteNetwork.pair(with: device.endpoint, as: me, store: store) { [weak self] lender in
                    await self?.askForCode(lender.name)
                }
                guard let self, !Task.isCancelled else { return }
                self.pairing = .paired(paired.peer.name)
                self.reload()
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.pairing = .failed((error as? RemoteError)?.description ?? String(describing: error))
            }
        }
    }

    private func askForCode(_ name: String) async -> String? {
        await withCheckedContinuation { continuation in
            codeWaiter?.resume(returning: nil)
            codeWaiter = continuation
            pairing = .enterCode(name)
        }
    }

    func submit(code: String) {
        if case .enterCode(let name) = pairing { pairing = .connecting(name) }
        codeWaiter?.resume(returning: code)
        codeWaiter = nil
    }

    func cancelPairing() {
        codeWaiter?.resume(returning: nil)
        codeWaiter = nil
        pairingTask?.cancel()
        pairingTask = nil
        pairingBrowser?.stop()
        pairingBrowser = nil
        if pairing != nil { pairing = nil }
    }

    /// Forgets a device: its key goes, and it can't be used again without pairing.
    func unpair(_ device: PairedDevice) {
        do {
            try store.remove(device.id)
        } catch {
            problem = String(describing: error)
        }
        if let borrower { Task { await borrower.disconnect(device.id) } }
        reload()
    }
}
#endif
