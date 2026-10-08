import SwiftUI

/// One clipboard entry as a card: a band in the kind's colour saying what it is, where it came from and when,
/// then a preview of the content. Shared by the edge panel and the library list.
struct ClipCard: View {
    @ObservedObject var item: ClipItem
    /// Width available to a picture; decides how tall its preview is.
    let contentWidth: CGFloat
    var isHovered = false
    var isSelected = false
    var isCopied = false
    /// Leaves the header's trailing corner to whatever the caller lays over it.
    var hidesStatus = false

    static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            preview
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Plain fill rather than glass: the cards sit on glass already and should not stack another layer.
        .background(.primary.opacity(isSelected ? 0.12 : isHovered ? 0.09 : 0.05), in: Self.shape)
        // Border in the kind's colour, like the header: the card reads as one tinted object.
        .overlay(Self.shape.strokeBorder(item.kindColor.opacity(isSelected ? 1 : isHovered ? 0.6 : 0.3),
                                         lineWidth: isSelected ? 2 : 1))
        .clipShape(Self.shape)
        .contentShape(Self.shape)
    }

    @ViewBuilder
    private var preview: some View {
        if item.kind == .audio {
            audioPreview
        } else if item.kind == .image || item.kind == .files, let image = ThumbnailCache.image(for: item) {
            let aspect = CGFloat(image.width) / CGFloat(max(image.height, 1))
            let height = min(210, max(90, contentWidth / aspect))
            VStack(alignment: .leading, spacing: 6) {
                Color.black.opacity(0.18)
                    .frame(height: height)
                    .overlay(Image(decorative: image, scale: 1).resizable().scaledToFit())
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                // The names are the only text on a picture card.
                if let title = item.title, !title.isEmpty {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(8)
        } else if item.kind != .image {
            Text(item.kind == .snippet || item.kind == .files ? item.displayTitle : item.previewText)
                .font(item.codeLanguage == nil ? .callout : .system(.caption, design: .monospaced))
                .lineLimit(item.codeLanguage == nil ? 3 : 5)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
        }
    }

    private var audioPreview: some View {
        let tracks = MusicTrack.tracks(for: item)
        return HStack(spacing: 10) {
            Group {
                if let image = ThumbnailCache.image(for: item) {
                    Image(decorative: image, scale: 1).resizable()
                } else {
                    Image(systemName: "music.note")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.primary.opacity(0.08))
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle).font(.callout.weight(.semibold))
                if let first = tracks.first {
                    Text(first.subtitle).font(.caption).foregroundStyle(.secondary)
                    if tracks.count == 1, let duration = first.formattedDuration {
                        Text(duration).font(.caption).foregroundStyle(.tertiary).monospacedDigit()
                    }
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(8)
    }

    /// Tinted band across the top: the kind of entry, where it came from and when.
    private var header: some View {
        HStack(spacing: 9) {
            IconBadge(symbol: item.kindSymbol, color: item.kindColor)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(item.kindTitle)
                    if item.kind == .files {
                        Text("· \(item.filePaths.count)")
                    } else if let language = item.codeLanguage, language != .plain {
                        Text("· \(language.displayName)")
                    }
                }
                .font(.caption.weight(.semibold))
                HStack(spacing: 4) {
                    if let icon = AppIconCache.icon(for: item.sourceBundleID) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 12, height: 12)
                    }
                    if let source = item.sourceApp {
                        Text(source)
                        if item.createdAt != nil { Text("·") }
                    }
                    if let date = item.createdAt {
                        Text(date, format: .systemRelative)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            // The quick actions take this corner while the pointer is over the card.
            if !hidesStatus {
                if isCopied {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                if item.isPinned {
                    Image(systemName: "pin.fill").foregroundStyle(.orange)
                }
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(item.kindColor.opacity(isSelected ? 0.26 : 0.14))
        .overlay(alignment: .bottom) {
            Rectangle().fill(item.kindColor.opacity(0.22)).frame(height: 1)
        }
    }
}
