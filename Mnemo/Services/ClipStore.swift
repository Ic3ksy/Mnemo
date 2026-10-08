import Combine
import CoreData
import CryptoKit
import Foundation

/// The app some content was copied from.
struct ClipSource {
    var name: String?
    var bundleID: String?
}

/// All writes to the history go through here: capture, dedupe, pinning, snippets and purging.
@MainActor
final class ClipStore: ObservableObject {
    static let shared = ClipStore(persistence: .shared)

    let persistence: Persistence
    let indexer: SemanticIndexer
    let embeddings: EmbeddingProvider
    private let defaults: UserDefaults
    private var purgeTimer: Timer?
    /// Item the library window should select next; set from the edge panel.
    @Published var revealRequest: NSManagedObjectID?

    var context: NSManagedObjectContext { persistence.container.viewContext }

    init(persistence: Persistence, embeddings: EmbeddingProvider = EmbeddingProviders.makeDefault(), defaults: UserDefaults = .standard) {
        self.persistence = persistence
        self.embeddings = embeddings
        self.defaults = defaults
        indexer = SemanticIndexer(container: persistence.container, provider: embeddings)
    }

    /// Starts the background housekeeping. Called once at launch.
    func start() {
        purge()
        purgeTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.purge() }
        }
        let indexer = indexer
        Task.detached(priority: .utility) { await indexer.indexMissing() }
    }

    // MARK: Capture

    @discardableResult
    func addText(_ string: String, source: ClipSource? = nil) -> ClipItem? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let hash = Self.hash(Data(string.utf8))
        if let existing = existingHistoryItem(hash: hash) {
            return bump(existing)
        }
        let item = newItem(hash: hash, source: source)
        item.text = string
        if Self.isLink(trimmed) {
            item.kind = .link
        } else {
            item.kind = .text
            item.codeLanguage = CodeLanguage.detect(string)
        }
        return finishInsert(item)
    }

    @discardableResult
    /// `file` is the image's location when it was copied as a file: the entry then pastes back as that file,
    /// with its name, for as long as the file exists.
    func addImage(_ data: Data, file: URL? = nil, source: ClipSource? = nil) -> ClipItem? {
        let hash = Self.hash(data)
        if let existing = existingHistoryItem(hash: hash) {
            if let file { attach(file, to: existing) }
            return bump(existing)
        }
        guard let thumbnail = ImageCoding.thumbnailJPEG(from: data) else { return nil }
        let item = newItem(hash: hash, source: source)
        item.kind = .image
        if let file { attach(file, to: item) }
        item.imageData = data
        item.thumbnailData = thumbnail
        return finishInsert(item)
    }

    /// Files copied together stay one entry, so they can be put back on the clipboard as a group.
    @discardableResult
    func addFiles(_ urls: [URL], source: ClipSource? = nil) -> ClipItem? {
        guard !urls.isEmpty else { return nil }
        let paths = urls.map(\.path).joined(separator: "\n")
        let hash = Self.hash(Data(("files\n" + paths).utf8))
        if let existing = existingHistoryItem(hash: hash) {
            return bump(existing)
        }
        let item = newItem(hash: hash, source: source)
        item.kind = .files
        item.text = paths
        item.title = urls.map(\.lastPathComponent).joined(separator: ", ")
        item.fileBookmarks = FileBookmarks.encode(urls)
        item.thumbnailData = urls.lazy.compactMap { FileBookmarks.thumbnail(for: $0) }.first
        return finishInsert(item)
    }

    /// Songs copied from Music. Cover art is looked up afterwards, off the main thread.
    @discardableResult
    func addAudio(text: String, tracks: [MusicTrack], extras: [String: Data], source: ClipSource? = nil) -> ClipItem? {
        guard let first = tracks.first else { return nil }
        let hash = Self.hash(Data(("audio\n" + text).utf8))
        if let existing = existingHistoryItem(hash: hash) {
            return bump(existing)
        }
        let item = newItem(hash: hash, source: source)
        item.kind = .audio
        item.text = text
        item.title = tracks.count == 1 ? first.name : "\(first.name) + \(tracks.count - 1)"
        item.pasteboardExtras = extras
        let inserted = finishInsert(item)
        let id = inserted.objectID
        Task.detached(priority: .utility) { [weak self] in
            guard let artwork = first.artworkThumbnail() else { return }
            await self?.setThumbnail(artwork, for: id)
        }
        return inserted
    }

    private func setThumbnail(_ data: Data, for id: NSManagedObjectID) {
        guard let item = try? context.existingObject(with: id) as? ClipItem else { return }
        item.thumbnailData = data
        save()
    }

    // MARK: Snippets

    @discardableResult
    /// Without an explicit `language` the snippet guesses it from its content, and keeps guessing as it is edited.
    func newSnippet(title: String = String(localized: "Untitled Snippet"), code: String = "", language: CodeLanguage? = nil) -> ClipItem {
        let item = newItem(hash: nil, source: nil)
        item.kind = .snippet
        item.title = title
        item.text = code
        if let language {
            item.codeLanguage = language
        } else {
            item.detectLanguage()
        }
        save()
        return item
    }

    @discardableResult
    func saveAsSnippet(_ source: ClipItem) -> ClipItem {
        newSnippet(title: String(source.displayTitle.prefix(60)), code: source.text ?? "")
    }

    /// Persists edits made to a snippet and refreshes its embedding.
    func commitEdits(to item: ClipItem) {
        guard item.hasChanges else { return }
        item.embedding = nil
        save()
        reindex(item)
    }

    // MARK: Actions

    func togglePin(_ item: ClipItem) {
        item.isPinned.toggle()
        save()
    }

    func delete(_ item: ClipItem) {
        context.delete(item)
        save()
    }

    /// Removes everything that purging is allowed to remove, regardless of age.
    func clearHistory() {
        let request = ClipItem.request()
        request.predicate = Self.clearablePredicate
        (try? context.fetch(request))?.forEach(context.delete)
        save()
    }

    func reveal(_ item: ClipItem) {
        revealRequest = item.objectID
    }

    func copyToPasteboard(_ item: ClipItem) {
        Pasteboard.copy(item)
    }

    // MARK: Purge

    /// What "clear history" removes: everything but pinned items and snippets.
    static let clearablePredicate = NSPredicate(format: "isPinned == NO AND kindRaw != %@", ClipKind.snippet.rawValue)
    /// What the automatic purge may remove. Only pictures: they are what takes space, text is kept for good.
    static let purgeablePredicate = NSPredicate(format: "isPinned == NO AND kindRaw == %@", ClipKind.image.rawValue)

    /// Deletes unpinned images older than the retention period, then trims them to the image limit.
    func purge(now: Date = Date()) {
        let days = defaults.retentionDays
        if days > 0, let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: now) {
            let request = ClipItem.request()
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                Self.purgeablePredicate, NSPredicate(format: "createdAt < %@", cutoff as NSDate),
            ])
            (try? context.fetch(request))?.forEach(context.delete)
        }
        let limit = defaults.maxItems
        if limit > 0 {
            let request = ClipItem.request()
            request.predicate = Self.purgeablePredicate
            request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
            request.fetchOffset = limit
            (try? context.fetch(request))?.forEach(context.delete)
        }
        save()
    }

    // MARK: Helpers

    func save() {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            Persistence.log.error("Save failed: \(error.localizedDescription)")
            context.rollback()
        }
    }

    private func newItem(hash: String?, source: ClipSource?) -> ClipItem {
        let item = ClipItem(context: context)
        item.id = UUID()
        item.createdAt = Date()
        item.contentHash = hash
        item.sourceApp = source?.name
        item.sourceBundleID = source?.bundleID
        return item
    }

    private func attach(_ file: URL, to item: ClipItem) {
        item.title = file.lastPathComponent
        item.text = file.path
        item.fileBookmarks = FileBookmarks.encode([file])
    }

    private func finishInsert(_ item: ClipItem) -> ClipItem {
        save()
        reindex(item)
        purge()
        return item
    }

    private func bump(_ item: ClipItem) -> ClipItem {
        item.createdAt = Date()
        save()
        return item
    }

    private func reindex(_ item: ClipItem) {
        let id = item.objectID
        guard !id.isTemporaryID else { return }
        let indexer = indexer
        Task.detached(priority: .utility) { await indexer.index(id) }
    }

    private func existingHistoryItem(hash: String) -> ClipItem? {
        let request = ClipItem.request()
        request.predicate = NSPredicate(format: "contentHash == %@ AND kindRaw != %@", hash, ClipKind.snippet.rawValue)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func isLink(_ string: String) -> Bool {
        guard !string.contains(where: \.isWhitespace), let url = URL(string: string),
              let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https"].contains(scheme) && url.host != nil
    }
}
