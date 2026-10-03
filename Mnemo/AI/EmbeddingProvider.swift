import Foundation
import NaturalLanguage

/// A unit vector together with the space it belongs to. Vectors are only comparable within one space.
struct Embedding {
    let space: String
    let vector: [Float]
    /// For query embeddings: the lowest cosine similarity worth showing in this space.
    var floor: Float = 0.3

    var data: Data { vector.withUnsafeBufferPointer { Data(buffer: $0) } }

    static func vector(from data: Data) -> [Float] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}

/// On-device embedding model. Everything runs locally; nothing leaves the device.
protocol EmbeddingProvider: AnyObject, Sendable {
    /// Prefixes of the spaces this provider produces; items indexed by another provider are re-embedded.
    var spacePrefixes: [String] { get }
    /// Space image embeddings live in, or nil when the provider only understands text.
    var imageSpace: String? { get }
    /// Embeds stored text in the single space that suits it best.
    func embedDocument(_ text: String) -> Embedding?
    /// Embeds image content directly. Nil when the provider only understands text.
    func embedImage(_ data: Data) -> Embedding?
    /// Embeds a query in every space documents may live in.
    func embedQuery(_ text: String) -> [Embedding]
}

extension EmbeddingProvider {
    var imageSpace: String? { nil }
    func embedImage(_ data: Data) -> Embedding? { nil }
}

enum EmbeddingProviders {
    /// Adds image search through CLIP when its models are bundled.
    static func makeDefault() -> EmbeddingProvider {
        let text = AppleSentenceEmbeddingProvider()
        return CLIPEncoder().map { HybridEmbeddingProvider(text: text, clip: $0) } ?? text
    }
}

/// Text is compared with the system sentence embeddings and images with CLIP. CLIP's text tower is only
/// used for queries: it ranks pictures well but is a poor judge of text-to-text similarity.
final class HybridEmbeddingProvider: EmbeddingProvider {
    static let imageSpace = "mclip-v1/image"
    var imageSpace: String? { Self.imageSpace }
    /// Text-to-image similarities are low in absolute terms; below this they are noise.
    static let imageFloor: Float = 0.24

    private let text: AppleSentenceEmbeddingProvider
    private let clip: CLIPEncoder

    var spacePrefixes: [String] { text.spacePrefixes + [Self.imageSpace] }

    init(text: AppleSentenceEmbeddingProvider, clip: CLIPEncoder) {
        self.text = text
        self.clip = clip
    }

    func embedDocument(_ text: String) -> Embedding? {
        self.text.embedDocument(text)
    }

    func embedImage(_ data: Data) -> Embedding? {
        clip.embedImage(data).map { Embedding(space: Self.imageSpace, vector: $0) }
    }

    func embedQuery(_ text: String) -> [Embedding] {
        var embeddings = self.text.embedQuery(text)
        if let vector = clip.embedText(text) {
            embeddings.append(Embedding(space: Self.imageSpace, vector: vector, floor: Self.imageFloor))
        }
        return embeddings
    }
}

/// Sentence embeddings that ship with the OS: nothing to bundle.
/// Each language has its own model and vector space, so documents are embedded in their dominant language.
final class AppleSentenceEmbeddingProvider: EmbeddingProvider, @unchecked Sendable {
    private static let candidates: [NLLanguage] = [.english, .french, .german, .spanish, .italian, .portuguese]
    private static let maxCharacters = 1000

    private static let spacePrefix = "nl-sentence-"
    var spacePrefixes: [String] { [Self.spacePrefix] }
    // All mutable state below is guarded by `lock`.
    private let lock = NSLock()
    private var models: [NLLanguage: NLEmbedding] = [:]
    private lazy var languages: [NLLanguage] = Self.candidates.filter { NLEmbedding.sentenceEmbedding(for: $0) != nil }

    func embedDocument(_ text: String) -> Embedding? {
        lock.lock(); defer { lock.unlock() }
        guard !languages.isEmpty else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = languages
        recognizer.processString(String(text.prefix(Self.maxCharacters)))
        return embed(text, language: recognizer.dominantLanguage ?? languages[0])
    }

    func embedQuery(_ text: String) -> [Embedding] {
        lock.lock(); defer { lock.unlock() }
        // Comparing a query in a language it is not written in only adds noise, so stick to the likely ones.
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = languages
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        let likely = hypotheses.filter { $0.value >= 0.2 }.keys
        return (likely.isEmpty ? languages : Array(likely)).compactMap { embed(text, language: $0) }
    }

    private func embed(_ text: String, language: NLLanguage) -> Embedding? {
        let input = String(text.prefix(Self.maxCharacters)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, let model = model(for: language), let raw = model.vector(for: input) else { return nil }
        let norm = raw.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard norm > 0 else { return nil }
        let revision = NLEmbedding.currentSentenceEmbeddingRevision(for: language)
        return Embedding(space: "\(Self.spacePrefix)\(language.rawValue)-r\(revision)", vector: raw.map { Float($0 / norm) })
    }

    private func model(for language: NLLanguage) -> NLEmbedding? {
        if let model = models[language] { return model }
        let model = NLEmbedding.sentenceEmbedding(for: language)
        models[language] = model
        return model
    }
}
