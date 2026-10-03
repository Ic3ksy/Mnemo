import Foundation

/// BERT (cased, multilingual) tokenizer: basic splitting on whitespace, punctuation and CJK characters,
/// then greedy longest-match WordPiece. Mirrors Hugging Face's `BertTokenizer` with `do_lower_case=False`.
struct WordPieceTokenizer {
    private let vocabulary: [String: Int32]
    private let unknown: Int32
    private let classification: Int32
    private let separator: Int32
    private let padding: Int32
    private static let maxWordLength = 100

    init?(vocabularyURL: URL) {
        guard let contents = try? String(contentsOf: vocabularyURL, encoding: .utf8) else { return nil }
        var vocabulary = [String: Int32]()
        var index: Int32 = 0
        // Split on "\n" only: some vocabulary entries are themselves exotic line separators.
        for line in contents.split(separator: "\n", omittingEmptySubsequences: false) {
            vocabulary[String(line)] = index
            index += 1
        }
        guard let unknown = vocabulary["[UNK]"], let classification = vocabulary["[CLS]"],
              let separator = vocabulary["[SEP]"], let padding = vocabulary["[PAD]"] else { return nil }
        self.vocabulary = vocabulary
        self.unknown = unknown
        self.classification = classification
        self.separator = separator
        self.padding = padding
    }

    /// Token ids padded to `length`, with the matching attention mask.
    func encode(_ text: String, length: Int) -> (ids: [Int32], mask: [Int32]) {
        var ids = [classification]
        for word in Self.basicTokens(text) {
            ids.append(contentsOf: wordPieces(word))
            if ids.count >= length - 1 { break }
        }
        ids = Array(ids.prefix(length - 1)) + [separator]
        let mask = [Int32](repeating: 1, count: ids.count) + [Int32](repeating: 0, count: length - ids.count)
        ids += [Int32](repeating: padding, count: length - ids.count)
        return (ids, mask)
    }

    private func wordPieces(_ word: [Unicode.Scalar]) -> [Int32] {
        guard word.count <= Self.maxWordLength else { return [unknown] }
        var pieces = [Int32]()
        var start = 0
        while start < word.count {
            var end = word.count
            var match: Int32?
            while end > start {
                var piece = String.UnicodeScalarView()
                piece.append(contentsOf: word[start..<end])
                let candidate = (start > 0 ? "##" : "") + String(piece)
                if let id = vocabulary[candidate] {
                    match = id
                    break
                }
                end -= 1
            }
            guard let match else { return [unknown] }
            pieces.append(match)
            start = end
        }
        return pieces
    }

    static func basicTokens(_ text: String) -> [[Unicode.Scalar]] {
        var tokens = [[Unicode.Scalar]]()
        var current = [Unicode.Scalar]()
        func flush() {
            if !current.isEmpty { tokens.append(current) }
            current.removeAll(keepingCapacity: true)
        }
        for scalar in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            if isWhitespace(scalar) {
                flush()
            } else if scalar.value == 0 || scalar.value == 0xFFFD || isControl(scalar) {
                continue
            } else if isPunctuation(scalar) || isCJK(scalar) {
                flush()
                tokens.append([scalar])
            } else {
                current.append(scalar)
            }
        }
        flush()
        return tokens
    }

    private static func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case " ", "\t", "\n", "\r": true
        default: scalar.properties.generalCategory == .spaceSeparator
        }
    }

    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .unassigned, .privateUse, .surrogate: true
        default: false
        }
    }

    private static func isPunctuation(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 33...47, 58...64, 91...96, 123...126: return true
        default: break
        }
        switch scalar.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation: return true
        default: return false
        }
    }

    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x20000...0x2A6DF, 0x2A700...0x2B73F, 0x2B740...0x2B81F,
             0x2B820...0x2CEAF, 0xF900...0xFAFF, 0x2F800...0x2FA1F: true
        default: false
        }
    }
}
