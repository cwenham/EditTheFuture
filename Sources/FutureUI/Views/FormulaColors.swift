import SwiftUI
import FutureFormula
import FutureScript
#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
#else
import UIKit
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
#endif

extension Color {
    /// A colour from AppKit or UIKit.
    init(platform color: PlatformColor) {
        #if os(macOS)
        self.init(nsColor: color)
        #else
        self.init(uiColor: color)
        #endif
    }
}

/// The formula editor's colours, from the style (`FutureStyle.Code`), as AppKit and UIKit draw them.
struct FormulaColors: Equatable {
    /// The style's font scale, for the editor's text and line numbers.
    let scale: CGFloat
    let background: PlatformColor
    let plain: PlatformColor
    let lineNumber: PlatformColor
    let error: PlatformColor
    let errorText: PlatformColor
    let warning: PlatformColor
    let code: FutureStyle.Code

    init(_ code: FutureStyle.Code, scale: CGFloat = 1) {
        self.code = code
        self.scale = scale.isFinite && scale > 0 ? scale : 1
        background = PlatformColor(code.background)
        plain = PlatformColor(code.text)
        lineNumber = PlatformColor(code.lineNumber)
        error = PlatformColor(code.error)
        errorText = PlatformColor(code.errorLineNumber)
        warning = PlatformColor(code.warning)
    }

    static let standard = FormulaColors(FutureStyle.standard.colors.code)

    init(_ style: FutureStyle) {
        self.init(style.colors.code, scale: style.fonts.scale)
    }

    static func == (a: FormulaColors, b: FormulaColors) -> Bool { a.code == b.code && a.scale == b.scale }

    /// The formula's text, monospaced.
    var font: PlatformFont { PlatformFont.monospacedSystemFont(ofSize: 12.5 * scale, weight: .regular) }
    var lineNumberFont: PlatformFont { PlatformFont.monospacedDigitSystemFont(ofSize: 11 * scale, weight: .regular) }

    func color(_ kind: FormulaTokenKind) -> PlatformColor {
        switch kind {
        case .keyword: return PlatformColor(code.keyword)
        case .number: return PlatformColor(code.number)
        case .string: return PlatformColor(code.string)
        case .comment: return PlatformColor(code.comment)
        case .builtin: return PlatformColor(code.builtin)
        case .function: return plain
        case .reference, .eventField: return PlatformColor(code.reference)
        case .lag: return PlatformColor(code.lag)
        case .name: return plain
        case .symbol: return PlatformColor(code.symbol)
        }
    }

    /// Scripts use the formula colours: the API like built-ins, the language's own functions like functions.
    func scriptColor(_ kind: ScriptTokenKind) -> PlatformColor {
        switch kind {
        case .keyword: return color(FormulaTokenKind.keyword)
        case .number: return color(FormulaTokenKind.number)
        case .string: return color(FormulaTokenKind.string)
        case .comment: return color(FormulaTokenKind.comment)
        case .api: return color(FormulaTokenKind.builtin)
        case .library: return PlatformColor(code.library)
        case .reference, .field: return color(FormulaTokenKind.reference)
        case .name: return plain
        case .symbol: return color(FormulaTokenKind.symbol)
        }
    }
}

/// Text the insert palette asks to put at the caret. A new `id` asks again.
struct FormulaInsertRequest: Equatable {
    let id: Int
    let text: String
    /// How far back from the end of `text` the caret goes: 1 puts it inside "min()".
    let caretBack: Int
}
