import Foundation

enum CodeLanguage: String, CaseIterable, Identifiable {
    case plain, c, cpp, csharp, css, dart, dockerfile, go, html, java, javascript, json, kotlin, lua, markdown,
         objectivec, perl, php, powershell, python, r, ruby, rust, scala, shell, sql, swift, toml, typescript, xml, yaml

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plain: String(localized: "Plain Text")
        case .cpp: "C++"
        case .csharp: "C#"
        case .css: "CSS"
        case .html: "HTML"
        case .javascript: "JavaScript"
        case .json: "JSON"
        case .objectivec: "Objective-C"
        case .php: "PHP"
        case .powershell: "PowerShell"
        case .sql: "SQL"
        case .toml: "TOML"
        case .typescript: "TypeScript"
        case .xml: "XML"
        case .yaml: "YAML"
        default: rawValue.capitalized
        }
    }

    enum CommentStyle { case slash, hash, slashAndHash, sql, lua, powershell, markup, none }

    var commentStyle: CommentStyle {
        switch self {
        case .python, .shell, .ruby, .yaml, .perl, .r, .toml, .dockerfile: .hash
        case .php: .slashAndHash
        case .sql: .sql
        case .lua: .lua
        case .powershell: .powershell
        case .html, .xml, .markdown: .markup
        case .plain, .json: .none
        default: .slash
        }
    }

    var keywordsAreCaseInsensitive: Bool { self == .sql || self == .powershell }

    /// Markup languages are highlighted by structure (tags, headings) rather than by keywords.
    var isMarkup: Bool { self == .html || self == .xml || self == .markdown }

    var keywords: Set<String> {
        let list: String
        switch self {
        case .plain, .html, .xml, .markdown, .css:
            list = ""
        case .yaml, .toml, .json:
            list = "true false null yes no"
        case .swift:
            list = "actor any as associatedtype async await break case catch class continue default defer deinit do else enum extension fallthrough false fileprivate final for func guard if import in indirect init inout internal is lazy let mutating nil nonisolated open operator override private protocol public repeat rethrows return self Self some static struct subscript super switch throw throws true try typealias var weak where while"
        case .python:
            list = "and as assert async await break class continue def del elif else except False finally for from global if import in is lambda None nonlocal not or pass raise return self True try while with yield"
        case .javascript, .typescript:
            list = "abstract any as async await boolean break case catch class const continue debugger default delete do else enum export extends false finally for from function if implements import in instanceof interface let new null number of private protected public readonly return static string super switch this throw true try type typeof undefined var void while yield"
        case .sql:
            list = "add all alter and as asc begin between by case commit constraint create database default delete desc distinct drop else end exists foreign from group having in index inner insert into is join key left like limit not null offset on or order outer primary references right rollback select set table then union unique update values view when where"
        case .shell:
            list = "case do done elif else esac export fi for function if in local return then until while"
        case .go:
            list = "break case chan const continue default defer else fallthrough false for func go goto if import interface map nil package range return select struct switch true type var"
        case .rust:
            list = "as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while"
        case .java:
            list = "abstract assert boolean break byte case catch char class const continue default do double else enum extends false final finally float for if implements import instanceof int interface long native new null package private protected public record return short static super switch synchronized this throw throws transient true try var void volatile while"
        case .kotlin:
            list = "abstract as break by catch class companion const constructor continue data do else enum false final finally for fun if import in interface internal is lateinit null object open override package private protected public return sealed super suspend this throw true try typealias val var when while"
        case .scala:
            list = "abstract case catch class def do else enum extends false final finally for given if implicit import lazy match new null object override package private protected return sealed super this throw trait true try type using val var while with yield"
        case .c, .cpp, .objectivec:
            list = "auto bool break case catch char class const constexpr continue default delete do double else enum extern false float for friend id if include inline int long namespace new nil nullptr operator private protected public return self short signed sizeof static struct super switch template this throw true try typedef union unsigned using virtual void volatile while YES NO"
        case .csharp:
            list = "abstract as async await base bool break byte case catch char class const continue decimal default delegate do double else enum event false finally float for foreach get if in int interface internal is long namespace new null object out override private protected public readonly record ref return sealed set static string struct switch this throw true try using var virtual void while yield"
        case .dart:
            list = "abstract as assert async await break case catch class const continue default do dynamic else enum extends factory false final finally for get if implements import in is late library mixin new null required return set static super switch this throw true try typedef var void while with yield"
        case .ruby:
            list = "alias and begin break case class def do else elsif end ensure false for if in module next nil not or redo require rescue retry return self super then true unless until when while yield"
        case .php:
            list = "abstract and array as break case catch class clone const continue declare default do echo else elseif empty enum extends false final finally fn for foreach function global if implements include instanceof interface isset list match namespace new null or print private protected public readonly require return static switch this throw trait true try unset use var while yield"
        case .perl:
            list = "do else elsif for foreach if last local my next our package print redo require return sub unless until use while"
        case .lua:
            list = "and break do else elseif end false for function goto if in local nil not or repeat return then true until while"
        case .r:
            list = "break else FALSE for function if in Inf library NA NaN next NULL repeat require return TRUE while"
        case .powershell:
            list = "begin break catch class continue do else elseif end enum exit filter finally for foreach function if in param process return switch throw trap try until using while"
        case .dockerfile:
            list = "ADD ARG AS CMD COPY ENTRYPOINT ENV EXPOSE FROM HEALTHCHECK LABEL ONBUILD RUN SHELL STOPSIGNAL USER VOLUME WORKDIR"
        }
        return Set(list.split(separator: " ").map(String.init))
    }
}

// MARK: - Detection

extension CodeLanguage {
    /// Evidence for one language: any `decisive` pattern settles it; otherwise `threshold` of the
    /// `patterns` must match. The language with the most evidence wins, earlier entries on a tie.
    private struct Signature {
        let language: CodeLanguage
        var threshold = 2
        var decisive: [String] = []
        let patterns: [String]
        /// Formats that ordinary notes can resemble; only guessed for snippets, not for copied text.
        var looksLikeProse = false
    }

    private static let signatures: [Signature] = [
        Signature(language: .php, decisive: [#"<\?php\b"#, #"\$this->"#],
                  patterns: [#"\$\w+\s*=[^=]"#, #"->\w+\("#, #"\bfunction \w+\(.*\$\w"#, #"\becho\b"#, #"\bforeach \(\$"#, #"\w+::\w+\("#, #"=> ?\$|\$\w+\["#]),
        Signature(language: .swift,
                  patterns: [#"\bfunc \w+\("#, #"\b(let|var) \w+\s*(:|=)"#, #"\bguard (let|var)\b"#, #"^import (SwiftUI|Foundation|UIKit|AppKit|Combine)\b"#, #"\) -> \w+"#, #"@(State|MainActor|Published|objc)\b"#]),
        Signature(language: .python,
                  patterns: [#"^\s*def \w+\(.*\)\s*(->.*)?:"#, #"^(import \w+|from [\w.]+ import )"#, #"\bself\."#, #"^\s*(if|for|while|elif|with) .*:\s*$"#, #"\bprint\("#, #"^\s*class \w+.*:\s*$"#]),
        Signature(language: .typescript, threshold: 3,
                  patterns: [#":\s*(string|number|boolean|void|any)\b"#, #"\binterface \w+ \{"#, #"\btype \w+ ="#, #"\b(private|public|readonly) \w+:"#, #"\b(const|let) \w+\s*(:|=)"#, #"=>"#, #"\bexport \w+"#]),
        Signature(language: .javascript,
                  patterns: [#"\b(const|let) \w+\s*="#, #"=>"#, #"\bfunction\b"#, #"console\.log\("#, #"\brequire\(|^import .* from ['"]"#, #"\bdocument\.|\bwindow\."#]),
        Signature(language: .java, decisive: [#"System\.out\.print"#, #"^import java\."#],
                  patterns: [#"\bpublic (static )?(final )?(class|void|int|String)\b"#, #"\bnew \w+(<.*>)?\("#, #"@Override"#, #"\bString\[\] \w+"#, #"\bprivate \w+ \w+;"#]),
        Signature(language: .kotlin,
                  patterns: [#"\bfun \w+\("#, #"\bval \w+"#, #"\bvar \w+:"#, #"\bprintln\("#, #"\bdata class\b"#, #"\bwhen \("#]),
        Signature(language: .csharp, decisive: [#"^using System"#, #"Console\.Write"#],
                  patterns: [#"\bnamespace [\w.]+"#, #"\{ get; set; \}"#, #"\bpublic (static |async |override )?(void|class|int|string|Task)\b"#, #"\bvar \w+ = new "#, #"\bforeach \(var "#]),
        Signature(language: .objectivec, decisive: [#"@(interface|implementation|property)\b"#],
                  patterns: [#"#import [<"]"#, #"\[\w+ \w+[\]:]"#, #"\bNS\w+ \*"#, #"@""#]),
        Signature(language: .cpp, decisive: [#"#include <(iostream|vector|string|map|memory)>"#],
                  patterns: [#"\bstd::"#, #"\bcout <<"#, #"\btemplate\s*<"#, #"\bnamespace \w+"#, #"#include <"#]),
        Signature(language: .c,
                  patterns: [#"#include <\w+\.h>"#, #"\bprintf\("#, #"\bint main\("#, #"\b(malloc|free|sizeof)\("#, #"\bstruct \w+ \{"#]),
        Signature(language: .go,
                  patterns: [#"^package \w+"#, #"\bfunc (\(\w+ \*?\w+\) )?\w+\("#, #":="#, #"\bfmt\.\w+\("#]),
        Signature(language: .rust,
                  patterns: [#"\bfn \w+"#, #"\blet mut\b"#, #"\bprintln!\("#, #"\bimpl\b"#, #"\buse \w+::"#]),
        Signature(language: .dart, decisive: [#"import 'package:"#, #"\bWidget build\("#],
                  patterns: [#"\bvoid main\(\)"#, #"\bfinal \w+ ="#, #"\bextends Stateless|\bextends State"#, #"\bprint\('"#]),
        Signature(language: .scala,
                  patterns: [#"\bdef \w+(\(.*\))?(: ?\w+)? ?="#, #"\bval \w+"#, #"\bobject \w+"#, #"\bcase class\b"#, #"\bextends App\b"#]),
        Signature(language: .ruby,
                  patterns: [#"^\s*def \w+"#, #"^\s*end\s*$"#, #"\bputs\b"#, #"\brequire ['"]"#, #"\battr_(reader|writer|accessor)\b"#, #"\.each do \|"#, #"@\w+ ="#]),
        Signature(language: .perl, decisive: [#"^#!.*\bperl\b"#, #"\buse strict\b"#],
                  patterns: [#"\bmy [\$@%]\w+"#, #"=~"#, #"\bsub \w+ \{"#, #"\bprint \"|\$_\b"#]),
        Signature(language: .lua, threshold: 3,
                  patterns: [#"\blocal \w+\s*="#, #"\bfunction \w+[.:]?\w*\("#, #"^\s*end\s*$"#, #"\bthen\s*$"#, #"\.\."#, #"--"#, #"\bnil\b"#]),
        Signature(language: .r,
                  patterns: [#"<-"#, #"\blibrary\(\w+\)"#, #"\bfunction\(.*\)\s*\{"#, #"%>%"#, #"\bc\("#]),
        Signature(language: .powershell,
                  patterns: [#"\$\w+ = "#, #"\b(Get|Set|New|Remove|Write|Import)-\w+"#, #" -(eq|ne|like|match) "#, #"\bparam\("#, #"\$_\."#]),
        Signature(language: .sql, threshold: 1,
                  patterns: [#"(?i)\bselect\b[\s\S]+\bfrom\b"#, #"(?i)\b(insert into|update \w+ set|create table|delete from|alter table)\b"#]),
        Signature(language: .shell, decisive: [#"^#!/.*\b(ba|z)?sh\b"#],
                  patterns: [#"^\s*(sudo|cd|git|brew|npm|curl|echo|export|chmod|mkdir) "#, #" \| "#, #"\$\(|\$\{\w+"#, #" && "#, #"^\s*(if \[|fi$|done$)"#]),
        Signature(language: .dockerfile, decisive: [#"^FROM \S+"#],
                  patterns: [#"^(RUN|CMD|COPY|ENTRYPOINT|WORKDIR|EXPOSE|ENV) "#, #"^(RUN|CMD|COPY|ENTRYPOINT|WORKDIR|EXPOSE|ENV) .*\n(.*\n)*(RUN|CMD|COPY|ENTRYPOINT|WORKDIR|EXPOSE|ENV) "#]),
        Signature(language: .xml, decisive: [#"^\s*<\?xml\b"#],
                  patterns: [#"\bxmlns(:\w+)?="#, #"</\w+:\w+>"#]),
        Signature(language: .html,
                  patterns: [#"</\w+>"#, #"<(div|span|html|body|p|a|script|head|img|ul|li)\b"#, #"<!DOCTYPE html"#]),
        Signature(language: .css,
                  patterns: [#"[.#]?[\w-]+\s*\{[^}]*:[^}]*;"#, #"\b(margin|padding|color|display|font-size)\s*:"#]),
        Signature(language: .toml,
                  patterns: [#"^\[[\w.-]+\]\s*$"#, #"^[\w-]+ = "#]),
        Signature(language: .yaml, patterns: [#"^[\w-]+:\s*$"#, #"^\s+[\w-]+: \S"#, #"^\s*- [\w"']"#, #"^---\s*$"#], looksLikeProse: true),
        Signature(language: .markdown, patterns: [#"^#{1,6} \S"#, #"^\s*[-*] \S"#, #"\[[^\]]+\]\([^)]+\)"#, #"^```"#, #"\*\*\S"#], looksLikeProse: true),
    ]

    /// Best-effort guess of the language of `text`, or nil when it does not look like code.
    /// Formats that plain notes resemble (Markdown, YAML) are only considered when `includingProse` is set.
    static func detect(_ text: String, includingProse: Bool = false) -> CodeLanguage? {
        let sample = String(text.prefix(4000))
        let trimmed = sample.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 else { return nil }

        if let first = trimmed.first, "{[".contains(first), text.count < 200_000,
           (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil {
            return .json
        }

        var best: (language: CodeLanguage, score: Int)?
        for signature in signatures where includingProse || !signature.looksLikeProse {
            let hits = signature.patterns.filter { matches($0, in: sample) }.count
            let isDecisive = signature.decisive.contains { matches($0, in: sample) }
            guard isDecisive || hits >= signature.threshold else { continue }
            // A decisive pattern outweighs any amount of circumstantial evidence for another language.
            let score = hits + (isDecisive ? 100 : 0)
            if score > (best?.score ?? 0) {
                best = (signature.language, score)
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

    private static var patternCache: [String: NSRegularExpression] = [:]
    private static let patternLock = NSLock()

    private static func matches(_ pattern: String, in text: String) -> Bool {
        patternLock.lock()
        var regex = patternCache[pattern]
        if regex == nil {
            regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
            patternCache[pattern] = regex
        }
        patternLock.unlock()
        guard let regex else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
