import CoreData

/// Computes image descriptions and embeddings off the main thread.
actor SemanticIndexer {
    private let context: NSManagedObjectContext
    private let provider: EmbeddingProvider

    init(container: NSPersistentContainer, provider: EmbeddingProvider) {
        context = container.newBackgroundContext()
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        self.provider = provider
    }

    /// Brings one item up to date. Returns false when something is still missing afterwards.
    @discardableResult
    func index(_ id: NSManagedObjectID) async -> Bool {
        let provider = provider
        let language = LabelTranslator.targetLanguageCode

        // 1. Image description (Vision, then translation of the labels, which is asynchronous).
        let pending = await context.perform { [context] () -> (description: ImageDescription?, data: Data?)? in
            guard let item = try? context.existingObject(with: id) as? ClipItem,
                  item.kind == .image, item.analysisLanguage != language else { return nil }
            if item.analysisLanguage != nil, let lines = item.analysisText?.components(separatedBy: "\n") {
                // Already analysed: only the labels need translating again (first line is always the English labels).
                let rest = lines.dropFirst(item.analysisLanguage == LabelTranslator.sourceLanguageCode ? 1 : 2)
                return (ImageDescription(labels: lines[0], recognizedText: rest.joined(separator: "\n")), nil)
            }
            return (nil, item.imageData)
        }
        var description = pending?.description
        if description == nil, let data = pending?.data {
            description = ImageAnalyzer.describe(data)
        }
        if let labels = description?.labels {
            description?.localizedLabels = await LabelTranslator.translate(labels)
        }

        // 2. Store it and (re)compute the embedding.
        let analysis = description
        return await context.perform { [context] in
            guard let item = try? context.existingObject(with: id) as? ClipItem else { return true }
            var complete = true
            if let analysis {
                let translated = analysis.localizedLabels != nil || analysis.labels.isEmpty
                item.analysisText = analysis.text
                item.analysisLanguage = translated ? language : LabelTranslator.sourceLanguageCode
                // Untranslated labels are retried on a later launch, in case the language gets installed.
                complete = item.analysisLanguage == language
            }
            if !Self.hasCurrentEmbedding(item, provider: provider) {
                complete = Self.embed(item, provider: provider) && complete
            }
            try? context.save()
            return complete
        }
    }

    /// Catches up on items with no embedding, or one from another model, and on images whose labels are not
    /// in the current language (first launch, model change, sync, language change).
    func indexMissing(batchSize: Int = 100) async {
        let provider = provider
        let language = LabelTranslator.targetLanguageCode
        var skipped = 0
        while !Task.isCancelled {
            let offset = skipped
            let ids = await context.perform { [context] () -> [NSManagedObjectID] in
                let request = ClipItem.request()
                // Spelled out as positive conditions: a NOT around comparisons with nil matches nothing in SQL.
                let known = provider.spacePrefixes.map { NSPredicate(format: "embeddingSpace BEGINSWITH %@", $0) }
                let image = ClipKind.image.rawValue
                var outdated = [
                    NSPredicate(format: "embedding == nil OR embeddingSpace == nil"),
                    NSCompoundPredicate(notPredicateWithSubpredicate: NSCompoundPredicate(orPredicateWithSubpredicates: known)),
                    NSPredicate(format: "kindRaw == %@ AND (analysisLanguage == nil OR analysisLanguage != %@)", image, language),
                ]
                if let imageSpace = provider.imageSpace {
                    // Images embedded as text by an earlier build move to the image space.
                    outdated.append(NSPredicate(format: "kindRaw == %@ AND embeddingSpace != %@", image, imageSpace))
                }
                request.predicate = NSCompoundPredicate(orPredicateWithSubpredicates: outdated)
                request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
                request.fetchLimit = batchSize
                // Items that cannot be completed (e.g. empty text) keep matching; step over them.
                request.fetchOffset = offset
                return (try? context.fetch(request))?.map(\.objectID) ?? []
            }
            for id in ids where await !index(id) {
                skipped += 1
            }
            if ids.count < batchSize { break }
        }
    }

    private static func hasCurrentEmbedding(_ item: ClipItem, provider: EmbeddingProvider) -> Bool {
        guard item.embedding != nil, let space = item.embeddingSpace else { return false }
        if item.kind == .image, let imageSpace = provider.imageSpace { return space == imageSpace }
        return provider.spacePrefixes.contains { space.hasPrefix($0) }
    }

    private static func embed(_ item: ClipItem, provider: EmbeddingProvider) -> Bool {
        var embedding: Embedding?
        if item.kind == .image, let data = item.imageData {
            embedding = provider.embedImage(data)
            // No text fallback when an image space exists, or the item would be re-indexed forever.
            if embedding == nil, provider.imageSpace != nil { return false }
        }
        guard let embedding = embedding ?? provider.embedDocument(item.searchableText) else { return false }
        item.embedding = embedding.data
        item.embeddingSpace = embedding.space
        return true
    }
}
