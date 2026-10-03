import Accelerate
import CoreData

/// Pure ranking logic, kept free of Core Data so it can be tested in isolation.
enum SemanticRanker {
    struct Document {
        let text: String
        let embedding: Embedding?
    }

    /// How far above the average similarity of its space a document must be to count as related.
    static let minimumZScore: Float = 1.3
    static let minimumSampleForZScore = 8

    /// Returns indices of matching documents, best first. Keyword matches always outrank semantic ones.
    static func rank(query: String, queryEmbeddings: [Embedding], documents: [Document]) -> [Int] {
        let tokens = fold(query).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard !tokens.isEmpty else { return [] }

        var scores = [Int: Float]()
        for (index, document) in documents.enumerated() {
            let text = fold(document.text)
            if tokens.allSatisfy(text.contains) { scores[index] = 100 }
        }

        for queryEmbedding in queryEmbeddings {
            let members = documents.indices.filter {
                documents[$0].embedding?.space == queryEmbedding.space
                    && documents[$0].embedding?.vector.count == queryEmbedding.vector.count
            }
            guard !members.isEmpty else { continue }
            let similarities = members.map { cosine(queryEmbedding.vector, documents[$0].embedding!.vector) }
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
        // Ties keep the incoming (most recent first) order.
        return scores.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    static func fold(_ string: String) -> String {
        string.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        var result: Float = 0
        vDSP_dotpr(a, 1, b, 1, &result, vDSP_Length(min(a.count, b.count)))
        return result
    }
}

enum SearchEngine {
    static let candidateLimit = 5000
    static let resultLimit = 200

    /// Hybrid keyword + semantic search over the most recent items in `filter` (all items when nil).
    static func search(_ query: String, filter: LibraryFilter?, container: NSPersistentContainer,
                       provider: EmbeddingProvider) async -> [NSManagedObjectID] {
        let context = container.newBackgroundContext()
        return await context.perform {
            let request = ClipItem.request()
            request.predicate = filter?.predicate
            request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
            request.fetchLimit = candidateLimit
            guard let items = try? context.fetch(request) else { return [] }

            let documents = items.map { item -> SemanticRanker.Document in
                var embedding: Embedding?
                if let data = item.embedding, let space = item.embeddingSpace {
                    embedding = Embedding(space: space, vector: Embedding.vector(from: data))
                }
                return .init(text: item.searchableText, embedding: embedding)
            }
            let ranked = SemanticRanker.rank(query: query, queryEmbeddings: provider.embedQuery(query), documents: documents)
            return ranked.prefix(resultLimit).map { items[$0].objectID }
        }
    }
}
