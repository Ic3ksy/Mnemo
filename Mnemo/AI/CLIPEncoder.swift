import CoreML
import Foundation
import Vision

/// Multilingual CLIP running on-device with Core ML: text in ~50 languages is mapped into the same vector
/// space as images, so a query in any language can find a picture. Models are built by Tools/convert_clip.py.
final class CLIPEncoder: @unchecked Sendable {
    static let sequenceLength = 128

    private let textModelURL: URL
    private let imageModelURL: URL
    private let tokenizer: WordPieceTokenizer

    // Models are loaded on first use; everything below is guarded by `lock`.
    private let lock = NSLock()
    private var textModel: MLModel?
    private var imageModel: MLModel?

    /// Returns nil when the models are not in the bundle.
    convenience init?(bundle: Bundle = .main) {
        guard let text = bundle.url(forResource: "MnemoTextEncoder", withExtension: "mlmodelc"),
              let image = bundle.url(forResource: "MnemoImageEncoder", withExtension: "mlmodelc"),
              let vocabulary = bundle.url(forResource: "clip-vocab", withExtension: "txt") else { return nil }
        self.init(textModelURL: text, imageModelURL: image, vocabularyURL: vocabulary)
    }

    init?(textModelURL: URL, imageModelURL: URL, vocabularyURL: URL) {
        guard let tokenizer = WordPieceTokenizer(vocabularyURL: vocabularyURL) else { return nil }
        self.textModelURL = textModelURL
        self.imageModelURL = imageModelURL
        self.tokenizer = tokenizer
    }

    func embedImage(_ data: Data) -> [Float]? {
        lock.lock(); defer { lock.unlock() }
        guard let image = ImageCoding.cgImage(from: data), let model = loadImageModel(),
              let constraint = model.modelDescription.inputDescriptionsByName["image"]?.imageConstraint,
              let input = try? MLFeatureValue(cgImage: image, constraint: constraint, options: [
                  .cropAndScale: VNImageCropAndScaleOption.centerCrop.rawValue,
              ]),
              let features = try? MLDictionaryFeatureProvider(dictionary: ["image": input]) else { return nil }
        return Self.embedding(from: try? model.prediction(from: features))
    }

    func embedText(_ text: String) -> [Float]? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let (ids, mask) = tokenizer.encode(text, length: Self.sequenceLength)
        lock.lock(); defer { lock.unlock() }
        guard let model = loadTextModel(),
              let features = try? MLDictionaryFeatureProvider(dictionary: [
                  "input_ids": MLShapedArray<Int32>(scalars: ids, shape: [1, ids.count]),
                  "attention_mask": MLShapedArray<Int32>(scalars: mask, shape: [1, mask.count]),
              ].mapValues { MLFeatureValue(shapedArray: $0) }) else { return nil }
        return Self.embedding(from: try? model.prediction(from: features))
    }

    private func loadTextModel() -> MLModel? {
        if textModel == nil { textModel = try? MLModel(contentsOf: textModelURL) }
        return textModel
    }

    private func loadImageModel() -> MLModel? {
        if imageModel == nil { imageModel = try? MLModel(contentsOf: imageModelURL) }
        return imageModel
    }

    private static func embedding(from output: MLFeatureProvider?) -> [Float]? {
        // The model emits Float16; convert rather than reinterpret.
        guard let array = output?.featureValue(for: "embedding")?.multiArrayValue else { return nil }
        let vector = MLShapedArray<Float>(converting: array).scalars
        let norm = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard norm > 0 else { return nil }
        return vector.map { $0 / norm }
    }
}
