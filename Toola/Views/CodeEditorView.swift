@preconcurrency import Runestone
import SwiftUI
import TreeSitterJavaScriptRunestone
import UIKit

struct CodeEditorView: UIViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme

    @Binding var text: String
    var fontSize: Double = 17

    func makeUIView(context: Context) -> TextView {
        let textView = TextView()
        textView.accessibilityIdentifier = "toola-code-editor"
        textView.editorDelegate = context.coordinator
        textView.showLineNumbers = true
        textView.lineSelectionDisplayType = .line
        textView.lineHeightMultiplier = 1.25
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 28, right: 12)
        textView.autocapitalizationType = .none
        textView.autocorrectionType = .no
        textView.smartDashesType = .no
        textView.smartQuotesType = .no
        textView.spellCheckingType = .no
        applyTheme(to: textView, style: editorStyle)
        textView.setState(TextViewState(text: text, theme: ToolaEditorTheme(style: editorStyle, fontSize: fontSize), language: .javaScript))
        context.coordinator.style = editorStyle
        context.coordinator.fontSize = fontSize
        return textView
    }

    func updateUIView(_ textView: TextView, context: Context) {
        context.coordinator.text = $text
        if context.coordinator.style != editorStyle || context.coordinator.fontSize != fontSize {
            applyTheme(to: textView, style: editorStyle)
            context.coordinator.style = editorStyle
            context.coordinator.fontSize = fontSize
        }
        if textView.text != text {
            textView.setState(TextViewState(text: text, theme: ToolaEditorTheme(style: editorStyle, fontSize: fontSize), language: .javaScript))
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    private var editorStyle: ToolaEditorTheme.Style {
        colorScheme == .dark ? .dark : .light
    }

    private func applyTheme(to textView: TextView, style: ToolaEditorTheme.Style) {
        let theme = ToolaEditorTheme(style: style, fontSize: fontSize)
        textView.theme = theme
        textView.backgroundColor = theme.editorBackgroundColor
        textView.keyboardAppearance = style == .dark ? .dark : .light
        textView.insertionPointColor = theme.accentColor
        textView.selectionBarColor = theme.accentColor
        textView.selectionHighlightColor = theme.accentColor.withAlphaComponent(0.24)
    }

    final class Coordinator: NSObject, TextViewDelegate {
        nonisolated(unsafe) var text: Binding<String>
        var style: ToolaEditorTheme.Style?
        var fontSize: Double?

        init(text: Binding<String>) {
            self.text = text
        }

        func textViewDidChange(_ textView: TextView) {
            let textBinding = text
            let updatedText = textView.text
            MainActor.assumeIsolated {
                textBinding.wrappedValue = updatedText
            }
        }
    }
}

final class ToolaEditorTheme: Theme {
    enum Style: Equatable {
        case light
        case dark
    }

    let style: Style
    let font: UIFont
    let lineNumberFont: UIFont

    init(style: Style, fontSize: Double = 17) {
        self.style = style
        let clamped = min(max(fontSize, 13), 24)
        font = .monospacedSystemFont(ofSize: clamped, weight: .regular)
        lineNumberFont = .monospacedSystemFont(ofSize: max(clamped - 2, 11), weight: .regular)
    }

    var editorBackgroundColor: UIColor {
        color(light: UIColor(red: 0.99, green: 0.99, blue: 1.0, alpha: 1.0),
              dark: UIColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1.0))
    }

    var accentColor: UIColor {
        color(light: .systemBlue, dark: UIColor(red: 0.36, green: 0.67, blue: 1.0, alpha: 1.0))
    }

    var textColor: UIColor {
        color(light: UIColor(red: 0.14, green: 0.15, blue: 0.17, alpha: 1.0),
              dark: UIColor(red: 0.89, green: 0.91, blue: 0.94, alpha: 1.0))
    }

    var gutterBackgroundColor: UIColor {
        color(light: UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1.0),
              dark: UIColor(red: 0.08, green: 0.09, blue: 0.10, alpha: 1.0))
    }

    var gutterHairlineColor: UIColor {
        color(light: UIColor(red: 0.84, green: 0.86, blue: 0.90, alpha: 1.0),
              dark: UIColor(red: 0.19, green: 0.21, blue: 0.24, alpha: 1.0))
    }

    var lineNumberColor: UIColor {
        color(light: UIColor(red: 0.48, green: 0.51, blue: 0.56, alpha: 1.0),
              dark: UIColor(red: 0.48, green: 0.54, blue: 0.62, alpha: 1.0))
    }

    var selectedLineBackgroundColor: UIColor {
        color(light: UIColor(red: 0.89, green: 0.94, blue: 1.0, alpha: 1.0),
              dark: UIColor(red: 0.12, green: 0.16, blue: 0.20, alpha: 1.0))
    }

    var selectedLinesLineNumberColor: UIColor {
        color(light: .systemBlue, dark: UIColor(red: 0.65, green: 0.81, blue: 1.0, alpha: 1.0))
    }

    var selectedLinesGutterBackgroundColor: UIColor {
        selectedLineBackgroundColor
    }

    var invisibleCharactersColor: UIColor {
        color(light: UIColor(red: 0.70, green: 0.73, blue: 0.78, alpha: 1.0),
              dark: UIColor(red: 0.33, green: 0.38, blue: 0.44, alpha: 1.0))
    }

    var pageGuideHairlineColor: UIColor {
        gutterHairlineColor
    }

    var pageGuideBackgroundColor: UIColor {
        .clear
    }

    var markedTextBackgroundColor: UIColor {
        color(light: UIColor.systemYellow.withAlphaComponent(0.25),
              dark: UIColor.systemYellow.withAlphaComponent(0.18))
    }

    func textColor(for highlightName: String) -> UIColor? {
        switch highlightName {
        case "keyword", "operator":
            return color(light: UIColor(red: 0.36, green: 0.18, blue: 0.78, alpha: 1.0),
                         dark: UIColor(red: 0.78, green: 0.59, blue: 1.0, alpha: 1.0))
        case "string":
            return color(light: UIColor(red: 0.79, green: 0.16, blue: 0.15, alpha: 1.0),
                         dark: UIColor(red: 1.00, green: 0.58, blue: 0.50, alpha: 1.0))
        case "number", "constant", "constant.builtin":
            return color(light: UIColor(red: 0.63, green: 0.29, blue: 0.00, alpha: 1.0),
                         dark: UIColor(red: 0.99, green: 0.72, blue: 0.41, alpha: 1.0))
        case "function", "function.call", "method", "method.call":
            return color(light: UIColor(red: 0.00, green: 0.39, blue: 0.54, alpha: 1.0),
                         dark: UIColor(red: 0.43, green: 0.86, blue: 0.91, alpha: 1.0))
        case "property", "field":
            return color(light: UIColor(red: 0.00, green: 0.44, blue: 0.49, alpha: 1.0),
                         dark: UIColor(red: 0.47, green: 0.82, blue: 0.76, alpha: 1.0))
        case "comment":
            return color(light: UIColor(red: 0.34, green: 0.47, blue: 0.35, alpha: 1.0),
                         dark: UIColor(red: 0.56, green: 0.67, blue: 0.53, alpha: 1.0))
        case "type", "constructor":
            return color(light: UIColor(red: 0.46, green: 0.33, blue: 0.00, alpha: 1.0),
                         dark: UIColor(red: 0.93, green: 0.79, blue: 0.45, alpha: 1.0))
        case "punctuation":
            return color(light: UIColor(red: 0.30, green: 0.33, blue: 0.37, alpha: 1.0),
                         dark: UIColor(red: 0.72, green: 0.76, blue: 0.82, alpha: 1.0))
        case "variable.builtin":
            return color(light: UIColor(red: 0.06, green: 0.38, blue: 0.79, alpha: 1.0),
                         dark: UIColor(red: 0.56, green: 0.76, blue: 1.0, alpha: 1.0))
        default:
            return nil
        }
    }

    func fontTraits(for highlightName: String) -> FontTraits {
        highlightName == "keyword" ? .bold : []
    }

    private func color(light: UIColor, dark: UIColor) -> UIColor {
        style == .dark ? dark : light
    }
}
