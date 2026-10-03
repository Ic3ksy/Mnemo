import Foundation
import Translation
import Vision

/// What Vision sees in an image, in words, so text search can find it.
struct ImageDescription {
    /// Scene labels, comma separated. Vision only produces them in English.
    var labels: String
    /// The same labels in the user's language, when they could be translated.
    var localizedLabels: String?
    /// Text recognised in the picture.
    var recognizedText: String

    /// Stored form: English labels on the first line (possibly empty), then localized labels, then the text.
    var text: String {
        ([labels] + [localizedLabels, recognizedText].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: "\n")
    }
}

enum ImageAnalyzer {
    static func describe(_ data: Data) -> ImageDescription? {
        guard let image = ImageCoding.cgImage(from: data) else { return nil }
        let classify = VNClassifyImageRequest()
        let recognize = VNRecognizeTextRequest()
        recognize.recognitionLevel = .accurate
        recognize.automaticallyDetectsLanguage = true
        do {
            try VNImageRequestHandler(cgImage: image).perform([classify, recognize])
        } catch {
            return nil
        }
        let labels = (classify.results ?? [])
            .filter { $0.confidence >= 0.25 }
            .prefix(8)
            .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
        let lines = (recognize.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return ImageDescription(labels: labels.joined(separator: ", "), recognizedText: lines.joined(separator: "\n"))
    }
}

/// Translates image labels into the user's language with the system's on-device translation.
enum LabelTranslator {
    static let sourceLanguageCode = "en"

    static var targetLanguage: Locale.Language {
        Locale.preferredLanguages.first.map(Locale.Language.init(identifier:)) ?? Locale.current.language
    }

    static var targetLanguageCode: String {
        targetLanguage.languageCode?.identifier ?? sourceLanguageCode
    }

    /// Nil when no translation is needed, or the language is not installed (System Settings › Language & Region
    /// › Translation Languages), or the system is too old.
    static func translate(_ labels: String) async -> String? {
        guard targetLanguageCode != sourceLanguageCode, !labels.isEmpty else { return nil }
        if #available(macOS 26.0, iOS 26.0, *) {
            // Translating the whole list at once gives the words context ("cloudy" next to "sky").
            let session = TranslationSession(installedSource: Locale.Language(identifier: sourceLanguageCode),
                                             target: targetLanguage)
            return try? await session.translate(labels).targetText
        }
        return nil
    }
}
