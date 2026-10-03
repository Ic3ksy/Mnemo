import CoreData
import Foundation
#if os(macOS)
import iTunesLibrary
#endif

/// A song copied from the Music app, read from the metadata Music puts on the pasteboard next to the text.
struct MusicTrack {
    static let metadataType = "com.apple.tv.metadata"
    /// Pasteboard types kept with the entry so that pasting back into Music still works.
    static let preservedTypes = [metadataType, "com.apple.Music.Dsid"]

    var name: String
    var artist: String?
    var album: String?
    var duration: TimeInterval?
    var persistentID: String?

    var subtitle: String {
        [artist, album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — ")
    }

    var formattedDuration: String? {
        guard let duration else { return nil }
        let seconds = Int(duration.rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func tracks(fromMetadata data: Data) -> [MusicTrack] {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let entries = root["Tracks"] as? [String: [String: Any]] else { return [] }
        return entries.values
            .sorted { ($0["Track ID"] as? Int ?? 0) < ($1["Track ID"] as? Int ?? 0) }
            .compactMap { entry in
                guard let name = entry["Name"] as? String else { return nil }
                return MusicTrack(name: name, artist: entry["Artist"] as? String, album: entry["Album"] as? String,
                                  duration: (entry["Total Time"] as? Int).map { TimeInterval($0) / 1000 },
                                  persistentID: entry["Persistent ID"] as? String)
            }
    }

    /// Tracks of an `audio` entry, parsed once per item.
    @MainActor
    static func tracks(for item: ClipItem) -> [MusicTrack] {
        if let cached = cache[item.objectID] { return cached }
        let tracks = item.pasteboardExtras[metadataType].map(tracks(fromMetadata:)) ?? []
        if !item.objectID.isTemporaryID { cache[item.objectID] = tracks }
        return tracks
    }

    @MainActor private static var cache: [NSManagedObjectID: [MusicTrack]] = [:]

    /// Cover art from the local Music library. Nothing is fetched from the network.
    func artworkThumbnail() -> Data? {
        #if os(macOS)
        guard let persistentID, let id = UInt64(persistentID, radix: 16),
              let library = try? ITLibrary(apiVersion: "1.1"),
              let item = library.allMediaItems.first(where: { $0.persistentID.uint64Value == id }),
              let data = item.artwork?.imageData else { return nil }
        return ImageCoding.thumbnailJPEG(from: data, maxPixel: 240)
        #else
        return nil
        #endif
    }
}
