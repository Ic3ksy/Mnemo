import SwiftUI
import AppKit

/// Small regex-based highlighter: one alternation per language so comments, strings, numbers and
/// identifiers are tokenised in a single left-to-right pass (a `//` inside a string stays a string).
enum SyntaxHighlighter {
    enum Token {
        case comment, string, number, keyword, type

        var color: NSColor {
            switch self {
            case .comment: .systemGray
            case .string: .systemRed
            case .number: .systemOrange
            case .keyword: .systemPink
            case .type: .systemTeal
            }
        }
    }

    static let textColor = NSColor.labelColor

    static func font(size: CGFloat) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static func tokens(in code: String, language: CodeLanguage) -> [(range: NSRange, token: Token)] {
        guard language != .plain, let regex = regex(for: language) else { return [] }
        let source = code as NSString
        let keywords = language.keywords
        var result: [(NSRange, Token)] = []
        regex.enumerateMatches(in: code, range: NSRange(location: 0, length: source.length)) { match, _, _ in
            guard let match else { return }
            if match.range(at: 1).location != NSNotFound {
                result.append((match.range, .comment))
            } else if match.range(at: 2).location != NSNotFound {
                result.append((match.range, .string))
            } else if match.range(at: 3).location != NSNotFound {
                result.append((match.range, .number))
            } else if language.isMarkup {
                result.append((match.range, .keyword))
            } else {
                let word = source.substring(with: match.range)
                if keywords.contains(language.keywordsAreCaseInsensitive ? word.lowercased() : word) {
                    result.append((match.range, .keyword))
                } else if !language.keywordsAreCaseInsensitive, word.first?.isUppercase == true,
                          word.contains(where: \.isLowercase) {
                    result.append((match.range, .type))
                }
            }
        }
        return result
    }

    /// Restyles `storage` in place. Works on NSTextStorage, so editors keep their selection.
    static func apply(to storage: NSMutableAttributedString, language: CodeLanguage, fontSize: CGFloat = 13) {
        let full = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes([.font: font(size: fontSize), .foregroundColor: textColor], range: full)
        for (range, token) in tokens(in: storage.string, language: language) {
            storage.addAttribute(.foregroundColor, value: token.color, range: range)
        }
        storage.endEditing()
    }

    static func attributed(_ code: String, language: CodeLanguage, fontSize: CGFloat = 13) -> AttributedString {
        let storage = NSMutableAttributedString(string: code)
        apply(to: storage, language: language, fontSize: fontSize)
        return AttributedString(storage)
    }

    // MARK: Patterns

    private static var cache: [CodeLanguage: NSRegularExpression] = [:]
    private static let lock = NSLock()

    private static func regex(for language: CodeLanguage) -> NSRegularExpression? {
        lock.lock(); defer { lock.unlock() }
        if let cached = cache[language] { return cached }

        let comment: String
        switch language.commentStyle {
        case .slash: comment = #"//[^\n]*|/\*[\s\S]*?\*/"#
        case .hash: comment = #"#[^\n]*"#
        case .slashAndHash: comment = #"//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/"#
        case .sql: comment = #"--[^\n]*|/\*[\s\S]*?\*/"#
        case .lua: comment = #"--\[\[[\s\S]*?\]\]|--[^\n]*"#
        case .powershell: comment = #"<#[\s\S]*?#>|#[^\n]*"#
        case .markup: comment = #"<!--[\s\S]*?-->"#
        case .none: comment = #"(?!)"#
        }

        var strings = [#""(?:\\.|[^"\\\n])*""#]
        switch language {
        case .python: strings = [#""""[\s\S]*?""""#, #"'''[\s\S]*?'''"#] + strings + [#"'(?:\\.|[^'\\\n])*'"#]
        case .rust: strings.append(#"'(?:\\.|[^'\\])'"#)
        case .javascript, .typescript, .go, .shell: strings += [#"'(?:\\.|[^'\\\n])*'"#, #"`(?:\\.|[^`\\])*`"#]
        // In Markdown only inline code is set apart; quotes are ordinary prose.
        case .markdown: strings = [#"```[\s\S]*?```|`[^`\n]+`"#]
        default: strings.append(#"'(?:\\.|[^'\\\n])*'"#)
        }

        var number = #"\b(?:0[xX][0-9A-Fa-f_]+|\d[\d_]*(?:\.\d+)?(?:[eE][+-]?\d+)?)\b"#
        let identifier: String
        switch language {
        case .html, .xml: identifier = #"</?[A-Za-z][\w:.-]*|[/?]?>"#
        case .markdown:
            // Headings, emphasis and list markers stand in for keywords.
            identifier = #"^#{1,6} [^\n]*|\*\*[^*\n]+\*\*|^\s*(?:[-*+]|\d+\.) "#
            number = #"(?!)"#
        default: identifier = #"[A-Za-z_][A-Za-z0-9_]*"#
        }
        let pattern = "(\(comment))|(\(strings.joined(separator: "|")))|(\(number))|(\(identifier))"

        let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        cache[language] = regex
        return regex
    }
}
