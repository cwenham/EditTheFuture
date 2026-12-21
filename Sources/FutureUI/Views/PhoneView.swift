import SwiftUI
import FutureKit

// The iPhone's editor (docs/UI.md, 9): one focused slot with slot chips across the top, a large
// readout at the cursor, the graph to scrub with a finger, the focused slot's events as chips, the
// other slots with sparklines, and an ask bar at the bottom. Editing opens the Mac's panes in sheets.
// It builds on the Mac too, so tests can mount it.

/// What the phone's editor asks of the app around it.
public struct PhoneActions {
    /// Shows the scenarios: switching, new, copies and renaming.
    public var openScenarios: () -> Void
    /// Shows pairing and lending to a Mac (docs/DESIGN.md, 7).
    public var openLending: () -> Void
    /// "Lending to iMac", while it lends, for the menu.
    public var lendingNote: String?

    public init(openScenarios: @escaping () -> Void, openLending: @escaping () -> Void, lendingNote: String? = nil) {
        self.openScenarios = openScenarios
        self.openLending = openLending
        self.lendingNote = lendingNote
    }
}

/// A scenario on a phone, to read and edit.
public struct PhoneScenarioView: View {
    @Bindable var store: ScenarioStore
    let actions: PhoneActions
    @State private var sheet: PhoneSheet?
    @FocusState private var askFocused: Bool

    public init(store: ScenarioStore, actions: PhoneActions) {
        self.store = store
        self.actions = actions
    }

    enum PhoneSheet: String, Identifiable {
        case event, slot, formula
        var id: String { rawValue }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PhoneHeader(store: store, actions: actions, show: { sheet = $0 })
            PhoneChips(store: store)
                .padding(.bottom, 6)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            PhoneReadout(store: store)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
            PhoneGraph(store: store, editEvent: { id in
                store.editEvent(id: id)
                if store.editingEvent != nil { sheet = .event }
            })
            .frame(minHeight: 220, maxHeight: 360)
            .padding(.horizontal, 8)
            PhoneEventChips(store: store,
                            add: {
                                store.beginEvent(at: store.cursor)
                                sheet = .event
                            },
                            edit: { id in
                                store.editEvent(id: id)
                                if store.editingEvent != nil { sheet = .event }
                            })
                .padding(.vertical, 8)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            PhoneLanes(store: store)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PhoneAskBar(store: store, focused: $askFocused)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.panel)
        .environment(\.compactTimeline, true)
        .futureAppearance()
        .sheet(item: $sheet, onDismiss: sheetClosed) { which in
            PhoneSheetContent(store: store, which: which, close: { sheet = nil })
        }
        // The chips' menus ask for the Slot tab, as on the Mac; the phone shows it in a sheet.
        .onChange(of: store.sidePane) { _, pane in
            if pane == .slot, sheet == nil { sheet = .slot }
        }
    }

    private func sheetClosed() {
        if store.editingEvent != nil { store.stopEditingEvent() }
        // Back to the Event tab, so the next "Slot settings" is a change the phone sees.
        if store.sidePane != .event { store.sidePane = .event }
    }
}

// MARK: Header and chips

struct PhoneHeader: View {
    let store: ScenarioStore
    let actions: PhoneActions
    let show: (PhoneScenarioView.PhoneSheet) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: actions.openScenarios) {
                HStack(spacing: 6) {
                    Image(systemName: "chart.line.uptrend.xyaxis").futureFont(14, weight: .semibold)
                    Text(store.name).futureFont(17, weight: .semibold).lineLimit(1)
                    Image(systemName: "chevron.down").futureFont(10, weight: .bold).foregroundStyle(Theme.secondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Scenario: \(store.name)")
            .accessibilityHint("Shows your scenarios")
            Spacer(minLength: 4)
            Button { store.undo() } label: { Image(systemName: "arrow.uturn.backward").phoneIcon() }
                .buttonStyle(.plain)
                .disabled(!store.canUndo)
                .accessibilityLabel("Undo")
            Button { store.redo() } label: { Image(systemName: "arrow.uturn.forward").phoneIcon() }
                .buttonStyle(.plain)
                .disabled(!store.canRedo)
                .accessibilityLabel("Redo")
            Menu {
                Button { show(.slot) } label: { Label("\(store.focused.title) Settings", systemImage: "slider.horizontal.3") }
                if store.focused.hasText {
                    Button { show(.formula) } label: { Label("Edit \(store.focused.noun.capitalized)", systemImage: "function") }
                }
                Divider()
                Button(action: actions.openLending) {
                    Label(actions.lendingNote ?? "Lend to Mac…", systemImage: "desktopcomputer")
                }
            } label: {
                Image(systemName: "ellipsis.circle").phoneIcon()
            }
            .accessibilityLabel("More")
        }
        .padding(.horizontal, 16)
    }
}

extension Image {
    /// A toolbar symbol with a touch target of 44 points (docs/UI.md, 8).
    @MainActor func phoneIcon() -> some View {
        futureFont(18).frame(width: 44, height: 44).contentShape(Rectangle())
    }
}

/// The slots' chips, scrolling sideways, with a chip to add one in the first free place.
struct PhoneChips: View {
    let store: ScenarioStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(0..<ScenarioStore.bankSize, id: \.self) { position in
                    if let index = store.slotIndex(atPosition: position) {
                        SlotChip(store: store, slot: store.slots[index], selected: index == store.focusedIndex,
                                 overlaid: store.isOverlaid(store.slots[index].id))
                    }
                }
                if let free = store.freePositions.first {
                    EmptySlotChip(store: store, position: free)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }
}

// MARK: Readout and graph

/// The date and value at the cursor, large. Only it redraws as the finger scrubs.
struct PhoneReadout: View {
    let store: ScenarioStore

    var body: some View {
        let state = store.cursorState()
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.readoutDate)
                    .futureFont(14)
                    .foregroundStyle(Theme.secondary)
                Text(state.readoutValue)
                    .futureFont(34, weight: .semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                if !state.readoutNote.isEmpty {
                    Text(state.readoutNote)
                        .futureFont(13)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            NowButton { store.jumpToNow() }
        }
        // A tick at each new year as the finger scrubs (docs/UI.md, 9).
        .sensoryFeedback(.selection, trigger: Calendar.current.component(.year, from: state.date))
    }
}

/// The focused graph, its time axis and events strip. A finger on the graph scrubs the cursor; a
/// drag along the axis or the events strip moves through time; a pinch zooms around the cursor.
/// Tapping an event opens it.
struct PhoneGraph: View {
    @Environment(\.timelineLayout) private var layout
    let store: ScenarioStore
    let editEvent: (UUID) -> Void
    @State private var lastPanX: CGFloat?
    @State private var lastMagnification: CGFloat?

    var body: some View {
        let timeline = store.timelineState()
        GeometryReader { geometry in
            let plotWidth = layout.plotWidth(forTotal: geometry.size.width)
            let focusHeight = max(120, geometry.size.height - layout.heightBelowFocus(laneCount: 0, events: true, lanes: false))
            TimelineRows(timeline: timeline, cursor: .live(store), backdrop: .live(store), plotWidth: plotWidth,
                         focusHeight: focusHeight, interactions: interactions, showsEvents: true, showsLanes: false)
                .contentShape(Rectangle())
                .simultaneousGesture(drag(plotWidth: plotWidth, focusHeight: focusHeight))
                .simultaneousGesture(pinch)
                .accessibilityElement(children: .contain)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: store.moveCursor(by: 1)
                    case .decrement: store.moveCursor(by: -1)
                    @unknown default: break
                    }
                }
        }
    }

    private var interactions: TimelineInteractions {
        TimelineInteractions(selectSlot: { _, _ in },
                             pickDate: { store.setCursor(fraction: $0) },
                             pickDateOnLane: { _, _ in },
                             editEvent: editEvent)
    }

    private func drag(plotWidth: CGFloat, focusHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if value.startLocation.y <= focusHeight {
                    store.setCursor(fraction: Double((value.location.x - layout.plotLeading) / plotWidth))
                } else {
                    let last = lastPanX ?? value.startLocation.x
                    let moved = value.location.x - last
                    lastPanX = value.location.x
                    if moved != 0 { store.pan(by: -Double(moved / plotWidth)) }
                }
            }
            .onEnded { _ in lastPanX = nil }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let last = lastMagnification ?? 1
                lastMagnification = value.magnification
                guard value.magnification > 0, last > 0 else { return }
                store.zoom(by: Double(last / value.magnification))
            }
            .onEnded { _ in lastMagnification = nil }
    }
}

// MARK: Events and the other slots

/// The focused slot's events in view, as chips that open them, after a chip to add one at the cursor.
struct PhoneEventChips: View {
    let store: ScenarioStore
    let add: () -> Void
    let edit: (UUID) -> Void

    var body: some View {
        let focus = store.timelineState().focus
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button(action: add) {
                    Label("Event", systemImage: "plus")
                        .futureFont(13, weight: .medium)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Theme.proposal.opacity(0.18), in: Capsule())
                        .overlay(Capsule().stroke(Theme.proposal.opacity(0.5)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add an event at the cursor")
                ForEach(focus.events.filter { $0.kind != .generated }) { marker in
                    Button { edit(marker.id) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: marker.kind == .recurring ? "repeat" : "diamond.fill")
                                .futureFont(9)
                                .foregroundStyle(Color(focus.color))
                            Text(marker.label).futureFont(13).lineLimit(1)
                            Text(DateText.monthYear(marker.date)).futureFont(11).foregroundStyle(Theme.secondary)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Theme.ink.opacity(0.06), in: Capsule())
                        .overlay(Capsule().stroke(Theme.chipBorder))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit \(marker.label), \(DateText.monthYear(marker.date))")
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// The other slots, each with its sparkline and its value at the cursor. Tapping one focuses it.
struct PhoneLanes: View {
    let store: ScenarioStore

    var body: some View {
        let timeline = store.timelineState()
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(timeline.lanes) { lane in
                    Button { store.focus(index: lane.id) } label: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 2).fill(Color(lane.color)).frame(width: 4, height: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lane.name).futureFont(15, weight: .medium).lineLimit(1)
                                if let reason = lane.pausedReason ?? lane.stoppedReason {
                                    Text(reason).futureFont(11).foregroundStyle(Theme.warning).lineLimit(1)
                                } else if let reads = lane.reads {
                                    Text(reads).futureFont(11).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            LanePlot(lane: lane, timeline: timeline, scales: nil)
                                .frame(width: 96, height: 30)
                            LaneValue(cursor: .live(store), slotIndex: lane.id)
                                .frame(width: 92, alignment: .trailing)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Focus \(lane.name)")
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 30)
                }
            }
        }
    }
}

// MARK: The ask bar

/// Typed or dictated commands and events, as in the Mac's command bar. Text it doesn't understand
/// goes to the event reader, whose answer shows above it to add or let go (docs/UI.md, 4.1).
struct PhoneAskBar: View {
    @Bindable var store: ScenarioStore
    var focused: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reading = store.plainReading {
                PlainReadingView(reading: reading, add: { store.addPlainReading() }, dismiss: { store.dismissPlainReading() })
            }
            if let message = store.message {
                Text(message)
                    .futureFont(12)
                    .foregroundStyle(store.messageIsError ? Theme.error : Theme.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 8) {
                Image(systemName: "sparkles").futureFont(14).foregroundStyle(Theme.secondary)
                TextField("Add an event or ask: +500 monthly from March", text: $store.commandText)
                    .futureFont(15)
                    .focused(focused)
                    .submitLabel(.go)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit {
                        if let reading = store.plainReading, reading.canAdd,
                           reading.text == store.commandText.trimmingCharacters(in: .whitespacesAndNewlines) {
                            store.addPlainReading()
                        } else {
                            store.runCommandFromPanel()
                        }
                    }
                    .onChange(of: store.commandText) {
                        if let reading = store.plainReading,
                           reading.text != store.commandText.trimmingCharacters(in: .whitespacesAndNewlines) {
                            store.dismissPlainReading()
                        }
                    }
                if !store.commandText.isEmpty {
                    Button { store.commandText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(Theme.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(Theme.panel)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}

// MARK: Sheets

/// The Mac's panes, each in a sheet of its own on the phone.
struct PhoneSheetContent: View {
    let store: ScenarioStore
    let which: PhoneScenarioView.PhoneSheet
    let close: () -> Void
    /// The slot sheet's "Edit formula…" opens the editor on top of it, with Back to the slot.
    @State private var showsFormula = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationDestination(isPresented: $showsFormula) {
                    FormulaEditorPane(store: store)
                        .navigationTitle(formulaTitle)
                        #if os(iOS)
                        .navigationBarTitleDisplayMode(.inline)
                        #endif
                        .background(Theme.panel)
                }
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
                }
        }
        .presentationDetents(which == .event ? [.medium, .large] : [.large])
        .presentationBackground(Theme.panel)
        .futureAppearance()
        .onChange(of: store.eventEditsFinished) { if which == .event { close() } }
        .onChange(of: store.sidePane) { _, pane in
            if which == .slot, pane == .formula, !showsFormula { showsFormula = true }
        }
        .onChange(of: showsFormula) { _, shows in
            // Back to the slot: its pane again, so "Edit formula…" opens the editor next time too.
            if !shows, which == .slot, store.sidePane != .slot { store.sidePane = .slot }
        }
    }

    @ViewBuilder private var content: some View {
        switch which {
        case .event: EventEditor(store: store)
        case .slot: SlotEditor(store: store)
        case .formula: FormulaEditorPane(store: store)
        }
    }

    private var title: String {
        switch which {
        case .event: store.editingEvent == nil ? "Add an Event" : "Edit Event"
        case .slot: store.focused.title
        case .formula: formulaTitle
        }
    }

    private var formulaTitle: String { store.focused.title + " " + store.focused.noun.capitalized }
}
