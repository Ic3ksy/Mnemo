import SwiftUI

#if os(macOS)
import AppKit

/// Monospaced text view with live syntax highlighting.
struct CodeTextView: NSViewRepresentable {
    @Binding var text: String
    var language: CodeLanguage
    var isEditable = true

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        let textView = scrollView.documentView as! NSTextView
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.textContainerInset = NSSize(width: 8, height: 10)
        textView.drawsBackground = false
        scrollView.drawsBackground = false
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        context.coordinator.parent = self
        textView.isEditable = isEditable
        let textChanged = textView.string != text
        if textChanged { textView.string = text }
        if textChanged || context.coordinator.highlightedLanguage != language {
            context.coordinator.highlight(textView)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeTextView
        var highlightedLanguage: CodeLanguage?

        init(_ parent: CodeTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            highlight(textView)
        }

        func highlight(_ textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            SyntaxHighlighter.apply(to: storage, language: parent.language)
            textView.typingAttributes = [.font: SyntaxHighlighter.font(size: 13), .foregroundColor: SyntaxHighlighter.textColor]
            highlightedLanguage = parent.language
        }
    }
}
#else
import UIKit

/// Monospaced text view with live syntax highlighting.
struct CodeTextView: UIViewRepresentable {
    @Binding var text: String
    var language: CodeLanguage
    var isEditable = true

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.autocapitalizationType = .none
        textView.autocorrectionType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self
        textView.isEditable = isEditable
        let textChanged = textView.text != text
        if textChanged { textView.text = text }
        if textChanged || context.coordinator.highlightedLanguage != language {
            context.coordinator.highlight(textView)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CodeTextView
        var highlightedLanguage: CodeLanguage?

        init(_ parent: CodeTextView) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            highlight(textView)
        }

        func highlight(_ textView: UITextView) {
            SyntaxHighlighter.apply(to: textView.textStorage, language: parent.language, fontSize: 15)
            textView.typingAttributes = [.font: SyntaxHighlighter.font(size: 15), .foregroundColor: SyntaxHighlighter.textColor]
            highlightedLanguage = parent.language
        }
    }
}
#endif
