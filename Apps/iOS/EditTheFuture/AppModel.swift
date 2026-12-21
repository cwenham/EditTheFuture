import Foundation
import Observation
import FutureCommands
import FutureDocument
import FutureFiles
import FutureKit

/// The app's state: the scenario open now, and lending to paired Macs.
@MainActor
@Observable
final class AppModel {
    private(set) var document: ScenarioDocument?
    /// Why the first scenario couldn't be opened, to show in its place.
    private(set) var failure: String?
    var showsScenarios = false
    var showsLending = false
    let lending = Lending()

    @ObservationIgnored private let trust = ScenarioTrust()
    @ObservationIgnored private var isOpening = false
    private static let lastScenarioKey = "scenario.lastOpened"

    /// Opens the scenario used last, else the first in the folder, else a new copy of "Home & money".
    func start() async {
        guard document == nil, !isOpening else { return }
        do {
            let last = UserDefaults.standard.string(forKey: Self.lastScenarioKey).map { URL(fileURLWithPath: $0) }
            await open(try ScenarioLibrary.initial(lastOpened: last))
        } catch {
            failure = "Edit The Future couldn’t set up its Scenarios folder: \(error.localizedDescription)"
        }
        lending.becameActive()
    }

    /// Opens a scenario in place of the one open now.
    func open(_ package: ScenarioPackage) async {
        guard !isOpening, package != document?.package else { return }
        isOpening = true
        defer { isOpening = false }
        do {
            let opened = try await ScenarioDocument.open(package, trust: trust)
            if let old = document {
                document = nil
                await old.close()
            }
            opened.store.eventReader = lending.localReader
            UserDefaults.standard.set(opened.package.url.path, forKey: Self.lastScenarioKey)
            opened.onMove = { package in
                UserDefaults.standard.set(package.url.path, forKey: Self.lastScenarioKey)
            }
            document = opened
            failure = nil
        } catch {
            if document == nil {
                failure = "“\(package.name)” can’t be opened: \(error)\n\nFix \(ScenarioFormat.fileName) in the Files app, then try again."
            } else {
                document?.store.say("“\(package.name)” can’t be opened: \(error)", isError: true)
            }
        }
    }

    /// What the scenario list asks of the app.
    func scenarioActions() -> ScenarioMenuActions {
        ScenarioMenuActions(
            folder: ScenarioLibrary.folder,
            current: { [weak self] in self?.document?.package },
            save: { [weak self] in _ = self?.document?.save() },
            open: { [weak self] package in Task { await self?.open(package) } },
            showInFinder: {},
            openOther: {})
    }

    func becameActive() {
        document?.checkFile(force: true)
        lending.becameActive()
    }

    /// iOS suspends the app soon after it leaves the screen, so it saves and stops lending first.
    func wentToBackground() {
        _ = document?.save()
        if let document { Task { await document.saveResults() } }
        lending.wentToBackground()
    }
}
