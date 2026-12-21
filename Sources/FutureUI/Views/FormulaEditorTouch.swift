#if os(iOS)
import SwiftUI
import UIKit
import FutureFormula
import FutureScript
import FutureKit

/// The formula editor on iOS (docs/UI.md, 9): a `UITextView` that colours the formula or script as
/// the Mac's does and underlines its mistakes. It has no completion list yet; the palette under it
/// puts names in at the caret.
struct FormulaEditor: View {
    let text: String
    var language: ModelKind = .formula
    let diagnosedText: String?
    let diagnoses: [FormulaDiagnosis]
    /// Kept for the same call as the Mac's editor; iOS doesn't offer completions yet.
    let completions: (String, Int) -> (range: NSRange, items: [FormulaCompletion])
    let insertRequest: FormulaInsertRequest?
    var onChange: (String) -> Void
    var onApply: () -> Void

    var body: some View {
        FormulaTouchArea(text: text, language: language, diagnoses: diagnosedText == text ? diagnoses : [],
                         insertRequest: insertRequest, onChange: onChange)
            .background(Theme.codeBackground, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink.opacity(0.10)))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel(language == .formula ? "Formula" : "\(language.title) script")
    }
}

private struct FormulaTouchArea: UIViewRepresentable {
    let text: String
    let language: ModelKind
    let diagnoses: [FormulaDiagnosis]
    let insertRequest: FormulaInsertRequest?
    var onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.spellCheckingType = .no
        view.keyboardType = .asciiCapable
        view.textContainerInset = UIEdgeInsets(top: 10, left: 6, bottom: 10, right: 6)
        view.delegate = context.coordinator
        view.text = text
        context.coordinator.parent = self
        context.coordinator.colors = FormulaColors(context.environment.futureStyle)
        context.coordinator.highlight(view, diagnoses: diagnoses)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        let colors = FormulaColors(context.environment.futureStyle)
        var needsHighlight = colors != coordinator.colors || language != coordinator.language || diagnoses != coordinator.drawn
        coordinator.colors = colors
        if view.text != text {
            // Revert, a fix or Apply changed it from outside.
            let selection = view.selectedRange
            view.text = text
            view.selectedRange = NSRange(location: min(selection.location, (text as NSString).length), length: 0)
            needsHighlight = true
        }
        if needsHighlight { coordinator.highlight(view, diagnoses: diagnoses) }
        if let request = insertRequest, request.id != coordinator.handledInsert {
            coordinator.handledInsert = request.id
            view.becomeFirstResponder()
            view.insertText(request.text)
            if request.caretBack > 0 {
                let location = view.selectedRange.location
                view.selectedRange = NSRange(location: max(0, location - request.caretBack), length: 0)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: FormulaTouchArea?
        var colors = FormulaColors.standard
        var language: ModelKind = .formula
        var drawn: [FormulaDiagnosis] = []
        var handledInsert: Int?

        func textViewDidChange(_ view: UITextView) {
            highlight(view, diagnoses: [])
            parent?.onChange(view.text)
        }

        /// Colours the text and underlines the mistakes, keeping the caret where it is.
        func highlight(_ view: UITextView, diagnoses: [FormulaDiagnosis]) {
            let language = parent?.language ?? .formula
            self.language = language
            drawn = diagnoses
            let storage = view.textStorage
            let full = NSRange(location: 0, length: storage.length)
            let selection = view.selectedRange
            storage.beginEditing()
            storage.setAttributes([.font: colors.font, .foregroundColor: colors.plain], range: full)
            switch language {
            case .script(let script):
                for token in ScriptHighlighter.tokens(in: storage.string, language: script) where NSMaxRange(token.range) <= storage.length {
                    storage.addAttribute(.foregroundColor, value: colors.scriptColor(token.kind), range: token.range)
                }
            default:
                for token in FormulaHighlighter.tokens(in: storage.string) where NSMaxRange(token.range) <= storage.length {
                    storage.addAttribute(.foregroundColor, value: colors.color(token.kind), range: token.range)
                }
            }
            for diagnosis in diagnoses {
                guard let range = diagnosis.range, range.length > 0, NSMaxRange(range) <= storage.length else { continue }
                let color = diagnosis.severity == .error ? colors.error : colors.warning
                storage.addAttributes([.underlineStyle: NSUnderlineStyle.thick.union(.patternDot).rawValue, .underlineColor: color], range: range)
            }
            storage.endEditing()
            view.typingAttributes = [.font: colors.font, .foregroundColor: colors.plain]
            view.selectedRange = selection
        }
    }
}
#endif
