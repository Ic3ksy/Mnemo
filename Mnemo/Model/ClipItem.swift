import CoreData

enum ClipKind: String, CaseIterable {
    case text, link, image, snippet
    /// One or more files copied together in the Finder; `text` holds their paths, one per line.
    case files
    /// Songs copied from the Music app; `text` holds the plain text Music provides, `title` the song name.
    case audio
}

/// One clipboard entry or saved snippet. Snippets and pinned items are never purged.
@objc(ClipItem)
final class ClipItem: NSManagedObject {
    @NSManaged var id: UUID?
    @NSManaged var createdAt: Date?
    @NSManaged var kindRaw: String?
    @NSManaged var title: String?
    @NSManaged var text: String?
    @NSManaged var imageData: Data?
    @NSManaged var thumbnailData: Data?
    @NSManaged var language: String?
    @NSManaged var sourceApp: String?
    /// Bundle identifier of the app the content was copied from, used to show its icon.
    @NSManaged var sourceBundleID: String?
    @NSManaged var isPinned: Bool
    @NSManaged var contentHash: String?
    /// Vision labels + OCR text for images, so they are searchable like text.
    @NSManaged var analysisText: String?
    /// Language the image labels in `analysisText` were translated to ("en" when not translated).
    @NSManaged var analysisLanguage: String?
    @NSManaged var embedding: Data?
    /// Identifier of the vector space `embedding` lives in (model + language + revision).
    @NSManaged var embeddingSpace: String?
    /// Property list `[Data]` of security-scoped bookmarks, one per copied file (see `filePaths`).
    @NSManaged var fileBookmarks: Data?
    /// Property list `[String: Data]`: app-specific pasteboard data written back alongside the text on copy.
    @NSManaged var pasteboardExtrasData: Data?

    static let entityName = "ClipItem"

    static func request() -> NSFetchRequest<ClipItem> {
        NSFetchRequest<ClipItem>(entityName: entityName)
    }

    /// Pinned items first, then most recent first.
    static let listOrder = [NSSortDescriptor(key: "isPinned", ascending: false),
                            NSSortDescriptor(key: "createdAt", ascending: false)]

    var kind: ClipKind {
        get { ClipKind(rawValue: kindRaw ?? "") ?? .text }
        set { kindRaw = newValue.rawValue }
    }

    private static let automaticPrefix = "auto:"

    /// Setting a language pins it; see `isLanguageAutomatic` for snippets that follow their content.
    var codeLanguage: CodeLanguage? {
        get {
            guard let language else { return nil }
            let name = language.hasPrefix(Self.automaticPrefix) ? String(language.dropFirst(Self.automaticPrefix.count)) : language
            return CodeLanguage(rawValue: name)
        }
        set { language = newValue?.rawValue }
    }

    /// Whether the language is guessed from the text rather than chosen. Stored in `language` as "auto:<guess>".
    var isLanguageAutomatic: Bool {
        language?.hasPrefix(Self.automaticPrefix) == true
    }

    /// Switches the item to automatic detection, or refreshes the guess after its text changed.
    func detectLanguage() {
        let guess = CodeLanguage.detect(text ?? "", includingProse: true) ?? .plain
        let value = Self.automaticPrefix + guess.rawValue
        if language != value { language = value }
    }

    var pasteboardExtras: [String: Data] {
        get {
            pasteboardExtrasData.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Data] } ?? [:]
        }
        set {
            pasteboardExtrasData = newValue.isEmpty ? nil
                : try? PropertyListSerialization.data(fromPropertyList: newValue, format: .binary, options: 0)
        }
    }

    /// Paths of the files this entry stands for: a `files` group, or a picture copied as a file.
    var filePaths: [String] {
        guard kind == .files || (kind == .image && fileBookmarks != nil) else { return [] }
        return (text ?? "").split(separator: "\n").map(String.init)
    }

    var displayTitle: String {
        if let title, !title.isEmpty { return title }
        switch kind {
        case .image:
            return String(localized: "Image")
        default:
            let line = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                .split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return line.isEmpty ? String(localized: "Empty") : String(line.prefix(120))
        }
    }

    /// First few lines of text, for previews.
    var previewText: String {
        String((text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
    }

    /// Everything the keyword and semantic search should see for this item.
    var searchableText: String {
        [title, text, analysisText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension ClipItem {
    // Attributes are optional or defaulted so that new ones can be added by lightweight migration.
    /// Bump when the schema changes and describe the change in `makeModel(version:)`, so that
    /// `Persistence` can migrate stores written by earlier versions.
    static let modelVersion = 5

    static func makeModel(version: Int = modelVersion) -> NSManagedObjectModel {
        func attribute(_ name: String, _ type: NSAttributeType, default value: Any? = nil) -> NSAttributeDescription {
            let attribute = NSAttributeDescription()
            attribute.name = name
            attribute.attributeType = type
            attribute.isOptional = value == nil
            attribute.defaultValue = value
            return attribute
        }
        let imageData = attribute("imageData", .binaryDataAttributeType)
        imageData.allowsExternalBinaryDataStorage = true

        let entity = NSEntityDescription()
        entity.name = entityName
        entity.managedObjectClassName = NSStringFromClass(ClipItem.self)
        var properties = [
            attribute("id", .UUIDAttributeType),
            attribute("createdAt", .dateAttributeType),
            attribute("kindRaw", .stringAttributeType),
            attribute("title", .stringAttributeType),
            attribute("text", .stringAttributeType),
            imageData,
            attribute("thumbnailData", .binaryDataAttributeType),
            attribute("language", .stringAttributeType),
            attribute("sourceApp", .stringAttributeType),
            attribute("isPinned", .booleanAttributeType, default: false),
            attribute("contentHash", .stringAttributeType),
            attribute("analysisText", .stringAttributeType),
            attribute("embedding", .binaryDataAttributeType),
            attribute("embeddingSpace", .stringAttributeType),
        ]
        if version >= 2 {
            properties.append(attribute("fileBookmarks", .binaryDataAttributeType))
        }
        if version >= 3 {
            properties.append(attribute("analysisLanguage", .stringAttributeType))
        }
        if version >= 4 {
            properties.append(attribute("sourceBundleID", .stringAttributeType))
        }
        if version >= 5 {
            properties.append(attribute("pasteboardExtrasData", .binaryDataAttributeType))
        }
        entity.properties = properties
        let model = NSManagedObjectModel()
        model.entities = [entity]
        return model
    }
}
