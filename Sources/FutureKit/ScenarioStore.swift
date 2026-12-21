import Foundation
import CoreGraphics
import Observation
import FutureCommands
import FutureDocument
import FutureEngine
import FutureFeeds
import FutureFormula
import FutureScript
import FutureSimulation
import FutureVisuals

/// The app's state for one scenario: its slots, what's focused, the cursor, the visible range, the
/// side pane, the command bar and undo. Views read `timelineState()`, `cursorState()` and
/// `statusText()` separately.
///
/// The scenario itself lives in a `ScenarioEngine` actor on a thread of its own. The store keeps
/// the latest results (`computed`) and draws only from those, so the main thread never waits for
/// the engine. Edits, fetches and previews go to the engine one at a time, in order.
@MainActor
@Observable
public final class ScenarioStore {
    public struct SlotInfo: Identifiable, Sendable {
        /// Stays the same for the slot's life, whatever happens to other slots.
        public let id: UUID
        /// 1-based position, as on the slot chips and hardware buttons. Positions can have gaps.
        public let key: Int
        /// Name used in formulas, e.g. "IndexFund".
        public let name: String
        /// Name shown to people, e.g. "Index fund".
        public let title: String
        /// The model's name, e.g. "Savings account".
        public let model: String
        public let kind: ModelKind
        public let variable: String
        public let colorHex: String
        /// Whether the color was chosen, rather than taken from the slot's position.
        public let hasOwnColor: Bool
        public let format: ValueFormat
        /// What its money is in: its own currency, else the scenario's.
        public let currency: Currency
        /// A currency of its own, or nil when it follows the scenario's.
        public let ownCurrency: Currency?
        /// How its numbers and money are written: its currency's own style, or the scenario's choice.
        public let writing: MoneyWriting
        /// Money it reads from slots in other currencies, converted as it's read (docs/DESIGN.md, 5.11).
        public let conversions: [SlotConversion]
        /// "Savings account · Formula · monthly".
        public let summary: String
        public let reads: String?
        /// Kinds of event the slot's formula handles, e.g. ["deposit", "withdraw"].
        public let eventKinds: [String]
        /// Parameters that `set` events can change.
        public let parameters: [String]
        /// The parameters with their labels, ranges and the values the slot starts with.
        public let parameterValues: [SlotValue]
        /// Starting values (`init` lines), such as a starting balance.
        public let startingValues: [SlotValue]
        /// What the graph can show.
        public let outputs: [SlotOutput]
        /// Kinds of event the slot sends, e.g. ["Heatwave"].
        public let emits: [String]
        /// Why the slot can't run, or nil when it runs (docs/UI.md, 5.7).
        public let pausedReason: String?
        /// What's drawn behind its graph when it's focused (docs/DESIGN.md, 9.6).
        public var backdrop: BackdropBinding? = nil

        public var color: RGBA { RGBA(hex: colorHex) }
        public var isPaused: Bool { pausedReason != nil }

        /// How the graph's values are written: "£41,223", "41.223 €".
        public var style: ValueStyle { ValueStyle(format, currency: currency, writing: writing) }

        /// How its money is written, whatever the graph shows.
        public var money: ValueStyle { ValueStyle(.currency, currency: currency, writing: writing) }

        /// Whether anything in the slot is money: what the graph shows, a parameter or starting
        /// value, or money it reads from another slot. The Slot tab offers a currency only then.
        public var hasMoney: Bool {
            format == .currency || !conversions.isEmpty || (parameterValues + startingValues).contains { $0.quantity == .currency }
        }

        public var isScript: Bool {
            if case .script = kind { return true }
            return false
        }

        /// Whether it's a simulation module built into the app, with no text to edit (docs/DESIGN.md, 6.5).
        public var isModule: Bool {
            if case .module = kind { return true }
            return false
        }

        /// Whether it's a WebAssembly plug-in, built elsewhere, with no text to edit (docs/DESIGN.md, 6.6).
        public var isPlugin: Bool {
            if case .plugin = kind { return true }
            return false
        }

        /// Whether its model is text the Formula tab can edit: a formula or a script.
        public var hasText: Bool { !isModule && !isPlugin }

        /// What the slot's text is: "formula" or "script".
        public var noun: String { isScript ? "script" : "formula" }
    }

    /// The side pane's tabs (docs/UI.md, section 3).
    public enum SidePaneTab: String, Sendable {
        case event, slot
        /// The focused slot's formula editor (docs/UI.md, 5.7).
        case formula
    }

    /// Which model picker is open (docs/UI.md, 5.7).
    public enum PickerRequest: Equatable, Sendable {
        /// Adding a model at a 0-based position.
        case add(position: Int)
        /// Changing a slot's model.
        case change(slot: UUID)
    }

    private enum Change {
        case addedEvent(slot: UUID, Event)
        case addedRule(slot: UUID, RecurringEvent)
        /// An authored event or repeating event was changed in the add-event pane (`new`), or deleted
        /// (nil). `at` is where it was in its slot's list of events or of repeating events.
        case changedEvent(slot: UUID, old: EventDraft.Built, at: Int, new: EventDraft.Built?)
        /// Slots were added, removed, moved or changed. Undo puts the old list back.
        case slots(before: [SlotConfig], after: [SlotConfig], focusBefore: UUID?, focusAfter: UUID?)
        /// The scenario's name, start or seed was changed in the app (docs/UI.md, 3).
        case settings(before: ScenarioSettings, after: ScenarioSettings)
    }

    /// A parameter or starting value being dragged on its slider.
    struct ParameterDrag {
        let slot: UUID
        let name: String
        var value: Double
    }

    /// The largest magnitude a plot's range reaches. Leaves headroom so the range, its padding and
    /// its tick steps never overflow to infinity.
    nonisolated static let plotLimit = 1e300

    nonisolated static func clampToPlot(_ value: Double) -> Double {
        value.isNaN ? 0 : min(max(value, -plotLimit), plotLimit)
    }

    /// A lane's vertical range: its values with a little room above and below. Always a valid,
    /// finite range, whatever the values (building a range whose bounds are out of order traps).
    public nonisolated static func laneDomain(low: Double, high: Double) -> ClosedRange<Double> {
        let a = clampToPlot(low), b = clampToPlot(high)
        let low = min(a, b), high = max(a, b)
        let pad = max((high - low) * 0.12, max(abs(low), abs(high)) * 0.01, 1e-9)
        let lower = low - pad, upper = high + pad
        return lower < upper ? lower...upper : (low - 1)...(low + 1)
    }

    /// An hour: close enough to watch a worm that spreads in minutes (docs/UI.md, 2.5).
    public static let minimumSpan: TimeInterval = 3_600
    public static let maximumSpan: TimeInterval = 80 * 365.2425 * 86_400
    /// Slot positions in a bank, as on the chips and hardware.
    public static let bankSize = Scenario.bankSize

    public internal(set) var name: String
    /// The slots in position order. Positions can have gaps; `SlotInfo.key` is the position.
    public private(set) var slots: [SlotInfo]
    public let now: Date
    public private(set) var start: Date
    /// How far back the view and the cursor reach: the scenario's start, or the first reading a
    /// slot's graph draws when that's earlier. Before the start there are only readings (docs/UI.md, 5.1).
    @ObservationIgnored public private(set) var earliest: Date
    /// The scenario's own seed, or nil for the engine's (docs/DESIGN.md, 4.4).
    public private(set) var seed: UInt64?
    /// The currency the scenario's file names, or nil when it doesn't name one (docs/DESIGN.md, 15.2).
    public private(set) var currencySetting: Currency?
    /// What the scenario's money is in, unless a slot has a currency of its own. US dollars when
    /// the file doesn't say, as before scenarios had currencies.
    public var currency: Currency { currencySetting ?? .usd }
    /// Where exchange rates come from, as the file says: nil for the ECB's (docs/DESIGN.md, 5.11).
    public private(set) var rateSetting: ExchangeRateSource?
    public var rateSource: ExchangeRateSource { rateSetting ?? .ecb }
    /// How numbers are written, as the file says: nil for each currency in its own style.
    public private(set) var numberSetting: NumberStyle?
    /// The rates money is converted at when one slot reads it from a slot in another currency.
    public internal(set) var exchangeRates = ExchangeRates.none
    /// Whether rates are being fetched, when they were checked, and what went wrong.
    public internal(set) var rateStatus = RateStatus()

    /// The scenario's money settings, for building slots.
    var money: ScenarioMoney {
        ScenarioMoney(currency: currency, numbers: numberSetting, converts: rateSource != .none, rates: exchangeRates)
    }
    /// Connections and event routes between the slots that run.
    public private(set) var linkCount: Int

    public private(set) var focusedIndex = 0 {
        didSet { if focusedIndex != oldValue { requestFields() } }
    }
    /// Other slots drawn over the focused graph in their own colours, in the order they were added
    /// (docs/UI.md, 5.12). Never holds the focused slot.
    public internal(set) var overlaidIDs: [UUID] = []
    public private(set) var cursor: Date {
        didSet { if cursor != oldValue { requestFields() } }
    }
    /// Whether the cursor follows the pointer, or waits for it to move after a command placed the
    /// cursor (`pointerHovered(at:fraction:)`).
    @ObservationIgnored private(set) var pointerHold = PointerHold.following
    /// A curve search on its way for a slot just given a model, and the view it was asked from.
    @ObservationIgnored private var curveWait: CurveWait?
    /// The view easing to a new place, and how long that takes; tests set 0 to jump.
    @ObservationIgnored private var glideTask: Task<Void, Never>?
    @ObservationIgnored var glideDuration: TimeInterval = 1
    public private(set) var frame: TimeFrame
    /// Bumped whenever the scenario's data changes, so views refresh.
    public private(set) var revision = 0

    /// Draws every date again, after `DateText.monthFirst` changes.
    public func redrawDates() { revision += 1 }
    public private(set) var message: String?
    public private(set) var messageIsError = false
    /// How many messages have been said, so a request from outside can tell whether it got one.
    @ObservationIgnored private(set) var messageCount = 0
    /// Incremented to ask the view to focus the command bar.
    package private(set) var commandBarFocusRequest = 0

    package var opacity = 0.86
    /// Whether the panel blurs what's behind it. Off, it's clear, so numbers in the windows
    /// beneath can be read through it (docs/UI.md, 2.1).
    package var blursBehind = true
    public var commandText = ""
    /// Reads typed text the command bar doesn't understand as an event, through a paired device
    /// (docs/DESIGN.md, 7). nil when nothing can.
    @ObservationIgnored public var eventReader: (any EventReader)?
    /// A reading of typed text: being asked for, ready to add, or why it can't be (docs/UI.md, 4).
    package internal(set) var plainReading: PlainReading?
    @ObservationIgnored var plainReadingTask: Task<Void, Never>?

    /// Which tab the side pane shows.
    public var sidePane = SidePaneTab.event
    /// The model picker that's open, if any.
    public var picker: PickerRequest?
    /// The feed setup screen that's open, if any (docs/UI.md, 5.10).
    public var feedSetup: FeedSetupRequest?
    /// The scenario menu's form, while it's open (docs/UI.md, 3).
    public var scenarioForm: ScenarioForm?
    /// What a new scenario's form starts with, chosen in Settings; by default the open scenario's.
    public var newScenarioDefaults = NewScenarioDefaults()
    /// Each feed's state, for the Slot tab. `FeedCenter` keeps it (docs/DESIGN.md, 15.8).
    public internal(set) var feedStatuses: [FeedKey: FeedStatus] = [:]
    /// Asks for feeds to be fetched now: one slot's, or every slot's with nil.
    @ObservationIgnored public var onRefreshFeeds: ((UUID?) -> Void)?
    /// Where feeds' sign-ins are kept. Tests use one in memory.
    /// The modules, backdrops and models it may use, and where feed sign-ins are kept.
    @ObservationIgnored public let configuration: ScenarioConfiguration
    @ObservationIgnored public var credentials: any CredentialStore
    /// How feeds reach the network. Tests answer from fixtures.
    @ObservationIgnored public var feedTransport: any FeedTransport
    /// The focused graph's readings as samples, by readings digest and variable, so drawing
    /// doesn't rebuild them every frame.
    @ObservationIgnored var readingSamples: (key: String, samples: [Sample])?
    /// The slot whose removal is waiting to be confirmed in the Slot tab.
    public internal(set) var pendingRemoval: UUID?

    /// The event in the add-event pane. Always present; it targets the focused slot and starts at now.
    /// Counts events added, changed or deleted through the event editor, so a sheet holding it can
    /// close when one is (docs/UI.md, 9).
    public private(set) var eventEditsFinished = 0
    package func finishedEventEdit() { eventEditsFinished += 1 }
    public var eventDraft = EventDraft(slotIndex: 0, date: .distantPast, kind: .setParameter) {
        didSet {
            guard eventDraft != oldValue else { return }
            updateDraftPreview()
            // Parameter values are read at the draft's date, for the pane's "now" hint.
            if eventDraft.date != oldValue.date || eventDraft.slotIndex != oldValue.slotIndex { requestData(force: true) }
        }
    }
    /// The draft slot's line with the draft event applied, for the dashed preview. Empty until the draft is complete.
    public internal(set) var draftPreview: [Sample] = []
    public internal(set) var draftError: String?
    /// The authored event the add-event pane is changing, after its marker was clicked (docs/UI.md, 5.4).
    public internal(set) var editingEvent: EditedEvent?
    /// Whether the pane is asking to confirm deleting the event being edited.
    public internal(set) var confirmingEventDeletion = false
    /// Incremented to ask the pane to focus its amount field.
    package internal(set) var eventFieldFocusRequest = 0
    /// Set when the Event tab should focus its field as soon as it appears.
    @ObservationIgnored package var focusEventFieldOnAppear = false
    /// How far ahead the latest preview was requested.
    @ObservationIgnored var previewThrough = Date.distantPast
    /// Identifies the newest preview request; older results are dropped.
    @ObservationIgnored var previewSequence = 0

    /// The focused slot's line while a parameter's slider is dragged, or with the formula being
    /// edited, drawn dashed.
    public internal(set) var parameterPreview: [Sample] = []
    @ObservationIgnored var parameterDrag: ParameterDrag?
    @ObservationIgnored var parameterPreviewSequence = 0
    /// Refit's sheet over the Slot tab, while it's open (docs/UI.md, 5.11).
    public internal(set) var refit: RefitState?
    /// Slots that have readings of one of their values, so Refit can run for them.
    public internal(set) var refittable: Set<UUID> = []
    @ObservationIgnored var refitTask: Task<Void, Never>?
    @ObservationIgnored var refitFlag: CancelFlag?
    @ObservationIgnored var refitSequence = 0
    /// The range Refit's dashed preview covers, while it shows one.
    @ObservationIgnored var refitPreviewRange: (from: Date, through: Date)?
    /// The Predict with menu, while it's open (docs/UI.md, 5.11).
    public internal(set) var predict: PredictState?
    /// The selected model's held-back test, drawn dotted on the graph.
    public internal(set) var heldBack: HeldBackLine?
    @ObservationIgnored var predictTask: Task<Void, Never>?
    @ObservationIgnored var predictFlag: CancelFlag?
    @ObservationIgnored var predictSequence = 0
    /// The menu's models, by row id.
    @ObservationIgnored var predictCandidates: [String: PredictCandidate] = [:]
    /// Scores kept by model, values, readings and window, until one of those changes.
    @ObservationIgnored var predictScores: [String: PredictState.Phase] = [:]
    /// Why a slot's models can't be compared, kept the same way.
    @ObservationIgnored var predictProblems: [String: String] = [:]
    /// The model and values the menu's dashed preview shows, and the range it covers.
    @ObservationIgnored var predictPreview: (id: String, values: [String: Double], from: Date, through: Date)?
    /// The slot `parameterPreview` belongs to, while a slider is dragged or a formula edited.
    @ObservationIgnored var previewSlot: UUID?
    /// Slots whose latest readings left the range their model projected (docs/UI.md, 5.6).
    public internal(set) var drifts: [UUID: DriftAlert] = [:]
    /// Each slot's last drift check, with what it depended on, so it isn't checked again for nothing.
    @ObservationIgnored var driftChecked: [UUID: (key: String, outcome: DriftOutcome?)] = [:]
    @ObservationIgnored var driftTask: Task<Void, Never>?
    @ObservationIgnored var driftFlag: CancelFlag?
    @ObservationIgnored var driftSequence = 0
    /// How long after a change the check waits, in case more changes follow (feeds bring readings
    /// for several slots at once).
    @ObservationIgnored public var driftDelay = Duration.milliseconds(800)
    /// Drifts already passed on, so each is notified once.
    @ObservationIgnored var driftNotified: Set<String> = []
    /// Called when a slot starts drifting, or drifts again with newer readings. The Mac app sends
    /// a notification when the panel isn't showing.
    @ObservationIgnored public var onDrift: ((DriftAlert) -> Void)?
    /// Drag the future's target and fixes, while one is set (docs/UI.md, 5.2).
    public internal(set) var goal: GoalState?
    @ObservationIgnored var goalSequence = 0
    /// The focused graph's range when a drag began, kept while dragging so the graph holds still.
    @ObservationIgnored var goalDomain: ClosedRange<Double>?
    /// How far the fixes' lines reach.
    @ObservationIgnored var goalThrough: Date?
    /// The import sheet over the Slot tab, while it's open (docs/UI.md, 5.10).
    public internal(set) var readingImport: ReadingImportState?
    /// The table the import sheet reads from.
    @ObservationIgnored var importTable: ImportTable?
    @ObservationIgnored var importTask: Task<Void, Never>?
    /// The scenario's folder, where large imports are saved in `readings/`. Nil without a document,
    /// as in tests: then imports go in scenario.md whatever their size.
    @ObservationIgnored public var scenarioFolder: URL?

    /// Formulas being edited and not yet applied, by slot id.
    /// How many formula editors show outside the side pane (FutureUI's `FormulaEditorPane`). While
    /// any do, or the side pane's Formula tab shows, the focused slot's formula is kept checked.
    @ObservationIgnored package var formulaEditorsShown = 0
    var showsFormula: Bool { sidePane == .formula || formulaEditorsShown > 0 }
    public internal(set) var formulaDrafts: [UUID: String] = [:]
    /// What's wrong with each slot's formula as it's being edited, worked out shortly after typing stops.
    public internal(set) var formulaChecks: [UUID: FormulaCheck] = [:]
    @ObservationIgnored var formulaCheckTask: Task<Void, Never>?
    /// Each slot's model descriptor from the last time slots were built (nil when its formula failed).
    @ObservationIgnored var descriptors: [ModelDescriptor?] = []

    /// The latest results from the engine. Everything on screen is drawn from these.
    var computed: ScenarioEngine.FetchResult?
    /// Outputs each slot's results should bring besides the one its graph draws, by slot id
    /// (docs/DESIGN.md, 4.9). Nothing asks for any yet; views that draw more than one value will.
    /// A removed slot's are kept, so undo brings them back with it.
    @ObservationIgnored private(set) var wantedOutputs: [UUID: Set<String>] = [:]
    /// Fields to work out at the cursor, by slot id (docs/DESIGN.md, 4.10). Kept for removed slots too.
    @ObservationIgnored private(set) var watchedFields: [UUID: Set<String>] = [:]
    /// The watched fields at the cursor, by slot id, then name. Only views that draw them read it.
    public private(set) var fieldsAtCursor: [UUID: [String: FieldSample]] = [:]
    /// Errors slots raised while computing, such as a script's, by slot.
    var slotFailures: [UUID: ScenarioEngine.SlotFailure] = [:]
    /// Which slot each of `computed`'s arrays belongs to, so results can follow slots that move.
    @ObservationIgnored private var computedSlots: [UUID] = []

    /// Called when the command bar asks for something only the app can do (copying).
    @ObservationIgnored public var onAppAction: ((CommandBarAction) -> Void)?

    /// Called whenever the scenario changes in a way its file records: slots, models, values,
    /// events. The scenario's document saves then (docs/DESIGN.md, 15).
    @ObservationIgnored public var onScenarioChange: (() -> Void)?
    /// Called when the person allows a held scenario's scripts and feeds (`allowHeldScenario`),
    /// for the app to start its feeds and remember the scenario.
    @ObservationIgnored public var onAllowHeld: (() -> Void)?
    /// Whether script slots wait, unbuilt, for the person to allow them: a scenario from someone
    /// else (docs/UI.md, 7).
    package internal(set) var holdsScripts: Bool
    /// What's waiting to be allowed, while the panel asks.
    public internal(set) var trustRequest: TrustRequest?

    /// Every slot with its model, values and events, in position order. `slots` is built from these.
    @ObservationIgnored package var configs: [SlotConfig]
    @ObservationIgnored private var undoStack: [Change] = []
    @ObservationIgnored private var redoStack: [Change] = []

    // The engine and its queue of work.
    @ObservationIgnored let engine: ScenarioEngine
    @ObservationIgnored private var engineQueue: [EngineOperation] = []
    @ObservationIgnored private var isDraining = false
    @ObservationIgnored private var idleWaiters: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private var fetchGeneration = 0
    @ObservationIgnored private var requested: (version: Int, from: Date, through: Date)?
    /// Which way the view last scrolled; fetches reach further that way.
    @ObservationIgnored private var scrollDirection = 1.0

    /// - Parameter savedResults: results saved earlier by slot name (docs/DESIGN.md, 15.5), already
    ///   checked against the slots' fingerprints. They're put back before anything is computed.
    /// - Parameter configuration: the modules, backdrops and models the scenario may use, and where feed
    ///   sign-ins are kept. The app's unless an app that embeds FutureKit gives its own.
    /// - Parameter holdsScripts: whether script slots wait for `allowHeldScenario()` before
    ///   they're built and run, as for a scenario from someone else.
    public init(definition: ScenarioDefinition, now: Date = Date(), savedResults: [String: SlotHistory] = [:],
                configuration: ScenarioConfiguration = .standard, holdsScripts: Bool = false) throws {
        self.configuration = configuration
        self.holdsScripts = holdsScripts
        self.credentials = configuration.credentials
        self.feedTransport = configuration.feedTransport
        let configs = Self.configs(from: definition)
        guard !configs.isEmpty else { throw EngineError.invalidSlotName("") }
        let money = ScenarioMoney(currency: definition.currency ?? .usd, numbers: definition.numbers,
                                  converts: definition.rates != ExchangeRateSource.none, rates: definition.exchangeRates)
        let assembly = Self.assemble(configs, money: money, modules: configuration.modules, holdsScripts: holdsScripts)

        self.engine = try ScenarioEngine(start: definition.start, seed: definition.seed ?? Scenario.defaultSeed,
                                         layout: assembly.layout, rates: definition.exchangeRates)
        self.configs = configs
        self.slots = assembly.slots
        self.linkCount = assembly.linkCount
        self.descriptors = assembly.descriptors
        self.computedSlots = assembly.slots.map(\.id)
        self.name = definition.name
        self.start = definition.start
        self.earliest = Self.earliest(start: definition.start, configs: configs)
        self.seed = definition.seed
        self.currencySetting = definition.currency
        self.rateSetting = definition.rates
        self.numberSetting = definition.numbers
        self.exchangeRates = definition.exchangeRates
        self.now = now
        self.cursor = max(now, definition.start)
        let year = 365.2425 * 86_400
        // Opens at the start at the earliest, as without readings before it: they're a scroll away.
        // Opening a little before the start showed only a sliver of it at the left edge.
        let frameStart = max(definition.start, now.addingTimeInterval(-5 * year))
        self.frame = TimeFrame(start: frameStart, end: frameStart.addingTimeInterval(19 * year))
        self.eventDraft = makeDraft(slotIndex: 0, date: cursor)
        let restore = Dictionary(uniqueKeysWithValues: configs.enumerated().compactMap { index, config in
            savedResults[config.name].map { (index, $0) }
        })
        if !restore.isEmpty { enqueue(.mutate(.restore(restore))) }
        updateRefittable()
        requestData()
        scheduleDriftCheck()
    }

    /// The slots a definition describes, in position order. A slot without a free position is left out.
    package nonisolated static func configs(from definition: ScenarioDefinition) -> [SlotConfig] {
        var configs: [SlotConfig] = []
        for spec in definition.slots {
            let taken = Set(configs.map(\.position))
            guard let position = spec.position.flatMap({ taken.contains($0) ? nil : $0 })
                    ?? (0..<Scenario.bankSize).first(where: { !taken.contains($0) }) else { break }
            var config = SlotConfig(position: position, name: spec.name, model: spec.model, kind: spec.kind,
                                    formula: spec.formula, variable: spec.variable, color: spec.color,
                                    format: spec.format, currency: spec.currency, values: spec.values,
                                    events: spec.events, rules: spec.rules)
            config.readings = spec.readings
            config.problem = spec.problem
            config.backdrop = spec.backdrop
            config.showsInFile = spec.showsInFile
            config.formatInFile = spec.formatInFile
            configs.append(config)
        }
        for event in definition.events {
            guard let index = configs.firstIndex(where: { $0.name == event.slot }) else { continue }
            configs[index].events.append(event.event)
        }
        return configs.sorted { $0.position < $1.position }
    }

    public var focused: SlotInfo { slots[focusedIndex] }

    // MARK: Building slots

    package struct Assembly {
        let slots: [SlotInfo]
        let layout: ScenarioEngine.Layout
        let linkCount: Int
        package let descriptors: [ModelDescriptor?]
        /// Money each slot reads from slots in other currencies.
        package let conversions: [[SlotConversion]]
    }

    /// Compiles each slot's model, checks how the slots read each other, and describes the result
    /// for the views and the engine. Slots that can't run are paused, not dropped. `money` gives
    /// the scenario's currency, for slots without one of their own, how numbers are written, and
    /// the rates: a slot that reads money in another currency waits until there are rates for it.
    package nonisolated static func assemble(_ configs: [SlotConfig], money: ScenarioMoney = .plain, modules: ModuleCatalog,
                                             holdsScripts: Bool = false) -> Assembly {
        var models: [(any AuthoredModel)?] = []
        var errors: [Int: String] = [:]
        for (index, config) in configs.enumerated() {
            // A held script isn't even loaded: loading a script runs its top level.
            if holdsScripts, case .script = config.kind {
                models.append(nil)
                errors[index] = TrustRequest.heldReason
                continue
            }
            if let problem = config.problem {
                models.append(nil)
                errors[index] = problem
                continue
            }
            do {
                models.append(try config.makeModel(modules: modules))
            } catch {
                models.append(nil)
                errors[index] = String(describing: error)
            }
        }
        let descriptors = models.map { $0?.descriptor }
        let currencies = configs.map { $0.currency ?? money.currency }
        let conversions = money.converts ? conversions(configs, descriptors: descriptors, currencies: currencies)
            : configs.map { _ in [] }
        // A slot waiting for rates can't run yet, and neither can the slots that read it.
        var checked = descriptors
        for index in configs.indices where errors[index] == nil {
            guard let reason = waitingReason(conversions[index], rates: money.rates) else { continue }
            errors[index] = reason
            checked[index] = nil
        }
        let report = Wiring.check(configs.indices.map { (configs[$0].name, checked[$0]) })
        let writings = writings(for: Set(currencies + [money.currency]), numbers: money.numbers)

        var slots: [SlotInfo] = []
        var setups: [ScenarioEngine.SlotSetup?] = []
        for (index, config) in configs.enumerated() {
            let model = models[index]
            let paused = errors[index] ?? report.problems[index]?.description
            setups.append(paused == nil ? model.map {
                ScenarioEngine.SlotSetup(name: config.name, variable: config.variable, model: $0, key: config.modelKey,
                                         currency: money.converts ? currencies[index] : nil)
            } : nil)
            slots.append(slotInfo(config, model: model, paused: paused, currency: currencies[index],
                                  writing: writings[currencies[index]]!, conversions: conversions[index]))
        }
        let layout = ScenarioEngine.Layout(slots: setups, events: configs.map(\.events), rules: configs.map(\.rules),
                                           readings: configs.map(\.readings.set))
        return Assembly(slots: slots, layout: layout, linkCount: report.linkCount, descriptors: descriptors,
                        conversions: conversions)
    }

    nonisolated private static func slotInfo(_ config: SlotConfig, model: (any AuthoredModel)?, paused: String?,
                                             currency: Currency, writing: MoneyWriting, conversions: [SlotConversion]) -> SlotInfo {
        let descriptor = model?.descriptor
        // A reading that's converted says so: "← IndexFund.value ($→£)".
        let reads = descriptor?.inputs.compactMap { input -> String? in
            guard let source = input.source else { return nil }
            guard let pair = conversions.first(where: { $0.slot == source.slot && $0.variable == source.variable })?.pair else {
                return source.text
            }
            return source.text + " (\(pair.from.symbol)→\(pair.to.symbol))"
        } ?? []
        let money = ValueStyle(.currency, currency: currency, writing: writing)
        func value(_ variable: Variable) -> SlotValue {
            SlotValue(name: variable.name, label: variable.label ?? variable.name, quantity: variable.quantity ?? .number,
                      money: money, minimum: variable.minimum, maximum: variable.maximum, increment: variable.increment,
                      value: model?.startingValues[variable.name], defaultValue: model?.declaredDefaults[variable.name],
                      isChanged: config.values[variable.name] != nil, about: variable.about)
        }
        let parameters = descriptor?.variables.filter { $0.causality == .parameter } ?? []
        let starting = (model?.startingValueNames ?? []).compactMap { descriptor?.variable(named: $0) }
        let outputs = descriptor?.variables.filter { $0.causality == .output }.map { SlotOutput(name: $0.name, label: $0.label ?? $0.name) } ?? []
        var summary = [config.model, config.kind.title]
        if let rate = descriptor?.stepRate { summary.append(rate.adverb) }
        if let emits = descriptor?.emits, !emits.isEmpty { summary.append("emits " + emits.joined(separator: ", ")) }
        return SlotInfo(id: config.id, key: config.position + 1, name: config.name, title: displayName(config.name),
                        model: config.model, kind: config.kind, variable: config.variable,
                        colorHex: config.color ?? SlotPalette.color(forSlotAt: config.position), hasOwnColor: config.color != nil,
                        format: config.format, currency: currency, ownCurrency: config.currency, writing: writing,
                        conversions: conversions,
                        summary: summary.joined(separator: " · "),
                        reads: reads.isEmpty ? nil : "← " + reads.joined(separator: ", "),
                        eventKinds: model?.handledEventKinds ?? [], parameters: model?.parameterNames ?? [],
                        parameterValues: SlotValue.markingPlaces(parameters.map(value)),
                        startingValues: SlotValue.markingPlaces(starting.map(value)),
                        outputs: outputs, emits: descriptor?.emits ?? [], pausedReason: paused, backdrop: config.backdrop)
    }

    /// Replaces the slots, remembering the old ones for undo.
    func applySlotChange(_ newConfigs: [SlotConfig], focus: UUID?) {
        let sorted = newConfigs.sorted { $0.position < $1.position }
        guard sorted != configs else { return }
        undoStack.append(.slots(before: configs, after: sorted, focusBefore: slots.indices.contains(focusedIndex) ? focused.id : nil,
                                focusAfter: focus))
        redoStack.removeAll()
        configs = sorted
        refreshSlots(focus: focus)
    }

    /// Rebuilds `slots` from `configs` and sends the new layout to the engine. The latest results
    /// follow their slots, so lines stay on screen until the engine has the new ones.
    /// Builds the slots again as they are, as when held scripts are allowed.
    func rebuildSlots() { refreshSlots(focus: nil) }

    private func refreshSlots(focus: UUID?) {
        let wanted = focus ?? (slots.indices.contains(focusedIndex) ? focused.id : nil)
        let assembly = Self.assemble(configs, money: money, modules: configuration.modules, holdsScripts: holdsScripts)
        let order = assembly.slots.map(\.id)
        if let computed {
            let old = Dictionary(uniqueKeysWithValues: computedSlots.enumerated().map { ($0.element, $0.offset) })
            func pick<T>(_ list: [T], empty: T) -> [T] {
                order.map { id in old[id].flatMap { list.indices.contains($0) ? list[$0] : nil } ?? empty }
            }
            self.computed = ScenarioEngine.FetchResult(
                version: computed.version, generation: computed.generation, from: computed.from, through: computed.through,
                series: pick(computed.series, empty: []), outputs: pick(computed.outputs, empty: [:]),
                generated: pick(computed.generated, empty: []),
                computedThrough: computed.computedThrough, parameters: pick(computed.parameters, empty: [:]),
                parameterDate: computed.parameterDate, failures: pick(computed.failures, empty: nil))
        }
        computedSlots = order
        descriptors = assembly.descriptors
        slots = assembly.slots
        let ids = Set(order)
        if formulaDrafts.keys.contains(where: { !ids.contains($0) }) { formulaDrafts = formulaDrafts.filter { ids.contains($0.key) } }
        if formulaChecks.keys.contains(where: { !ids.contains($0) }) { formulaChecks = formulaChecks.filter { ids.contains($0.key) } }
        if linkCount != assembly.linkCount { linkCount = assembly.linkCount }
        let index = slots.firstIndex { $0.id == wanted } ?? min(focusedIndex, slots.count - 1)
        if focusedIndex != index { focusedIndex = index }
        pruneOverlays()
        if let pendingRemoval, !slots.contains(where: { $0.id == pendingRemoval }) { self.pendingRemoval = nil }
        if case .change(let id) = picker, !slots.contains(where: { $0.id == id }) { picker = nil }
        retargetDraft(force: true)
        revision += 1
        enqueue(.mutate(.layout(assembly.layout)))
        updateEarliest()
        requestData()
        updateDraftPreview()
        updateRefittable()
        refitSlotsChanged()
        predictSlotsChanged()
        goalSlotsChanged()
        scheduleDriftCheck()
        onScenarioChange?()
    }

    /// Loads every script again with the current files in the Libraries folder.
    public func reloadScripts() {
        ScriptPrograms.reloadLibraries()
        refreshSlots(focus: nil)
        if slots.indices.contains(focusedIndex), showsFormula { updateFormulaCheck(forSlotAt: focusedIndex) }
        say("Reloaded the script libraries")
    }

    // MARK: Navigation

    /// Focuses a slot. The add-event pane follows the focused slot.
    public func focus(index: Int) {
        guard slots.indices.contains(index) else { return }
        if let refit, refit.slot != slots[index].id { closeRefit() }
        if let predict, predict.slot != slots[index].id { closePredict() }
        if let readingImport, readingImport.slot != slots[index].id { cancelReadingImport() }
        if let goal, goal.slot != slots[index].id { cancelGoal() }
        // Focusing a slot that's drawn over the graph swaps it with the focused one, so the set of
        // lines stays the same and only the axis changes.
        if let at = overlaidIDs.firstIndex(of: slots[index].id) {
            var list = overlaidIDs
            if slots.indices.contains(focusedIndex) { list[at] = focused.id } else { list.remove(at: at) }
            setOverlays(list)
        }
        focusedIndex = index
        retargetDraft()
    }

    /// Focuses by number ("3") or name ("savings", "Index fund").
    @discardableResult
    public func focus(named text: String) -> Bool {
        guard let index = slotIndex(named: text) else { return false }
        focus(index: index)
        return true
    }

    /// Focuses the slot at a 1-based position (the number keys and hardware buttons). An empty
    /// position says how to fill it.
    public func focus(key: Int) {
        guard let index = slots.firstIndex(where: { $0.key == key }) else {
            if (1...Self.bankSize).contains(key) { say("Slot \(key) is empty. Click its chip to add a model.") }
            return
        }
        focus(index: index)
    }

    /// A slot by number ("3") or name ("savings", "Index fund", "indexfund").
    func slotIndex(named text: String) -> Int? {
        if let number = Int(text) { return slots.firstIndex { $0.key == number } }
        let wanted = text.lowercased().replacingOccurrences(of: " ", with: "")
        return slots.firstIndex(where: { $0.name.lowercased() == wanted })
    }

    public func setCursor(_ date: Date) {
        cursor = max(earliest, date)
    }

    /// Moves the cursor to a fraction (0...1) of the visible width.
    public func setCursor(fraction: Double) {
        setCursor(frame.date(atFraction: min(max(fraction, 0), 1)))
    }

    /// The pointer is over the timeline at `pointer` on screen, `fraction` of the way across the
    /// plot (outside 0...1 over the labels). The cursor follows it, except after a command placed
    /// the cursor: SwiftUI reports hover under a pointer that hasn't moved (when a link shows the
    /// panel under it, for one), so the cursor waits until the pointer itself moves (docs/UI.md, 5.1).
    package func pointerHovered(at pointer: CGPoint, fraction: Double) {
        switch pointerHold {
        case .following:
            break
        case .waiting:
            pointerHold = .resting(pointer)
            return
        case .resting(let rest):
            guard hypot(pointer.x - rest.x, pointer.y - rest.y) > Self.pointerSlop else { return }
            pointerHold = .following
        }
        guard (0...1).contains(fraction) else { return }
        setCursor(fraction: fraction)
    }

    /// How far the pointer moves, in points, before the cursor follows it again after a command.
    static let pointerSlop: CGFloat = 1

    /// After a command places the cursor, the pointer waits to move before the cursor follows it.
    enum PointerHold: Equatable {
        /// The cursor follows the pointer.
        case following
        /// A command placed the cursor. The next hover report says where the pointer rests.
        case waiting
        /// A command placed the cursor while the pointer rested here, on screen.
        case resting(CGPoint)
    }

    /// Moves the cursor by steps of the focused slot's rate, or by years.
    public func moveCursor(by steps: Int, years: Bool = false) {
        let component: Calendar.Component = years ? .year : .month
        let next = DateText.calendar.date(byAdding: component, value: steps, to: cursor) ?? cursor
        pointerHold = .waiting
        setCursor(next)
        reveal(cursor)
    }

    public func jumpToNow() {
        pointerHold = .waiting
        cursor = now
        reveal(now)
    }

    /// Moves the cursor to `date`, scrolling it into view if needed. Links, `goto` and finding a
    /// value come here.
    public func show(_ date: Date) {
        pointerHold = .waiting
        setCursor(date)
        reveal(cursor)
    }

    /// Scrolls by a fraction of the visible span (positive = later).
    public func pan(by fraction: Double) {
        stopGlide()
        let shift = frame.span * fraction
        let newStart = max(earliest, frame.start.addingTimeInterval(shift))
        let newFrame = TimeFrame(start: newStart, end: newStart.addingTimeInterval(frame.span))
        guard newFrame != frame else { return }  // as far back as it goes already: don't redraw for nothing
        if fraction != 0 { scrollDirection = fraction > 0 ? 1 : -1 }
        // The cursor moves with the view so it stays under the pointer (which doesn't move while
        // the wheel scrolls), and the readout shows the date being pointed at.
        if frame.contains(cursor) { cursor = max(earliest, cursor.addingTimeInterval(newStart.timeIntervalSince(frame.start))) }
        frame = newFrame
        frameChanged()
    }

    /// Zooms around `anchor` (the cursor by default). Factor < 1 zooms in.
    public func zoom(by factor: Double, around anchor: Date? = nil) {
        stopGlide()
        let span = min(max(frame.span * factor, Self.minimumSpan), Self.maximumSpan)
        let anchor = anchor ?? (frame.contains(cursor) ? cursor : frame.date(atFraction: 0.5))
        let proportion = anchor.timeIntervalSince(frame.start) / frame.span
        let newStart = max(earliest, anchor.addingTimeInterval(-proportion * span))
        frame = TimeFrame(start: newStart, end: newStart.addingTimeInterval(span))
        frameChanged()
    }

    private func reveal(_ date: Date) {
        stopGlide()
        guard !frame.contains(date) else { return }
        let newStart = max(earliest, date.addingTimeInterval(-frame.span / 2))
        frame = TimeFrame(start: newStart, end: newStart.addingTimeInterval(frame.span))
        frameChanged()
    }

    // MARK: Showing a new slot's curve (docs/UI.md, 5.7)

    /// After a slot gets a model that begins at an event: asks the engine where its line does its
    /// changing, then eases the view there. Moving the view before the answer comes keeps it where
    /// it was put.
    func showCurve(ofSlot id: UUID, from date: Date) {
        guard let index = slotIndex(id: id) else { return }
        curveWait = CurveWait(slot: id, frame: frame)
        enqueue(.curve(ScenarioEngine.CurveRequest(slot: index, from: date)))
    }

    private func receive(_ result: ScenarioEngine.CurveResult) {
        guard let wait = curveWait, frame == wait.frame, slots.indices.contains(result.request.slot),
              slots[result.request.slot].id == wait.slot else { return }
        curveWait = nil
        let from = result.request.from
        // The trigger near the left, and the line's changes filling most of the width.
        let length = max(0, result.end?.timeIntervalSince(from) ?? 0)
        let span = result.end == nil ? frame.span : min(max(length * 1.25, Self.minimumSpan), Self.maximumSpan)
        let start = max(earliest, from.addingTimeInterval(-0.1 * span))
        pointerHold = .waiting
        setCursor(from)
        glide(to: TimeFrame(start: start, end: start.addingTimeInterval(span)))
    }

    /// The slot and view a curve search was asked for from.
    struct CurveWait: Equatable {
        let slot: UUID
        let frame: TimeFrame
    }

    /// Eases the view to `target` over `glideDuration`, zooming around the moment that's in the same
    /// place in both, as a pinch does. Scrolling or zooming stops it where it is.
    func glide(to target: TimeFrame) {
        stopGlide()
        guard target != frame else { return }
        guard glideDuration > 0 else {
            frame = target
            frameChanged()
            return
        }
        let origin = frame, began = Date(), duration = glideDuration
        glideTask = Task { [weak self] in
            while !Task.isCancelled, let self {
                let t = min(1, Date().timeIntervalSince(began) / duration)
                // Fast at first, then slowing down (docs/UI.md, 2.4).
                let eased = 1 - (1 - t) * (1 - t) * (1 - t)
                let next = t >= 1 ? target : ScenarioStore.frame(between: origin, and: target, at: eased, earliest: self.earliest)
                if next != self.frame {
                    self.frame = next
                    self.frameChanged()
                }
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func stopGlide() {
        guard let glideTask else { return }
        glideTask.cancel()
        self.glideTask = nil
    }

    /// Waits for the view to finish easing. For tests.
    func waitForGlide() async {
        await glideTask?.value
    }

    /// A view `t` (0...1) of the way from `a` to `b`. The span changes by the same factor at every
    /// moment, around the moment that's the same share of the way across both; when the spans are
    /// the same, it slides.
    nonisolated static func frame(between a: TimeFrame, and b: TimeFrame, at t: Double, earliest: Date) -> TimeFrame {
        let t = min(max(t, 0), 1)
        let spanA = a.span, spanB = b.span
        guard spanA > 0, spanB > 0 else { return t < 1 ? a : b }
        let shift = b.start.timeIntervalSince(a.start)
        let span = spanA * pow(spanB / spanA, t)
        let offset: TimeInterval
        if abs(spanB - spanA) <= 1e-9 * spanA {
            offset = shift * t
        } else {
            // The fixed moment is this share of the way across both: start = a + share × (spanA − span).
            let share = -shift / (spanB - spanA)
            offset = share * (spanA - span)
        }
        let start = max(earliest, a.start.addingTimeInterval(offset))
        return TimeFrame(start: start, end: start.addingTimeInterval(span))
    }

    /// The scenario's start, or the first reading of the value a slot's graph shows when that's earlier.
    nonisolated static func earliest(start: Date, configs: [SlotConfig]) -> Date {
        var earliest = start
        for config in configs {
            // Readings are in time order, so the first one of the value is the earliest.
            if let first = config.readings.set.readings.first(where: { $0.variable == config.variable }), first.time < earliest {
                earliest = first.time
            }
        }
        return earliest
    }

    /// Works out `earliest` again after the slots, their readings or the start change, and keeps the
    /// view and the cursor within it.
    private func updateEarliest() {
        earliest = Self.earliest(start: start, configs: configs)
        if frame.start < earliest { frame = TimeFrame(start: earliest, end: earliest.addingTimeInterval(frame.span)) }
        if cursor < earliest { cursor = earliest }
    }

    /// After the view moves: fetch whatever isn't computed yet and extend the preview.
    private func frameChanged() {
        requestData()
        extendPreviewIfNeeded()
        extendRefitPreviewIfNeeded()
        extendPredictPreviewIfNeeded()
        extendGoalIfNeeded()
    }

    // MARK: Editing

    public func add(_ event: Event, toSlotAt index: Int) {
        guard configs.indices.contains(index) else { return }
        // The id reading the scenario's file would give it, so saved results still match (DESIGN.md, 15.2).
        var event = event
        event.id = EventIdentity.newID(slot: configs[index].name, key: EventIdentity.key(event),
                                       taken: Set(configs[index].events.map(\.id)))
        configs[index].events.append(event)
        undoStack.append(.addedEvent(slot: configs[index].id, event))
        redoStack.removeAll()
        send(.addEvent(slot: index, event))
    }

    public func add(_ rule: RecurringEvent, toSlotAt index: Int) {
        guard configs.indices.contains(index) else { return }
        var rule = rule
        rule.id = EventIdentity.newID(slot: configs[index].name, key: EventIdentity.key(rule),
                                      taken: Set(configs[index].rules.map(\.id)))
        configs[index].rules.append(rule)
        undoStack.append(.addedRule(slot: configs[index].id, rule))
        redoStack.removeAll()
        send(.addRule(slot: index, rule))
    }

    /// Replaces an authored event with `new` (an event or a rule), or deletes it when `new` is nil,
    /// as one change that undo takes back. Returns false when the event isn't there.
    @discardableResult
    func changeEvent(id: UUID, inSlotAt index: Int, to new: EventDraft.Built?) -> Bool {
        guard configs.indices.contains(index), let (old, position) = takeAuthored(id: id, inSlotAt: index) else { return false }
        var change: EventDraft.Built?
        var mutations: [ScenarioEngine.Mutation] = [removal(of: old, inSlotAt: index)]
        if var new {
            // The id reading the scenario's file would give it, as for a new event (DESIGN.md, 15.2).
            switch new {
            case .event(var event):
                event.id = EventIdentity.newID(slot: configs[index].name, key: EventIdentity.key(event),
                                               taken: Set(configs[index].events.map(\.id)))
                new = .event(event)
            case .rule(var rule):
                rule.id = EventIdentity.newID(slot: configs[index].name, key: EventIdentity.key(rule),
                                              taken: Set(configs[index].rules.map(\.id)))
                new = .rule(rule)
            }
            mutations.append(putAuthored(new, inSlotAt: index, replacing: old, at: position))
            change = new
        }
        undoStack.append(.changedEvent(slot: configs[index].id, old: old, at: position, new: change))
        redoStack.removeAll()
        send(mutations)
        return true
    }

    /// Takes the authored event or repeating event out of the slot's lists, with where it was.
    private func takeAuthored(id: UUID, inSlotAt index: Int) -> (EventDraft.Built, Int)? {
        if let position = configs[index].events.firstIndex(where: { $0.id == id }) {
            return (.event(configs[index].events.remove(at: position)), position)
        }
        if let position = configs[index].rules.firstIndex(where: { $0.id == id }) {
            return (.rule(configs[index].rules.remove(at: position)), position)
        }
        return nil
    }

    /// Puts an authored event or repeating event into the slot's lists: where `old` was when it's the
    /// same kind of thing, at the end otherwise.
    private func putAuthored(_ item: EventDraft.Built, inSlotAt index: Int, replacing old: EventDraft.Built? = nil,
                             at position: Int) -> ScenarioEngine.Mutation {
        let keepsPlace = old.map { $0.isRule == item.isRule } ?? true
        switch item {
        case .event(let event):
            configs[index].events.insert(event, at: keepsPlace ? min(position, configs[index].events.count) : configs[index].events.count)
            return .addEvent(slot: index, event)
        case .rule(let rule):
            configs[index].rules.insert(rule, at: keepsPlace ? min(position, configs[index].rules.count) : configs[index].rules.count)
            return .addRule(slot: index, rule)
        }
    }

    private func removal(of item: EventDraft.Built, inSlotAt index: Int) -> ScenarioEngine.Mutation {
        switch item {
        case .event(let event): return .removeEvent(slot: index, id: event.id)
        case .rule(let rule): return .removeRule(slot: index, id: rule.id)
        }
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func undo() {
        guard let change = undoStack.popLast() else { return }
        switch change {
        case .addedEvent(let slot, let event):
            if let index = configs.firstIndex(where: { $0.id == slot }) {
                configs[index].events.removeAll { $0.id == event.id }
                send(.removeEvent(slot: index, id: event.id))
            }
        case .addedRule(let slot, let rule):
            if let index = configs.firstIndex(where: { $0.id == slot }) {
                configs[index].rules.removeAll { $0.id == rule.id }
                send(.removeRule(slot: index, id: rule.id))
            }
        case .changedEvent(let slot, let old, let position, let new):
            if let index = configs.firstIndex(where: { $0.id == slot }) {
                var mutations: [ScenarioEngine.Mutation] = []
                if let new, takeAuthored(id: new.id, inSlotAt: index) != nil {
                    mutations.append(removal(of: new, inSlotAt: index))
                }
                mutations.append(putAuthored(old, inSlotAt: index, at: position))
                send(mutations)
            }
        case .slots(let before, _, let focusBefore, _):
            configs = keepingReadings(before)
            refreshSlots(focus: focusBefore)
        case .settings(let before, _):
            apply(before)
        }
        redoStack.append(change)
        followEditedEvent()
        say("Undone")
    }

    public func redo() {
        guard let change = redoStack.popLast() else { return }
        switch change {
        case .addedEvent(let slot, let event):
            if let index = configs.firstIndex(where: { $0.id == slot }) {
                configs[index].events.append(event)
                send(.addEvent(slot: index, event))
            }
        case .addedRule(let slot, let rule):
            if let index = configs.firstIndex(where: { $0.id == slot }) {
                configs[index].rules.append(rule)
                send(.addRule(slot: index, rule))
            }
        case .changedEvent(let slot, let old, let position, let new):
            if let index = configs.firstIndex(where: { $0.id == slot }) {
                var mutations: [ScenarioEngine.Mutation] = []
                if takeAuthored(id: old.id, inSlotAt: index) != nil { mutations.append(removal(of: old, inSlotAt: index)) }
                if let new { mutations.append(putAuthored(new, inSlotAt: index, replacing: old, at: position)) }
                send(mutations)
            }
        case .slots(_, let after, _, let focusAfter):
            configs = keepingReadings(after)
            refreshSlots(focus: focusAfter)
        case .settings(_, let after):
            apply(after)
        }
        undoStack.append(change)
        followEditedEvent()
        say("Redone")
    }

    /// Sends an edit to the engine, then refetches and re-previews. The queue keeps them in order.
    private func send(_ mutations: ScenarioEngine.Mutation...) {
        send(mutations)
    }

    /// Sends edits that belong together, with one refetch after them.
    private func send(_ mutations: [ScenarioEngine.Mutation]) {
        revision += 1
        for mutation in mutations { enqueue(.mutate(mutation)) }
        requestData()
        updateDraftPreview()
        if goal != nil { requestGoalSolve() }
        onScenarioChange?()
    }

    /// Gives a slot new readings without making it an edit: undo leaves them (docs/DESIGN.md, 15.8).
    func setReadings(_ readings: SlotReadings, forSlotAt index: Int) {
        guard isSlot(index), readings != configs[index].readings else { return }
        configs[index].readings = readings
        revision += 1
        enqueue(.mutate(.readings(slot: index, readings.set)))
        updateEarliest()
        requestData()
        updateDraftPreview()
        updateRefittable()
        scheduleDriftCheck()
    }

    /// Forgets undo and redo, when the scenario is replaced from its file with a new start or seed.
    func clearUndo() {
        undoStack.removeAll()
        redoStack.removeAll()
    }

    /// Replaces the scenario's settings and its slots, building the engine's scenario again. Undo
    /// starts afresh.
    func replaceScenario(_ settings: ScenarioSettings, configs newConfigs: [SlotConfig], focus: UUID?) {
        configs = newConfigs.sorted { $0.position < $1.position }
        clearUndo()
        rebuild(settings, focus: focus)
    }

    /// The scenario's name, start, seed and currency, as the heading of its file says them.
    public var settings: ScenarioSettings {
        ScenarioSettings(name: name, start: start, seed: seed, currency: currencySetting, rates: rateSetting, numbers: numberSetting)
    }

    /// Changes the scenario's settings as one change, which undo takes back. A new start or seed
    /// builds the engine's scenario again (docs/UI.md, 3).
    func applySettingsChange(_ new: ScenarioSettings) {
        guard new != settings else { return }
        undoStack.append(.settings(before: settings, after: new))
        redoStack.removeAll()
        apply(new)
    }

    /// Sets the settings. Only a new start or seed needs the scenario built again; a new currency,
    /// source of rates or way of writing numbers builds only the slots' descriptions again, and
    /// computes again only what's converted differently.
    private func apply(_ new: ScenarioSettings) {
        guard new.start != start || new.seed != seed else {
            if name != new.name { name = new.name }
            if !setMoneySettings(currency: new.currency, rates: new.rates, numbers: new.numbers) { onScenarioChange?() }
            return
        }
        rebuild(new, focus: nil)
    }

    /// The scenario's currency, source of rates and way of writing numbers, with the slots built
    /// again for them. Not an edit of its own: settings changes and reloads record it. Returns
    /// whether anything changed.
    @discardableResult
    func setMoneySettings(currency: Currency?, rates: ExchangeRateSource?, numbers: NumberStyle?) -> Bool {
        guard currencySetting != currency || rateSetting != rates || numberSetting != numbers else { return false }
        if currencySetting != currency { currencySetting = currency }
        if rateSetting != rates { rateSetting = rates }
        if numberSetting != numbers { numberSetting = numbers }
        refreshSlots(focus: nil)
        return true
    }

    /// Gives the engine new exchange rates. When slots start or stop waiting for rates, they're
    /// built again; otherwise only what converts differently is computed again.
    func sendExchangeRates(_ rates: ExchangeRates, rebuildingSlots: Bool) {
        enqueue(.mutate(.rates(rates)))
        if rebuildingSlots {
            refreshSlots(focus: nil)
        } else {
            revision += 1
            requestData()
            updateDraftPreview()
        }
    }

    /// Sets the settings, and builds the engine's scenario again with the slots as they are.
    private func rebuild(_ new: ScenarioSettings, focus: UUID?) {
        if name != new.name { name = new.name }
        if start != new.start { start = new.start }
        if seed != new.seed { seed = new.seed }
        if currencySetting != new.currency { currencySetting = new.currency }
        if rateSetting != new.rates { rateSetting = new.rates }
        if numberSetting != new.numbers { numberSetting = new.numbers }
        let assembly = Self.assemble(configs, money: money, modules: configuration.modules, holdsScripts: holdsScripts)
        enqueue(.mutate(.rebuild(start: start, seed: seed ?? Scenario.defaultSeed, layout: assembly.layout)))
        refreshSlots(focus: focus)  // which keeps the view and cursor within the new start's reach
    }

    /// A copy of a slot for Refit, made after everything already queued (docs/DESIGN.md, 8.4).
    func copyForFitting(slotAt index: Int) async -> ScenarioEngine.FittingCopy {
        await withCheckedContinuation { reply in
            enqueue(.copyForFitting(slot: index, reply: reply))
        }
    }

    /// Reads a slot's values for the command line or Shortcuts, after everything already queued.
    func read(_ request: ScenarioEngine.ReadRequest) async -> ScenarioEngine.ReadResult {
        await withCheckedContinuation { reply in
            enqueue(.read(request, reply: reply))
        }
    }

    /// Results worth saving (docs/DESIGN.md, 15.5), by slot index in `configs` as it is now. The
    /// engine answers after everything already queued.
    package func resultsToSave(minimumSeconds: Double) async -> [Int: SlotHistory] {
        await withCheckedContinuation { reply in
            enqueue(.export(minimumSeconds: minimumSeconds, reply: reply))
        }
    }

    // MARK: Engine queue

    private enum EngineOperation {
        case mutate(ScenarioEngine.Mutation)
        case fetch(ScenarioEngine.FetchRequest)
        case preview(ScenarioEngine.PreviewRequest)
        case find(ScenarioEngine.FindRequest)
        case curve(ScenarioEngine.CurveRequest)
        case export(minimumSeconds: Double, reply: CheckedContinuation<[Int: SlotHistory], Never>)
        case copyForFitting(slot: Int, reply: CheckedContinuation<ScenarioEngine.FittingCopy, Never>)
        case read(ScenarioEngine.ReadRequest, reply: CheckedContinuation<ScenarioEngine.ReadResult, Never>)
        case goal(ScenarioEngine.GoalRequest)
        case fields(ScenarioEngine.FieldRequest)

        var isFetch: Bool { if case .fetch = self { return true } else { return false } }
        var isFields: Bool { if case .fields = self { return true } else { return false } }
        var isGoal: Bool { if case .goal = self { return true } else { return false } }
        var isCurve: Bool { if case .curve = self { return true } else { return false } }
        /// Draft-event previews and slider previews replace only their own kind.
        var previewOfModel: Bool? {
            guard case .preview(let request) = self else { return nil }
            if case .model = request.change { return true }
            return false
        }
    }

    /// Whether the engine has no work queued or running.
    public var isEngineIdle: Bool { !isDraining && engineQueue.isEmpty }

    /// Waits until the engine has finished everything queued, and its results are on screen.
    public func waitUntilIdle() async {
        while !isEngineIdle {
            await withCheckedContinuation { idleWaiters.append($0) }
        }
    }

    /// Queues work for the engine. A new fetch or preview replaces one still waiting (only the
    /// newest matters); edits are never dropped or reordered.
    private func enqueue(_ operation: EngineOperation) {
        switch operation {
        case .fetch: engineQueue.removeAll(where: \.isFetch)
        case .preview: engineQueue.removeAll { $0.previewOfModel == operation.previewOfModel }
        case .goal: engineQueue.removeAll(where: \.isGoal)
        case .curve: engineQueue.removeAll(where: \.isCurve)
        case .fields: engineQueue.removeAll(where: \.isFields)
        case .mutate, .find, .export, .copyForFitting, .read: break
        }
        engineQueue.append(operation)
        guard !isDraining else { return }
        isDraining = true
        Task { await drainEngineQueue() }
    }

    private func drainEngineQueue() async {
        while !engineQueue.isEmpty {
            switch engineQueue.removeFirst() {
            case .mutate(let mutation): await engine.apply(mutation)
            case .fetch(let request): receive(await engine.fetch(request))
            case .preview(let request):
                let result = await engine.preview(request)
                if case .model = request.change { receiveParameterPreview(result) } else { receive(result) }
            case .find(let request): receive(await engine.find(request))
            case .curve(let request): receive(await engine.curve(request))
            case .export(let minimum, let reply): reply.resume(returning: await engine.resultsToSave(minimumSeconds: minimum))
            case .copyForFitting(let slot, let reply): reply.resume(returning: await engine.copyForFitting(slot: slot))
            case .read(let request, let reply): reply.resume(returning: await engine.read(request))
            case .goal(let request): receiveGoal(await engine.solveGoal(request))
            case .fields(let request): receive(await engine.fields(request))
            }
        }
        isDraining = false
        let waiters = idleWaiters
        idleWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    /// Asks the engine for the visible range plus some to spare, reaching further in the direction
    /// of scrolling. Does nothing when the latest results (or a request on its way) already cover the view.
    func requestData(force: Bool = false) {
        let span = frame.span
        let neededFrom = max(start, frame.start.addingTimeInterval(-span * 0.1))
        let neededThrough = frame.end.addingTimeInterval(span * 0.1)
        if !force {
            if let computed, computed.version == revision, computed.from <= neededFrom, computed.through >= neededThrough { return }
            if let requested, requested.version == revision, requested.from <= neededFrom, requested.through >= neededThrough { return }
        }
        let behind = scrollDirection < 0 ? 1.5 : 0.5
        let ahead = scrollDirection < 0 ? 0.5 : 1.5
        let from = max(start, frame.start.addingTimeInterval(-span * behind))
        let through = frame.end.addingTimeInterval(span * ahead)
        fetchGeneration += 1
        engine.latestGeneration.advance(to: fetchGeneration)
        requested = (revision, from, through)
        enqueue(.fetch(ScenarioEngine.FetchRequest(version: revision, generation: fetchGeneration, from: from,
                                                   through: through, parameterDate: eventDraft.date,
                                                   outputs: slots.map { outputsWanted(for: $0).sorted() })))
    }

    // MARK: Outputs (docs/DESIGN.md, 4.9)

    /// Asks for these outputs of a slot with every fetch from now on, besides the one its graph
    /// draws: both foxes and rabbits, say, or the infectious, recovered and vaccinated. Replaces
    /// what was asked for before; an empty set asks for none. Names the model hasn't got are ignored.
    public func want(outputs names: Set<String>, ofSlot id: UUID) {
        let old = wantedOutputs[id] ?? []
        guard names != old else { return }
        wantedOutputs[id] = names.isEmpty ? nil : names
        // Fetch again at once only for outputs the results don't have yet.
        if !names.isSubset(of: old) { requestData(force: true) }
    }

    /// The outputs a slot's results bring besides the drawn one: those asked for, and the latitude and
    /// longitude of a backdrop that draws its position.
    private func outputsWanted(for slot: SlotInfo) -> Set<String> {
        var names = wantedOutputs[slot.id] ?? []
        if let backdrop = slot.backdrop, let latitude = backdrop.latitude, let longitude = backdrop.longitude {
            names.insert(latitude)
            names.insert(longitude)
        }
        return names
    }

    /// A slot's output over the range the latest results cover: the one its graph draws, or one asked
    /// for with `want(outputs:ofSlot:)`. Nil until results bring it, or when the model hasn't got it.
    public func outputSeries(_ name: String, ofSlotAt index: Int) -> [Sample]? {
        guard slots.indices.contains(index), let computed else { return nil }
        if name == slots[index].variable { return computed.series.indices.contains(index) ? computed.series[index] : nil }
        return computed.outputs.indices.contains(index) ? computed.outputs[index][name] : nil
    }

    /// A slot's output at a date, from the latest results: its last point at or before it.
    public func outputValue(_ name: String, ofSlotAt index: Int, at date: Date) -> Double? {
        outputSeries(name, ofSlotAt: index).flatMap { Self.held($0, at: date) }
    }

    // MARK: Fields (docs/DESIGN.md, 4.10)

    /// Works out these fields of a slot at the cursor from now on, again whenever the cursor moves
    /// or results change: each country's share infected, say. Replaces what was watched before; an
    /// empty set watches none. Names the model hasn't got are ignored.
    public func watch(fields names: Set<String>, ofSlot id: UUID) {
        guard names != watchedFields[id] ?? [] else { return }
        watchedFields[id] = names.isEmpty ? nil : names
        requestFields()
    }

    /// A watched field of a slot at the cursor, once the engine has worked it out: its values and
    /// the point they're from, the slot's last at or before the cursor.
    public func field(_ name: String, ofSlotAt index: Int) -> FieldSample? {
        guard slots.indices.contains(index) else { return nil }
        return fieldsAtCursor[slots[index].id]?[name]
    }

    /// The fields to work out at the cursor for a slot: those watched, and the field its backdrop
    /// draws when it's the focused slot.
    private func fieldsWanted(forSlotAt index: Int) -> Set<String> {
        guard slots.indices.contains(index) else { return [] }
        let slot = slots[index]
        var names = watchedFields[slot.id] ?? []
        if index == focusedIndex, let backdrop = slot.backdrop, descriptors.indices.contains(index),
           let field = backdrop.field(in: descriptors[index], catalog: configuration.backdrops) {
            names.insert(field.name)
        }
        return names
    }

    /// Asks the engine for the watched fields at the cursor. A request still waiting is replaced.
    func requestFields() {
        var wanted: [Int: [String]] = [:]
        for (index, slot) in slots.enumerated() where !slot.isPaused {
            let names = fieldsWanted(forSlotAt: index)
            if !names.isEmpty { wanted[index] = names.sorted() }
        }
        guard !wanted.isEmpty else {
            if !fieldsAtCursor.isEmpty { fieldsAtCursor = [:] }
            return
        }
        enqueue(.fields(ScenarioEngine.FieldRequest(version: revision, at: cursor, wanted: wanted)))
    }

    private func receive(_ result: ScenarioEngine.FieldResult) {
        // An edit or a newer cursor came after this was asked for.
        guard result.version == revision, result.at == cursor else { return }
        var fields: [UUID: [String: FieldSample]] = [:]
        for (index, named) in result.fields where slots.indices.contains(index) {
            // Only what's still wanted.
            let wanted = fieldsWanted(forSlotAt: index)
            let kept = named.filter { wanted.contains($0.key) }
            if !kept.isEmpty { fields[slots[index].id] = kept }
        }
        if fields != fieldsAtCursor { fieldsAtCursor = fields }
    }

    private func receive(_ result: ScenarioEngine.FetchResult) {
        guard result.version == revision else { return }  // an edit came after this was asked for
        if let computed, computed.version == revision, computed.generation > result.generation { return }
        computed = result
        noteFailures(result.failures)
        requestData()  // the view may have moved on, or this fetch was cut short
        // Results changed, perhaps after an edit, so the fields at the cursor may have too.
        if !watchedFields.isEmpty || slots.indices.contains(focusedIndex) && focused.backdrop != nil { requestFields() }
    }

    /// Keeps the errors slots raised while computing, and says so when one first appears.
    private func noteFailures(_ list: [ScenarioEngine.SlotFailure?]) {
        var failures: [UUID: ScenarioEngine.SlotFailure] = [:]
        for (index, failure) in list.enumerated() where computedSlots.indices.contains(index) {
            if let failure { failures[computedSlots[index]] = failure }
        }
        guard failures != slotFailures else { return }
        let new = failures.filter { slotFailures[$0.key] != $0.value }
        slotFailures = failures
        for (id, failure) in new {
            guard let index = slotIndex(id: id) else { continue }
            say("\(slots[index].title) stopped after \(DateText.monthYear(failure.date)): \(failure.text)", isError: true)
        }
        if slots.indices.contains(focusedIndex), showsFormula { updateFormulaCheck(forSlotAt: focusedIndex) }
    }

    func requestGoal(_ request: ScenarioEngine.GoalRequest) {
        enqueue(.goal(request))
    }

    func requestPreview(_ request: ScenarioEngine.PreviewRequest) {
        enqueue(.preview(request))
    }

    private func receive(_ result: ScenarioEngine.PreviewResult) {
        guard result.sequence == previewSequence, result.version == revision else { return }
        draftPreview = result.samples
    }

    private func receiveParameterPreview(_ result: ScenarioEngine.PreviewResult) {
        guard let id = previewSlot, result.sequence == parameterPreviewSequence, result.version == revision else { return }
        parameterPreview = result.samples
        if let failure = result.failure { noteDraftFailure(failure, inSlot: id) }
    }

    // MARK: Command bar

    package func requestCommandBarFocus(prefill: String? = nil) {
        if let prefill { commandText = prefill }
        commandBarFocusRequest += 1
    }

    /// Runs `commandText`. Returns the action for the caller to finish (copying needs AppKit),
    /// or nil when it was handled here or failed.
    @discardableResult
    public func runCommand() -> CommandBarAction? {
        do {
            let action = try CommandBarParser.parse(commandText, numbers: slots.indices.contains(focusedIndex) ? focused.writing.numbers : .commaPoint)
            let handledHere = try perform(action)
            commandText = ""
            return handledHere ? nil : action
        } catch CommandBarError.notUnderstood(_) where eventReader != nil {
            readPlainLanguage(commandText)
        } catch let error as CommandBarError {
            say(error.description, isError: true)
        } catch {
            say(String(describing: error), isError: true)
        }
        return nil
    }

    /// Runs the command bar's text and hands app-level actions to `onAppAction`.
    package func runCommandFromPanel() {
        if let action = runCommand() { onAppAction?(action) }
    }

    /// Performs an action. Returns false for actions the app must finish (copying).
    func perform(_ action: CommandBarAction) throws -> Bool {
        switch action {
        case .jumpToNow:
            jumpToNow()
            say("Now: " + DateText.monthYear(now))
        case .moveCursor(let date):
            show(date)
            say("Cursor at " + DateText.monthYear(cursor))
        case .findValue(let name, let value, let format, let currency):
            guard let index = slotForValue(named: name, format: format, currency: currency, value: value) else { return true }
            findValue(value, inSlotAt: index)
        case .focus(let text):
            guard focus(named: text) else { throw CommandBarError.notUnderstood("focus " + text) }
            say("Focused " + focused.title)
        case .addEvent(let kind, let amount, let at, let repeats, let typed):
            let money = focused.currency
            if let typed, !money.answers(to: typed) {
                say("\(focused.title) is in \(money.plural). Type the amount in \(focused.money.writing.symbol), or without a currency.",
                    isError: true)
                return true
            }
            let when = at ?? cursor
            let values = ["amount": amount]
            let sign = kind == "deposit" ? "+" : "−"
            let amountText = sign + focused.money.full(amount).replacingOccurrences(of: "−", with: "")
            if let repeats {
                add(RecurringEvent(kind: kind, values: values, first: when, every: repeats), toSlotAt: focusedIndex)
                say("Added \(amountText) \(Self.describe(repeats)) from \(DateText.monthYear(when)) to \(focused.title)")
            } else {
                add(Event(time: when, kind: kind, values: values), toSlotAt: focusedIndex)
                say("Added \(amountText) on \(DateText.monthYear(when)) to \(focused.title)")
            }
        case .setParameter(let name, let value, let at):
            let parameters = focused.parameters
            guard parameters.contains(name) else {
                say("\(focused.title) has no parameter called \(name). Its parameters: \(parameters.joined(separator: ", ")).", isError: true)
                return true
            }
            let when = at ?? cursor
            add(Event.set([name: value], at: when), toSlotAt: focusedIndex)
            say("Set \(name) to \(ValueStyle.number.axis(value)) from \(DateText.monthYear(when)) in \(focused.title)")
        case .addReading(let name, let value, let format, let typed, let percent, let at):
            guard let index = name.map(slotIndex(named:)) ?? focusedIndex else {
                say("There's no slot called “\(name ?? "")”. Slots: \(slots.map(\.title).joined(separator: ", ")).", isError: true)
                return true
            }
            let slot = slots[index]
            if let typed, !slot.currency.answers(to: typed) {
                say("\(slot.title) is in \(slot.currency.plural). Type the reading in \(slot.money.writing.symbol), or without a currency.",
                    isError: true)
                return true
            }
            if let format, format != slot.format {
                say("\(slot.title) isn't in \(format == .temperature ? "°C" : "money"). Type the reading without a unit, or choose another slot.",
                    isError: true)
                return true
            }
            // As in the Slot tab, a plain number for a percent is in percent: 4.5 is 4.5%.
            let reading = slot.format == .percent && !percent ? value / 100 : value
            if case .failure(let problem) = addReading(reading, at: at ?? Self.today(), toSlotAt: index) {
                say(problem.description, isError: true)
            }
        case .addModel(let text, let key):
            guard let template = ModelLibrary.named(text) else {
                say("There's no model called “\(text)”. Try savings account, loan, index fund or seasonal temperature.", isError: true)
                return true
            }
            if let key {
                guard (1...Self.bankSize).contains(key) else {
                    say("Slots go from 1 to \(Self.bankSize).", isError: true)
                    return true
                }
                if let taken = slots.first(where: { $0.key == key }) {
                    say("Slot \(key) has \(taken.title) in it. Remove it first, or add to another slot.", isError: true)
                    return true
                }
            }
            addModel(template, atPosition: key.map { $0 - 1 })
        case .removeSlot(let text):
            guard let index = slotIndex(named: text) else {
                say("There's no slot called “\(text)”. Slots: \(slots.map(\.title).joined(separator: ", ")).", isError: true)
                return true
            }
            guard canRemoveSlot else {
                say("A scenario needs at least one slot. Change its model instead.", isError: true)
                return true
            }
            requestRemoval(ofSlotAt: index)
            say("Confirm in the Slot tab to remove \(slots[index].title).")
        case .refit(let text):
            guard let index = text.map(slotIndex(named:)) ?? focusedIndex else {
                say("There's no slot called “\(text ?? "")”. Slots: \(slots.map(\.title).joined(separator: ", ")).", isError: true)
                return true
            }
            openRefit(slotAt: index)
        case .predict(let text, let model):
            guard let index = text.map(slotIndex(named:)) ?? focusedIndex else {
                say("There's no slot called “\(text ?? "")”. Slots: \(slots.map(\.title).joined(separator: ", ")).", isError: true)
                return true
            }
            if openPredict(slotAt: index, with: model), model != nil {
                say("↩ in the menu chooses the selected model, Esc leaves it as it is.")
            }
        case .undo:
            undo()
        case .redo:
            redo()
        case .copySnapshot, .copyData:
            return false
        }
        return true
    }

    /// The start of today, in UTC as the engine counts days: when a reading without a date is for.
    nonisolated static func today(_ clock: Date = Date()) -> Date {
        let day = CivilDate(clock)
        return CivilDate.date(year: day.year, month: day.month, day: day.day)
    }

    // MARK: Finding values

    /// How far ahead `goto` looks for a value before giving up.
    static let findHorizon: TimeInterval = 10_000 * 365.2425 * 86_400

    /// The slot a `goto` value refers to: the named one, else the focused slot if it's in the value's
    /// unit, else the only slot in that unit. A currency typed with the value must be the slot's:
    /// nothing converts between them. Explains the problem and returns nil otherwise.
    func slotForValue(named name: String?, format: ValueFormat?, currency typed: String? = nil, value: Double) -> Int? {
        func unit(_ format: ValueFormat, _ currency: Currency?) -> String {
            switch format {
            case .currency: return currency?.plural ?? "money"
            case .temperature: return "°C"
            case .number: return "plain numbers"
            case .percent: return "percent"
            }
        }
        /// The currency typed, for messages: "pounds" for "£".
        let typedCurrency = typed.flatMap(Currency.named)
        func fits(_ slot: SlotInfo) -> Bool {
            guard let format, slot.format == format else { return format == nil }
            return typed.map(slot.currency.answers(to:)) ?? true
        }
        if let name {
            guard let index = slotIndex(named: name) else {
                say("There's no slot called “\(name)”. Slots: \(slots.map(\.title).joined(separator: ", ")).", isError: true)
                return nil
            }
            let slot = slots[index]
            if format != nil, !fits(slot) {
                say("\(slot.title) is in \(unit(slot.format, slot.currency)), not \(unit(format!, typedCurrency)).", isError: true)
                return nil
            }
            return index
        }
        guard let format else { return focusedIndex }
        if fits(focused) { return focusedIndex }
        let matches = slots.indices.filter { fits(slots[$0]) }
        if matches.count == 1 { return matches[0] }
        if matches.isEmpty {
            say("No slot is in \(unit(format, typedCurrency)).", isError: true)
        } else {
            let names = matches.map { slots[$0].title }
            let shared = Set(matches.map { slots[$0].currency })
            let what = unit(format, shared.count == 1 ? shared.first : nil)
            say("Which slot? \(names.dropLast().joined(separator: ", ")) and \(names.last!) are in \(what). "
                + "Try goto \(names[0].lowercased()) \(slots[matches[0]].style.axis(value)), or focus one first.", isError: true)
        }
        return nil
    }

    /// Focuses the slot and moves the cursor to where its line first reaches `value`, looking ahead
    /// from now. The engine searches in the background, after any edits already queued.
    public func findValue(_ value: Double, inSlotAt index: Int) {
        guard slots.indices.contains(index) else { return }
        focus(index: index)
        let from = max(now, start)
        say("Looking for \(slots[index].style.full(value)) in \(slots[index].title)…")
        enqueue(.find(ScenarioEngine.FindRequest(slot: index, target: value, from: from,
                                                 limit: from.addingTimeInterval(Self.findHorizon))))
    }

    private func receive(_ result: ScenarioEngine.FindResult) {
        let slot = slots[result.request.slot]
        let target = slot.style.full(result.request.target)
        guard let startValue = result.startValue else {
            say("\(slot.title) has no value to start from yet.", isError: true)
            return
        }
        let verb = startValue < result.request.target ? "reaches" : "falls to"
        guard let found = result.found else {
            let verbNow = startValue < result.request.target ? "reach" : "fall to"
            say("\(slot.title) doesn't \(verbNow) \(target) in the next 10,000 years.", isError: true)
            return
        }
        if found.time == result.request.from {
            show(found.time)
            say("\(slot.title) is at \(target) now.")
            return
        }
        show(found.time)
        say("\(slot.title) \(verb) \(target) in \(DateText.monthYear(found.time)).")
    }

    public func say(_ text: String, isError: Bool = false) {
        message = text
        messageIsError = isError
        messageCount += 1
    }

    static func describe(_ rate: StepRate) -> String {
        switch rate {
        case .days(1): return "every day"
        case .weeks(1): return "every week"
        case .weeks(2): return "every 2 weeks"
        case .months(1): return "every month"
        case .quarters(1): return "every quarter"
        case .years(1): return "every year"
        default: return "on a schedule"
        }
    }

    // MARK: State for drawing
    //
    // Views read these separately so that SwiftUI only redraws what changed: moving the pointer
    // touches `cursor` alone, which only the cursor views read. All of them draw from `computed`.

    /// Everything the timeline draws that doesn't depend on the cursor.
    public func timelineState() -> TimelineState {
        _ = revision
        let margin: TimeInterval = 62 * 86_400
        let from = frame.start.addingTimeInterval(-margin)
        let through = frame.end.addingTimeInterval(margin)
        let computed = self.computed

        func samples(_ index: Int) -> [Sample] {
            guard let all = computed?.series, all.indices.contains(index), !slots[index].isPaused else { return [] }
            let series = all[index]
            guard !series.isEmpty else { return [] }
            var low = Self.firstIndex(in: series, atOrAfter: from)
            var high = Self.firstIndex(in: series, after: through)
            // When the samples kept don't reach an edge of the view, the one just past it too, so the
            // line does: the next point can be far away, as it is while a settled slot holds
            // (docs/DESIGN.md, 4.11).
            if low > 0, low >= high || series[low].time > frame.start { low -= 1 }
            if high < series.count, high <= low || series[high - 1].time < frame.end { high += 1 }
            return low < high ? Array(series[low..<high]) : []
        }
        /// The visible values' range. Values that overflowed (infinite or NaN) can't be placed on an
        /// axis, so they're left out and the line breaks there; the rest is clamped so a range
        /// and its padding stay finite.
        func range(_ list: [Sample]) -> (low: Double, high: Double)? {
            var low = Double.infinity, high = -Double.infinity
            for sample in list where sample.value.isFinite && frame.contains(sample.time) {
                low = min(low, sample.value)
                high = max(high, sample.value)
            }
            guard low <= high else { return nil }
            return (Self.clampToPlot(low), Self.clampToPlot(high))
        }

        let focusSlot = focused
        let focusSamples = samples(focusedIndex)
        let draftOnFocus = eventDraft.slotIndex == focusedIndex ? eventDraft : nil
        // Read every time, so the graph redraws when a preview arrives. `previewSlot` isn't
        // observed, so reading this only after checking it would miss a preview that arrives later,
        // such as Refit's.
        let slotPreview = parameterPreview
        let dragging = previewSlot == focusSlot.id && !slotPreview.isEmpty
        let held = heldBack.flatMap { $0.slot == focusSlot.id ? $0 : nil }
        let goalOnFocus = goal.flatMap { $0.slot == focusSlot.id ? $0 : nil }
        let goalMark = goalMark(forSlotAt: focusedIndex)
        let preview = goalOnFocus.map { $0.selectedFix?.line ?? [] }
            ?? (dragging ? slotPreview : draftOnFocus == nil ? [] : draftPreview)
        let readings = visibleReadings(ofSlotAt: focusedIndex, from: from, through: through)
        let driftAlert = drifts[focusSlot.id]
        let driftMark = driftAlert.map {
            DriftMark(text: $0.text, detail: $0.detail, line: $0.outcome.line, band: $0.outcome.band, cutoff: $0.outcome.cutoff)
        }
        let lineRange = range(focusSamples), previewRange = range(preview), readingRange = range(readings)
        let heldRange = range(held?.line ?? [])
        let bandRange = range((driftMark?.band ?? []).flatMap { [Sample(time: $0.time, value: $0.low), Sample(time: $0.time, value: $0.high)] })
        // Slots drawn over the graph (docs/UI.md, 5.12). Those with the same kind of value share
        // the axis, so it widens to fit them; the rest get a scale of their own.
        let overlaid = overlaidIDs
        let overlayLines = overlaid.compactMap { id in slots.firstIndex { $0.id == id } }.filter { $0 != focusedIndex }.map { index in
            let list = samples(index)
            return (index: index, samples: list, range: range(list), shares: slots[index].style.sharesAxis(with: focusSlot.style))
        }
        let shared = overlayLines.filter(\.shares).compactMap(\.range)
        var lows: [Double] = [lineRange?.low ?? readingRange?.low ?? 0, previewRange?.low ?? .infinity,
                              readingRange?.low ?? .infinity, heldRange?.low ?? .infinity, bandRange?.low ?? .infinity]
        var highs: [Double] = [lineRange?.high ?? readingRange?.high ?? 1, previewRange?.high ?? -.infinity,
                               readingRange?.high ?? -.infinity, heldRange?.high ?? -.infinity, bandRange?.high ?? -.infinity]
        lows += shared.map(\.low)
        highs += shared.map(\.high)
        var low = lows.min()!, high = highs.max()!
        if let goalMark {
            low = min(low, goalMark.target)
            high = max(high, goalMark.target)
        }
        var (domain, ticks) = niceTicks(low: low, high: high, includeZero: focusSlot.format == .currency)
        // While the target is dragged, the graph holds still, so the drag stays under the pointer.
        if goalOnFocus?.isDragging == true, let frozen = goalDomain {
            domain = frozen
            ticks = niceTicks(low: frozen.lowerBound, high: frozen.upperBound, includeZero: false).ticks.filter(frozen.contains)
        }
        let focus = FocusedSlotState(
            index: focusedIndex, name: focusSlot.title, summary: focusSlot.summary, color: focusSlot.color,
            style: focusSlot.style, samples: focusSamples, readings: readings, preview: preview,
            heldBack: held?.line ?? [], cutoff: held?.cutoff,
            draftDate: goalOnFocus.map { $0.selectedFix?.event.time } ?? (dragging ? nil : draftOnFocus?.date),
            yDomain: domain, yTicks: ticks, events: markers(forSlotAt: focusedIndex),
            editingEventID: editingEvent?.slot == focusSlot.id ? editingEvent?.id : nil,
            pausedReason: focusSlot.pausedReason, stoppedReason: slotFailures[focusSlot.id]?.text, drift: driftMark,
            goal: goalMark)

        let overlays = overlayLines.map { line -> OverlayState in
            let slot = slots[line.index]
            let own = line.shares ? nil
                : niceTicks(low: line.range?.low ?? 0, high: line.range?.high ?? 1, includeZero: slot.format == .currency).domain
            return OverlayState(id: line.index, key: slot.key, name: slot.title, color: slot.color, style: slot.style,
                                samples: line.samples, yDomain: own ?? domain, ownScale: !line.shares)
        }

        let lanes = slots.enumerated().filter { $0.offset != focusedIndex }.map { index, slot -> LaneState in
            let list = samples(index)
            let bounds = range(list) ?? (0, 1)
            return LaneState(id: index, key: slot.key, name: slot.title, color: slot.color, samples: list,
                             yDomain: Self.laneDomain(low: bounds.low, high: bounds.high), reads: slot.reads,
                             pausedReason: slot.pausedReason, stoppedReason: slotFailures[slot.id]?.text,
                             drift: drifts[slot.id]?.detail, overlaid: overlaid.contains(slot.id), style: slot.style)
        }

        return TimelineState(scenarioName: name, frame: frame, now: now, start: start, focus: focus, lanes: lanes,
                             timeTicks: TimelineState.timeTicks(for: frame), overlays: overlays)
    }

    /// The readout and lane values at the cursor, from the latest results. Shows "…" while the
    /// cursor is past what's been computed.
    public func cursorState() -> CursorState {
        let computed = self.computed
        // Before the start there's no model, only readings (docs/UI.md, 5.1).
        let beforeStart = cursor < start
        let ready = computed.map { !beforeStart && cursor <= $0.through } ?? false
        func value(_ index: Int) -> Double? {
            guard ready, !slots[index].isPaused, let all = computed?.series, all.indices.contains(index) else { return nil }
            return Self.held(all[index], at: cursor)
        }
        let focusSlot = focused
        let focusValue = value(focusedIndex)
        var overlayValues: [Int: Double] = [:]
        for index in overlaidIndices {
            if let value = value(index) { overlayValues[index] = value }
        }
        var laneValues: [Int: String] = [:]
        for (index, slot) in slots.enumerated() where index != focusedIndex {
            laneValues[index] = slot.isPaused ? "Paused" : beforeStart ? "—" : ready ? (value(index).map(slot.style.full) ?? "—") : "…"
        }
        if focusSlot.isPaused {
            return CursorState(date: cursor, readoutDate: DateText.precise(cursor, span: frame.span), readoutValue: "—",
                               readoutNote: "Paused", focusValue: nil, laneValues: laneValues, overlayValues: overlayValues)
        }
        if beforeStart {
            let reading = reading(ofSlotAt: focusedIndex, at: cursor)
            return CursorState(date: cursor, readoutDate: DateText.precise(cursor, span: frame.span),
                               readoutValue: reading.map(focusSlot.style.full) ?? "—",
                               readoutNote: reading == nil ? "Before the start" : "Reading",
                               focusValue: reading, laneValues: laneValues, overlayValues: overlayValues)
        }
        let observed = readingSpan(ofSlotAt: focusedIndex).map { cursor >= $0.first && cursor <= $0.last } ?? false
        return CursorState(date: cursor, readoutDate: DateText.precise(cursor, span: frame.span),
                           readoutValue: ready ? (focusValue.map(focusSlot.style.full) ?? "—") : "…",
                           readoutNote: !ready ? "Computing" : observed ? "Reading" : cursor > now ? "Projection" : "Model",
                           focusValue: focusValue, laneValues: laneValues, overlayValues: overlayValues)
    }

    /// "Computed through Dec 2045 · 5 of 8 slots · 1 link".
    public func statusText() -> String {
        let paused = slots.filter(\.isPaused).count
        return [
            // Slots that settled for ever don't hold the others back, and when every slot has, say so.
            computed?.computedThrough.map { $0 >= .distantFuture ? "Every slot has settled" : "Computed through " + DateText.monthYear($0) }
                ?? (paused == slots.count ? "Nothing to compute" : "Computing…"),
            "\(slots.count) of \(Scenario.bankSize) slots",
            "\(linkCount) link\(linkCount == 1 ? "" : "s")",
        ].joined(separator: " · ") + (paused > 0 ? " · \(paused) paused" : "")
    }

    /// The whole panel at once, for clipboard snapshots and tests.
    public func panelState() -> PanelState {
        PanelState(timeline: timelineState(), cursor: cursorState(), status: statusText(), eventPreview: eventPreview(),
                   backdrop: backdropState())
    }

    /// What's drawn behind the focused graph (docs/DESIGN.md, 9.6): its backdrop, with the field at the
    /// cursor or the position there. Only the backdrop's view reads it, so only it redraws as the
    /// field changes.
    public func backdropState() -> BackdropState? {
        guard slots.indices.contains(focusedIndex) else { return nil }
        let slot = slots[focusedIndex]
        guard let binding = slot.backdrop, !slot.isPaused, configuration.backdrops.backdrop(id: binding.id) != nil else { return nil }
        var input = BackdropInput(color: slot.color)
        if let latitude = binding.latitude, let longitude = binding.longitude {
            input.point = GeoPoint.valid(latitude: outputValue(latitude, ofSlotAt: focusedIndex, at: cursor),
                                         longitude: outputValue(longitude, ofSlotAt: focusedIndex, at: cursor))
        } else if descriptors.indices.contains(focusedIndex), let descriptor = descriptors[focusedIndex],
                  let field = binding.field(in: descriptor, catalog: configuration.backdrops) {
            input.field = fieldsAtCursor[slot.id]?[field.name]
            input.label = field.label
            input.quantity = field.quantity
            input.scale = field.scale
            for variable in descriptor.variables where field.keys.contains(variable.name) {
                if let label = variable.label { input.keyLabels[variable.name] = label }
            }
        }
        return BackdropState(id: binding.id, input: input)
    }

    private func markers(forSlotAt index: Int) -> [EventMarker] {
        var markers: [EventMarker] = []
        for event in configs[index].events where event.time <= frame.end {
            markers.append(EventMarker(id: event.id, date: event.time, endDate: nil, label: label(for: event, inSlotAt: index), kind: .oneOff))
        }
        for rule in configs[index].rules where rule.first <= frame.end {
            let end = min(rule.until ?? frame.end, frame.end)
            markers.append(EventMarker(id: rule.id, date: rule.first, endDate: end, label: label(for: rule, inSlotAt: index),
                                       kind: .recurring))
        }
        let generated = computed.flatMap { $0.generated.indices.contains(index) ? $0.generated[index] : nil } ?? []
        for event in generated where frame.contains(event.time) {
            markers.append(EventMarker(id: event.id, date: event.time, endDate: nil, label: event.kind, kind: .generated))
        }
        return markers.sorted { $0.date < $1.date }
    }

    /// The last sample at or before `date`.
    static func held(_ samples: [Sample], at date: Date) -> Double? {
        let index = firstIndex(in: samples, after: date) - 1
        return index >= 0 ? samples[index].value : nil
    }

    /// The first sample after `date` (binary search). Compares dates directly: nudging `date` by a
    /// microsecond instead stops working past about 2150, where a Date can't hold that difference.
    static func firstIndex(in samples: [Sample], after date: Date) -> Int {
        var low = 0, high = samples.count
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].time <= date { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// The first sample at or after `date` (binary search).
    static func firstIndex(in samples: [Sample], atOrAfter date: Date) -> Int {
        var low = 0, high = samples.count
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].time < date { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// Like `label(for:)`, with amounts in the slot's currency and a parameter change in the model's
    /// words: "+£500", "Interest rate → 4%".
    func label(for event: Event, inSlotAt index: Int) -> String {
        guard event.kind == Event.setKind, slots.indices.contains(index) else {
            return Self.label(for: event, amounts: amountStyle(inSlotAt: index, kind: event.kind))
        }
        return event.values.sorted { $0.key < $1.key }.map { name, value in
            guard let parameter = slots[index].parameterValues.first(where: { $0.name == name }) else {
                return "\(name) → \(ValueStyle.number.axis(value))"
            }
            return "\(parameter.label) → \(parameter.text(value))"
        }.joined(separator: ", ")
    }

    /// How a slot's deposits and withdrawals are written: in its currency and style. Without the
    /// slot, the scenario's.
    package func money(inSlotAt index: Int) -> ValueStyle {
        if slots.indices.contains(index) { return slots[index].money }
        return ValueStyle(.currency, currency: currency, writing: currency.writing(numberSetting))
    }

    /// "+$500 every month", "Vaccinate 6,000 every week".
    func label(for rule: RecurringEvent, inSlotAt index: Int) -> String {
        label(for: Event(time: rule.first, kind: rule.kind, values: rule.values), inSlotAt: index) + " " + Self.describe(rule.every)
    }

    /// How the amounts of a slot's events are written. Deposits, withdrawals and overpayments are
    /// money; other kinds are money only when the slot's graph shows money, so vaccinating 6,000
    /// people in an Epidemic slot doesn't read as $6,000.
    func amountStyle(inSlotAt index: Int, kind: String) -> ValueStyle {
        guard slots.indices.contains(index), !Self.moneyKinds.contains(kind), slots[index].format != .currency else {
            return money(inSlotAt: index)
        }
        return ValueStyle(.number, currency: slots[index].currency, writing: slots[index].writing)
    }

    static let moneyKinds: Set<String> = ["deposit", "withdraw", "overpay"]

    /// "+$500", "−$6,000 overpayment", "Vaccinate 6,000", or the kind alone when it has no single amount.
    static func label(for event: Event, amounts: ValueStyle) -> String {
        let amount = event.values["amount"].map(amounts.full)
        switch event.kind {
        case "deposit": return "+" + (amount ?? "")
        case "withdraw": return "−" + (amount ?? "")
        case "overpay": return "−" + (amount ?? "") + " overpayment"
        case Event.setKind:
            return event.values.sorted { $0.key < $1.key }
                .map { "\($0.key) → \(ValueStyle.number.axis($0.value))" }.joined(separator: ", ")
        default:
            let name = EventDraft.title(forKind: event.kind)
            guard let amount, event.values.count == 1 else { return name }
            return name + " " + amount
        }
    }

    // MARK: Snapshot

    /// The visible data for the clipboard: the focused slot first, then the lanes.
    public func snapshotData() -> SnapshotData {
        let state = panelState()
        var order = [focusedIndex]
        order += slots.indices.filter { $0 != focusedIndex }
        let slotData = order.map { index in
            let slot = slots[index]
            let series = computed.flatMap { $0.series.indices.contains(index) ? $0.series[index] : nil } ?? []
            let points = (slot.isPaused ? [] : series)
                .filter { frame.contains($0.time) }
                .map { SnapshotData.Point(t: $0.time, v: $0.value) }
            return SnapshotData.Slot(name: slot.title, variable: slot.variable, color: slot.colorHex,
                                     format: slot.format, currency: slot.format == .currency ? slot.currency.code : nil,
                                     points: points)
        }
        return SnapshotData(scenario: name, createdAt: Date(), start: state.frame.start, end: state.frame.end,
                            cursor: cursor, now: now, slots: slotData)
    }
}
