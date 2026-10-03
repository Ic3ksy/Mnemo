import Foundation

enum CodeLanguage: String, CaseIterable, Identifiable {
    case plain, swift, python, javascript, typescript, json, html, css, sql, shell, go, rust, java, kotlin, c, cpp, ruby, yaml

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plain: "Plain Text"
        case .javascript: "JavaScript"
        case .typescript: "TypeScript"
        case .json: "JSON"
        case .html: "HTML"
        case .css: "CSS"
        case .sql: "SQL"
        case .cpp: "C++"
        case .yaml: "YAML"
        default: rawValue.capitalized
        }
    }

    enum CommentStyle { case slash, hash, sql, html, none }

    var commentStyle: CommentStyle {
        switch self {
        case .python, .shell, .ruby, .yaml: .hash
        case .sql: .sql
        case .html: .html
        case .plain, .json: .none
        default: .slash
        }
    }

    var keywordsAreCaseInsensitive: Bool { self == .sql }

    var keywords: Set<String> {
        let list: String
        switch self {
        case .plain, .html, .css, .yaml:
            list = self == .yaml ? "true false null yes no" : ""
        case .swift:
            list = "actor any as associatedtype async await break case catch class continue default defer deinit do else enum extension fallthrough false fileprivate final for func guard if import in indirect init inout internal is lazy let mutating nil nonisolated open operator override private protocol public repeat rethrows return self Self some static struct subscript super switch throw throws true try typealias var weak where while"
        case .python:
            list = "and as assert async await break class continue def del elif else except False finally for from global if import in is lambda None nonlocal not or pass raise return self True try while with yield"
        case .javascript, .typescript:
            list = "abstract any as async await boolean break case catch class const continue debugger default delete do else enum export extends false finally for from function if implements import in instanceof interface let new null number of private protected public readonly return static string super switch this throw true try type typeof undefined var void while yield"
        case .json:
            list = "true false null"
        case .sql:
            list = "add all alter and as asc begin between by case commit constraint create database default delete desc distinct drop else end exists foreign from group having in index inner insert into is join key left like limit not null offset on or order outer primary references right rollback select set table then union unique update values view when where"
        case .shell:
            list = "case do done elif else esac export fi for function if in local return then until while"
        case .go:
            list = "break case chan const continue default defer else fallthrough false for func go goto if import interface map nil package range return select struct switch true type var"
        case .rust:
            list = "as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while"
        case .java, .kotlin:
            list = "abstract as boolean break byte case catch char class companion const continue data default do double else enum extends false final finally float for fun if implements import in int interface is long new null object override package private protected public return short static super switch this throw throws true try val var void when while"
        case .c, .cpp:
            list = "auto bool break case catch char class const constexpr continue default delete do double else enum extern false float for friend if include inline int long namespace new nullptr operator private protected public return short signed sizeof static struct switch template this throw true try typedef union unsigned using virtual void volatile while"
        case .ruby:
            list = "alias and begin break case class def do else elsif end ensure false for if in module next nil not or redo require rescue retry return self super then true unless until when while yield"
        }
        return Set(list.split(separator: " ").map(String.init))
    }
}

extension CodeLanguage {
    private static let signatures: [(CodeLanguage, Int, [String])] = [
        (.swift, 2, [#"\bfunc \w+\("#, #"\b(let|var) \w+\s*(:|=)"#, #"\bguard (let|var)\b"#, #"^import (SwiftUI|Foundation|UIKit|AppKit|Combine)\b"#, #"\) -> \w+"#, #"@(State|MainActor|Published|objc)\b"#]),
        (.python, 2, [#"^\s*def \w+\(.*\)\s*(->.*)?:"#, #"^(import \w+|from [\w.]+ import )"#, #"\bself\."#, #"^\s*(if|for|while|elif|with) .*:\s*$"#, #"\bprint\("#]),
        (.javascript, 2, [#"\b(const|let) \w+\s*="#, #"=>"#, #"\bfunction\b"#, #"console\.log\("#, #"\brequire\(|^import .* from ['"]"#, #"\bdocument\.|\bwindow\."#]),
        (.html, 2, [#"</\w+>"#, #"<(div|span|html|body|p|a|script|head|img|ul|li)\b"#, #"<!DOCTYPE html"#]),
        (.css, 2, [#"[.#]?[\w-]+\s*\{[^}]*:[^}]*;"#, #"\b(margin|padding|color|display|font-size)\s*:"#]),
        (.sql, 1, [#"(?i)\bselect\b[\s\S]+\bfrom\b"#, #"(?i)\b(insert into|update \w+ set|create table|delete from|alter table)\b"#]),
        (.shell, 2, [#"^#!/.*\b(ba|z)?sh\b"#, #"^\s*(sudo|cd|git|brew|npm|curl|echo|export|chmod|mkdir) "#, #" \| "#, #"\$\(|\$\{?\w+"#, #" && "#]),
        (.go, 2, [#"^package \w+"#, #"\bfunc (\(\w+ \*?\w+\) )?\w+\("#, #":="#, #"\bfmt\.\w+\("#]),
        (.rust, 2, [#"\bfn \w+"#, #"\blet mut\b"#, #"\bprintln!\("#, #"\bimpl\b"#, #"\buse \w+::"#]),
    ]

    /// Best-effort guess used to highlight copied code. Returns nil for prose.
    static func detect(_ text: String) -> CodeLanguage? {
        let sample = String(text.prefix(4000))
        let trimmed = sample.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 else { return nil }

        if let first = trimmed.first, "{[".contains(first), text.count < 200_000,
           (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil {
            return .json
        }

        var best: (language: CodeLanguage, hits: Int)?
        for (language, threshold, patterns) in signatures {
            let hits = patterns.filter { matches($0, in: sample) }.count
            if hits >= threshold, hits > (best?.hits ?? 0) {
                best = (language, hits)
            }
        }
        if let best { return best.language }

        // Generic C-family fallback: several lines ending in `;`, `{` or `}`.
        let lines = trimmed.split(whereSeparator: \.isNewline)
        let codeLines = lines.filter { line in
            guard let last = line.trimmingCharacters(in: .whitespaces).last else { return false }
            return ";{}".contains(last)
        }
        return lines.count >= 2 && codeLines.count * 2 >= lines.count ? .c : nil
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
