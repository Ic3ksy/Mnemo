import Foundation
import UniformTypeIdentifiers

/// Remembers copied files across launches. In the sandbox a path alone is not enough: the bookmark is what
/// lets Mnemo hand the file back to other apps later.
enum FileBookmarks {
    #if os(macOS)
    private static let creationOptions: URL.BookmarkCreationOptions = [.withSecurityScope, .securityScopeAllowOnlyReadAccess]
    private static let resolutionOptions: URL.BookmarkResolutionOptions = [.withSecurityScope]
    #else
    private static let creationOptions: URL.BookmarkCreationOptions = []
    private static let resolutionOptions: URL.BookmarkResolutionOptions = []
    #endif
    private static let maxThumbnailSourceBytes = 20 * 1024 * 1024

    static func encode(_ urls: [URL]) -> Data? {
        // An empty entry keeps positions aligned with the stored paths when a bookmark cannot be made.
        let bookmarks = urls.map { (try? $0.bookmarkData(options: creationOptions)) ?? Data() }
        return try? PropertyListSerialization.data(fromPropertyList: bookmarks, format: .binary, options: 0)
    }

    /// URLs for the stored files, resolved through their bookmarks where possible, plain paths otherwise.
    /// Files that no longer exist are dropped.
    static func resolve(_ item: ClipItem) -> [URL] {
        let bookmarks = item.fileBookmarks
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [Data] } ?? []
        return item.filePaths.enumerated().compactMap { index, path in
            var stale = false
            if index < bookmarks.count, !bookmarks[index].isEmpty,
               let url = try? URL(resolvingBookmarkData: bookmarks[index], options: resolutionOptions, bookmarkDataIsStale: &stale) {
                return url
            }
            return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
    }

    static func thumbnail(for url: URL) -> Data? {
        guard let values = try? url.resourceValues(forKeys: [.contentTypeKey, .fileSizeKey]),
              values.contentType?.conforms(to: .image) == true,
              (values.fileSize ?? .max) <= maxThumbnailSourceBytes,
              let data = try? Data(contentsOf: url) else { return nil }
        return ImageCoding.thumbnailJPEG(from: data)
    }
}
