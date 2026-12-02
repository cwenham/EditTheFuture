#if os(macOS)
import SwiftUI
import FutureFormula
import FutureScript
import FutureKit

/// The side pane's Formula tab (docs/UI.md, 5.7): the focused slot's formula, checked as you
/// type, with fixes for its mistakes and a palette of functions and other slots' values.
struct FormulaPane: View {
    @Bindable var store: ScenarioStore
    @State private var insertRequest: FormulaInsertRequest?
    @State private var insertCount = 0

    var body: some View {
        if !store.focused.hasText {
            ModuleNote(slot: store.focused)
        } else {
            editor
        }
    }

    @ViewBuilder private var editor: some View {
        let slot = store.focused
        let index = store.focusedIndex
        let text = store.formulaText(forSlotAt: index)
        let check = store.formulaChecks[slot.id]
        // A check of earlier text says nothing about this text yet.
        let current = check?.text == text ? check : nil
        let drafted = store.hasFormulaDraft(forSlotAt: index)
        let summaries = store.formulaSlotSummaries(excludingSlotAt: index)
        let titles = Dictionary(uniqueKeysWithValues: store.slots.map { ($0.name, ($0.title, Color($0.color), $0.key)) })

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(Color(slot.color)).frame(width: 10, height: 10)
                Text(slot.title).futureFont(14, weight: .semibold).lineLimit(1)
                Text(slot.summary).futureFont(11).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 4)
                if drafted {
                    Text("Not applied")
                        .futureFont(11, weight: .medium)
                        .foregroundStyle(Theme.proposal)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.proposal.opacity(0.5)))
                }
            }

            FormulaEditor(
                text: text, language: slot.kind, diagnosedText: check?.text, diagnoses: check?.diagnoses ?? [],
                completions: { source, cursor in Self.complete(source, at: cursor, kind: slot.kind, slots: summaries, ownName: slot.name) },
                insertRequest: insertRequest,
                onChange: { new in act(slot.id) { store.editFormula(new, forSlotAt: $0) } },
                onApply: { act(slot.id) { store.applyFormula(forSlotAt: $0) } })
                .id(slot.id)
                .frame(minHeight: 160, maxHeight: .infinity)

            problems(current, slot: slot, drafted: drafted)

            HStack {
                Button("Revert") { act(slot.id) { store.revertFormula(forSlotAt: $0) } }
                    .disabled(!drafted)
                    .help("Put back the slot's \(slot.noun)")
                Spacer()
                Button("Apply") { act(slot.id) { store.applyFormula(forSlotAt: $0) } }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.proposal.opacity(0.85))
                    .foregroundStyle(Theme.onAccent)
                    .disabled(!drafted || current?.compiles == false)
                    .help("Use this \(slot.noun) (Command-Return). Undo puts the old one back.")
            }
            .futureControlSize(.small)

            Group {
                if case .script(let language) = slot.kind {
                    ScriptPalette(text: text, language: language, slots: summaries, titles: titles, insert: insert)
                } else {
                    InsertPalette(text: text, slots: summaries, titles: titles, insert: insert)
                }
            }
            .scaledFrame(height: 200)
        }
        .onAppear { store.updateFormulaCheck(forSlotAt: index) }
        .onChange(of: slot.id) { act(slot.id) { store.updateFormulaCheck(forSlotAt: $0) } }
    }

    private func insert(_ text: String, caretBack: Int) {
        insertCount += 1
        insertRequest = FormulaInsertRequest(id: insertCount, text: text, caretBack: caretBack)
    }

    /// Completion for a formula, or for a script in its language.
    static func complete(_ source: String, at cursor: Int, kind: ModelKind, slots: [FormulaSlotSummary],
                         ownName: String) -> (range: NSRange, items: [FormulaCompletion]) {
        guard case .script(let language) = kind else {
            return FormulaCompleter.complete(source, at: cursor, slots: slots, ownName: ownName)
        }
        let summaries = slots.map { ScriptSlotSummary(name: $0.name, values: $0.values.map(\.name), events: $0.events) }
        let (range, items) = ScriptCompleter.complete(source, at: cursor, language: language, slots: summaries)
        return (range, items.map { item in
            let kind: FormulaCompletion.Kind
            switch item.kind {
            case .parameter: kind = .parameter
            case .variable, .input: kind = .variable
            case .field: kind = .eventField
            case .slot: kind = .slot
            case .slotValue: kind = .slotValue
            case .slotEvent: kind = .slotEvent
            case .api: kind = .builtin
            case .library: kind = .function
            case .keyword: kind = .keyword
            }
            return FormulaCompletion(text: item.text, label: item.label, detail: item.detail, kind: kind, caretBack: item.caretBack)
        })
    }

    /// Runs an action on the slot wherever it is now (never an index kept from an earlier drawing).
    private func act(_ id: UUID, _ action: (Int) -> Void) {
        if let index = store.slotIndex(id: id) { action(index) }
    }

    @ViewBuilder
    private func problems(_ check: FormulaCheck?, slot: ScenarioStore.SlotInfo, drafted: Bool) -> some View {
        let diagnoses = check?.diagnoses ?? []
        if diagnoses.isEmpty {
            Text(drafted
                 ? (check?.compiles == true ? "No mistakes. The dashed line shows the new \(slot.noun); ⌘↩ applies it." : "Checking…")
                 : "Type to change the \(slot.noun). The graph previews it as you go, and nothing changes until you apply it.")
                .futureFont(11)
                .foregroundStyle(drafted && check?.compiles == true ? Theme.success : Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(diagnoses.prefix(3).enumerated()), id: \.offset) { _, diagnosis in
                    ProblemBox(diagnosis: diagnosis) { fix in act(slot.id) { store.useFormulaFix(fix, forSlotAt: $0) } }
                }
                if diagnoses.count > 3 {
                    Text("And \(diagnoses.count - 3) more").futureFont(11).foregroundStyle(Theme.secondary)
                }
            }
        }
    }
}

/// One mistake or warning, with buttons for its fixes.
private struct ProblemBox: View {
    let diagnosis: FormulaDiagnosis
    let useFix: (FormulaFix) -> Void

    var body: some View {
        let isError = diagnosis.severity == .error
        let tint = isError ? Theme.error : Theme.warning
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: isError ? "exclamationmark.circle" : "exclamationmark.triangle")
                    .futureFont(13)
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(diagnosis.title).futureFont(12, weight: .semibold)
                    if let detail = diagnosis.detail {
                        Text(detail).futureFont(11).foregroundStyle(Theme.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let line = diagnosis.line {
                    Text("Line \(line)").futureFont(11).monospacedDigit().foregroundStyle(tint)
                }
            }
            if !diagnosis.fixes.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(diagnosis.fixes.enumerated()), id: \.offset) { offset, fix in
                        Button(fix.title) { useFix(fix) }
                            .futureControlSize(.small)
                            .buttonStyle(.bordered)
                            .help("Make the change: \(fix.title)")
                    }
                }
                .padding(.leading, 21)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(tint.opacity(0.35)))
        .accessibilityElement(children: .contain)
    }
}

/// Functions, values, and other slots' values, each a click away from the caret.
private struct InsertPalette: View {
    @Environment(\.futureStyle) private var style
    private var codeColors: FormulaColors { FormulaColors(style.colors.code) }
    let text: String
    let slots: [FormulaSlotSummary]
    let titles: [String: (title: String, color: Color, key: Int)]
    let insert: (String, Int) -> Void

    var body: some View {
        let declared = FormulaCompleter.declaredNames(in: text)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                section("Functions") {
                    ForEach(FormulaVocabulary.functions) { entry in
                        chip(entry.name, color: codeColors.color(.function), help: "\(entry.usage): \(entry.summary)") {
                            insert(entry.name + "()", 1)
                        }
                    }
                }
                section("Time and constants") {
                    ForEach(FormulaVocabulary.builtins) { entry in
                        chip(entry.name, color: codeColors.color(.builtin), help: entry.summary) { insert(entry.name, 0) }
                    }
                }
                if !declared.parameters.isEmpty || !declared.variables.isEmpty {
                    section("This formula") {
                        ForEach(declared.parameters + declared.variables, id: \.self) { name in
                            chip(name, color: codeColors.plain,
                                 help: declared.parameters.contains(name) ? "Parameter" : "Value in this formula") { insert(name, 0) }
                        }
                    }
                }
                ForEach(slots, id: \.name) { slot in
                    let info = titles[slot.name]
                    section(info.map { "\($0.title) · slot \($0.key)" } ?? slot.name, color: info?.color) {
                        ForEach(slot.values, id: \.name) { value in
                            chip(value.name, color: codeColors.color(.reference),
                                 help: "\(slot.name).\(value.name): \(value.label). Same step; add [t-1] for the step before.") {
                                insert("\(slot.name).\(value.name)", 0)
                            }
                        }
                        ForEach(slot.events, id: \.self) { event in
                            chip(event, color: codeColors.color(.keyword), help: "An event \(slot.name) sends. Use it in on \(slot.name).\(event): …") {
                                insert("\(slot.name).\(event)", 0)
                            }
                        }
                    }
                }
            }
            .padding(.trailing, 6)
        }
        .accessibilityLabel("Insert")
    }

    private func section<Content: View>(_ title: String, color: Color? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let color { Circle().fill(color).frame(width: 7, height: 7) }
                Text(title).futureFont(11).foregroundStyle(Theme.secondary)
            }
            FlowLayout(spacing: 4) { content() }
        }
    }

    private func chip(_ label: String, color: NSColor, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .futureFont(11.5, design: .monospaced)
                .foregroundStyle(Color(nsColor: color))
                .padding(.horizontal, 7)
                .scaledFrame(height: 22)
                .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel("Insert \(label)")
    }
}

/// The script API, the time, the script's own values and other slots' values, each a click away.
private struct ScriptPalette: View {
    @Environment(\.futureStyle) private var style
    private var codeColors: FormulaColors { FormulaColors(style.colors.code) }
    let text: String
    let language: ScriptLanguage
    let slots: [FormulaSlotSummary]
    let titles: [String: (title: String, color: Color, key: Int)]
    let insert: (String, Int) -> Void

    var body: some View {
        let declared = ScriptCompleter.declaredNames(in: text, language: language)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                section("Script") {
                    ForEach(ScriptVocabulary.declarations) { entry in
                        chip(entry.name, color: codeColors.scriptColor(ScriptTokenKind.api), help: entry.summary) {
                            let insertion = entry.insertion(language)
                            insert(insertion.text, insertion.caretBack)
                        }
                    }
                }
                section("Time: t") {
                    ForEach(ScriptVocabulary.time, id: \.name) { field in
                        chip("t." + field.name, color: codeColors.scriptColor(ScriptTokenKind.field), help: field.summary) {
                            let call = ["random", "normal", "emit"].contains(field.name)
                            insert("t." + field.name + (call ? "()" : ""), call ? 1 : 0)
                        }
                    }
                }
                let own = declared.parameters + declared.variables + declared.inputs
                if !own.isEmpty {
                    section("This script: s") {
                        ForEach(own, id: \.self) { name in
                            let help = declared.parameters.contains(name) ? "Parameter"
                                : declared.inputs.contains(name) ? "Input from another slot" : "Value in this script"
                            chip("s." + name, color: codeColors.plain, help: help) { insert("s." + name, 0) }
                        }
                    }
                }
                ForEach(slots, id: \.name) { slot in
                    let info = titles[slot.name]
                    section(info.map { "\($0.title) · slot \($0.key)" } ?? slot.name, color: info?.color) {
                        ForEach(slot.values, id: \.name) { value in
                            chip(value.name, color: codeColors.scriptColor(ScriptTokenKind.reference),
                                 help: "\(slot.name).\(value.name): \(value.label). Read it with input(\"name\", \"\(slot.name).\(value.name)\"); add [t-1] for the step before.") {
                                insert("\(slot.name).\(value.name)", 0)
                            }
                        }
                        ForEach(slot.events, id: \.self) { event in
                            chip(event, color: codeColors.scriptColor(ScriptTokenKind.keyword),
                                 help: "An event \(slot.name) sends. Listen with on(\"\(slot.name).\(event)\", …)") {
                                insert("\(slot.name).\(event)", 0)
                            }
                        }
                    }
                }
            }
            .padding(.trailing, 6)
        }
        .accessibilityLabel("Insert")
    }

    private func section<Content: View>(_ title: String, color: Color? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let color { Circle().fill(color).frame(width: 7, height: 7) }
                Text(title).futureFont(11).foregroundStyle(Theme.secondary)
            }
            FlowLayout(spacing: 4) { content() }
        }
    }

    private func chip(_ label: String, color: NSColor, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .futureFont(11.5, design: .monospaced)
                .foregroundStyle(Color(nsColor: color))
                .padding(.horizontal, 7)
                .scaledFrame(height: 22)
                .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel("Insert \(label)")
    }
}

/// Lays its children out in rows, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
/// The Formula tab for a slot whose model is a simulation module built into the app: there's no
/// text to edit, so it says what the module is and where its values are (docs/UI.md, 5.7).
struct ModuleNote: View {
    let slot: ScenarioStore.SlotInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(Color(slot.color)).frame(width: 10, height: 10)
                Text(slot.title).futureFont(14, weight: .semibold).lineLimit(1)
                Text(slot.summary).futureFont(11).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Text(slot.isPlugin
                 ? "\(slot.model) is a WebAssembly plug-in, built outside the app, so it has no formula to edit."
                 : "\(slot.model) is a simulation built into the app in Swift, so it has no formula to edit.")
                .futureFont(12)
            Text("Its values are in the Slot tab, and events change it as they do any slot. "
                 + "To write a model of your own instead, choose Change model… and a blank formula or script.")
                .futureFont(12)
                .foregroundStyle(Theme.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#endif
