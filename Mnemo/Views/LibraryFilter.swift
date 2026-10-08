import Foundation

enum LibraryFilter: String, CaseIterable, Identifiable {
    case history, pinned, text, links, images, files, audio, snippets

    var id: String { rawValue }

    var title: String {
        switch self {
        case .history: String(localized: "History")
        case .pinned: String(localized: "Pinned")
        case .text: String(localized: "Text")
        case .links: String(localized: "Links")
        case .images: String(localized: "Images")
        case .files: String(localized: "Files")
        case .audio: String(localized: "Music")
        case .snippets: String(localized: "Snippets")
        }
    }

    var symbol: String {
        switch self {
        case .history: "clock"
        case .pinned: "pin"
        case .text: "text.alignleft"
        case .links: "link"
        case .images: "photo"
        case .files: "doc.on.doc"
        case .audio: "music.note"
        case .snippets: "chevron.left.forwardslash.chevron.right"
        }
    }

    var predicate: NSPredicate {
        switch self {
        case .history: NSPredicate(format: "kindRaw != %@", ClipKind.snippet.rawValue)
        case .pinned: NSPredicate(format: "isPinned == YES")
        case .text: NSPredicate(format: "kindRaw == %@", ClipKind.text.rawValue)
        case .links: NSPredicate(format: "kindRaw == %@", ClipKind.link.rawValue)
        case .images: NSPredicate(format: "kindRaw == %@", ClipKind.image.rawValue)
        case .files: NSPredicate(format: "kindRaw == %@", ClipKind.files.rawValue)
        case .audio: NSPredicate(format: "kindRaw == %@", ClipKind.audio.rawValue)
        case .snippets: NSPredicate(format: "kindRaw == %@", ClipKind.snippet.rawValue)
        }
    }
}
