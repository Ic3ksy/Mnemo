import SwiftUI

/// Icon and colour that identify each kind of entry at a glance. Copied code gets its own style.
extension ClipItem {
    var kindSymbol: String {
        switch kind {
        case .text: codeLanguage == nil ? "text.alignleft" : "curlybraces"
        case .link: "link"
        case .image: "photo"
        case .files: "doc.on.doc"
        case .audio: "music.note"
        case .snippet: "chevron.left.forwardslash.chevron.right"
        }
    }

    var kindColor: Color {
        switch kind {
        case .text: codeLanguage == nil ? .blue : .purple
        case .link: .green
        case .image: .pink
        case .files: .orange
        case .audio: .red
        case .snippet: .teal
        }
    }
}
