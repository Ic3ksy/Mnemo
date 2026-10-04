import Accelerate
import CoreData

/// Pure ranking logic, kept free of Core Data so it can be tested in isolation.
enum SemanticRanker {
    /// How far above the average similarity of its space a document must be to count as related.
    static let minimumZScore: Float = 1.3
    static let minimumSampleForZScore = 8

    /// Scores of the documents related to the query, by index. Unrelated documents are absent.
    static func scores(queryEmbeddings: [Embedding], documents: [Embedding?]) -> [Int: Float] {
        var scores = [Int: Float]()
        for queryEmbedding in queryEmbeddings {
            let members = documents.indices.filter {
                documents[$0]?.space == queryEmbedding.space && documents[$0]?.vector.count == queryEmbedding.vector.count
            }
            guard !members.isEmpty else { continue }
            let similarities = members.map { cosine(queryEmbedding.vector, documents[$0]!.vector) }
            let mean = similarities.reduce(0, +) / Float(similarities.count)
            let variance = similarities.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(similarities.count)
            let deviation = variance.squareRoot()
            let useZScore = members.count >= minimumSampleForZScore && deviation > 0

            for (index, similarity) in zip(members, similarities) where similarity >= queryEmbedding.floor {
                let z = useZScore ? (similarity - mean) / deviation : minimumZScore + similarity
                guard z >= minimumZScore else { continue }
                scores[index] = (scores[index] ?? 0) + z
            }
        }
        return scores
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        var result: Float = 0
        vDSP_dotpr(a, 1, b, 1, &result, vDSP_Length(min(a.count, b.count)))
        return result
    }
}

enum SearchEngine {
    /// Semantic search compares the query with this many of the most recent items; keyword search has no limit.
    static let semanticCandidateLimit = 20_000
    static let resultLimit = 200

    /// Hybrid search over the items in `filter` (all items when nil): keyword matches first, across the
    /// whole history, then items that are close in meaning.
    static func search(_ query: String, filter: LibraryFilter?, container: NSPersistentContainer,
                       provider: EmbeddingProvider) async -> [NSManagedObjectID] {
        let tokens = query.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard !tokens.isEmpty else { return [] }
        let context = container.newBackgroundContext()
        return await context.perform {
            let newestFirst = [NSSortDescriptor(key: "createdAt", ascending: false)]

            // Keywords are matched by SQLite, so nothing but the matching ids is loaded.
            let keywordRequest = NSFetchRequest<NSManagedObjectID>(entityName: ClipItem.entityName)
            keywordRequest.resultType = .managedObjectIDResultType
            let matchesAllTokens = tokens.map {
                NSPredicate(format: "title CONTAINS[cd] %@ OR text CONTAINS[cd] %@ OR analysisText CONTAINS[cd] %@", $0, $0, $0)
            }
            keywordRequest.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: matchesAllTokens + [filter?.predicate].compactMap { $0 })
            keywordRequest.sortDescriptors = newestFirst
            keywordRequest.fetchLimit = resultLimit
            let keywordHits = (try? context.fetch(keywordRequest)) ?? []

            // Only the embeddings are fetched: loading whole items would pull in their images.
            let objectID = NSExpressionDescription()
            objectID.name = "objectID"
            objectID.expression = NSExpression.expressionForEvaluatedObject()
            objectID.expressionResultType = .objectIDAttributeType
            let embeddingRequest = NSFetchRequest<NSDictionary>(entityName: ClipItem.entityName)
            embeddingRequest.resultType = .dictionaryResultType
            embeddingRequest.propertiesToFetch = [objectID, "embedding", "embeddingSpace"]
            embeddingRequest.predicate = NSCompoundPredicate(andPredicateWithSubpredicates:
                [NSPredicate(format: "embedding != nil AND embeddingSpace != nil")] + [filter?.predicate].compactMap { $0 })
            embeddingRequest.sortDescriptors = newestFirst
            embeddingRequest.fetchLimit = semanticCandidateLimit
            let rows = (try? context.fetch(embeddingRequest)) ?? []

            var ids = [NSManagedObjectID]()
            var documents = [Embedding?]()
            for row in rows {
                guard let id = row["objectID"] as? NSManagedObjectID, let data = row["embedding"] as? Data,
                      let space = row["embeddingSpace"] as? String else { continue }
                ids.append(id)
                documents.append(Embedding(space: space, vector: Embedding.vector(from: data)))
            }
            let scores = SemanticRanker.scores(queryEmbeddings: provider.embedQuery(query), documents: documents)
            var semantic = [NSManagedObjectID: Float]()
            for (index, score) in scores { semantic[ids[index]] = score }

            // Keyword matches lead, the most related first; then the purely semantic ones. Ties keep recency order.
            let position = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
            let keywordSet = Set(keywordHits)
            let leading = keywordHits.enumerated()
                .sorted { (semantic[$0.element] ?? 0, -$0.offset) > (semantic[$1.element] ?? 0, -$1.offset) }
                .map(\.element)
            let related = semantic.filter { !keywordSet.contains($0.key) }
                .sorted { ($0.value, -(position[$0.key] ?? 0)) > ($1.value, -(position[$1.key] ?? 0)) }
                .map(\.key)
            return Array((leading + related).prefix(resultLimit))
        }
    }
}
