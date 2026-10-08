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

    var kindTitle: String {
        switch kind {
        case .text: codeLanguage == nil ? String(localized: "Text") : String(localized: "Code")
        case .link: String(localized: "Link")
        case .image: String(localized: "Image")
        case .files: String(localized: "Files")
        case .audio: String(localized: "Audio")
        case .snippet: String(localized: "Snippet")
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

/// Symbol on a rounded square in the kind's colour: solid where it leads a header, soft where it repeats down a list.
struct IconBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 28
    var soft = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(soft ? AnyShapeStyle(color) : AnyShapeStyle(.white))
            .frame(width: size, height: size)
            .background(soft ? AnyShapeStyle(color.opacity(0.16)) : AnyShapeStyle(color.gradient),
                        in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
    }
}

extension LibraryFilter {
    /// Same colours as the entries each filter shows; the two cross-kind filters get their own.
    var color: Color {
        switch self {
        case .history: .primary
        case .pinned: .yellow
        case .text: .blue
        case .links: .green
        case .images: .pink
        case .files: .orange
        case .audio: .red
        case .snippets: .teal
        }
    }
}

extension FormatStyle where Self == Date.RelativeFormatStyle {
    /// Relative dates in the system language. The app itself is English-only, so the default locale
    /// would format them in English whatever the user's language.
    static var systemRelative: Date.RelativeFormatStyle {
        .relative(presentation: .named).locale(Locale(identifier: Locale.preferredLanguages.first ?? "en"))
    }
}
