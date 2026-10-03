import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum Pasteboard {
    /// Change count of our own last write, so the monitor does not re-capture it.
    static var lastOwnChangeCount = -1
    #if os(macOS)
    /// Files currently lent to the pasteboard; access is released when something else is copied from Mnemo.
    private static var lentFiles: [URL] = []
    #endif

    static func copy(_ item: ClipItem) {
        #if os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        lentFiles.forEach { $0.stopAccessingSecurityScopedResource() }
        lentFiles = []
        // Empty for anything that is not a file, and for files that no longer exist.
        let files = FileBookmarks.resolve(item)
        if !files.isEmpty {
            // Same content as a Finder copy, so pasting gives the files themselves.
            lentFiles = files.filter { $0.startAccessingSecurityScopedResource() }
            pasteboard.writeObjects(files as [NSURL])
        } else if item.kind == .image, let data = item.imageData {
            pasteboard.setData(ImageCoding.png(from: data) ?? data, forType: .png)
        } else {
            // App-specific data goes back with the text, so e.g. a song still pastes into a Music playlist.
            let entry = NSPasteboardItem()
            entry.setString(item.text ?? "", forType: .string)
            for (type, data) in item.pasteboardExtras {
                entry.setData(data, forType: .init(type))
            }
            pasteboard.writeObjects([entry])
        }
        lastOwnChangeCount = pasteboard.changeCount
        #else
        if item.kind == .image, let data = item.imageData, let image = UIImage(data: data) {
            UIPasteboard.general.image = image
        } else {
            UIPasteboard.general.string = item.text ?? ""
        }
        #endif
    }
}
