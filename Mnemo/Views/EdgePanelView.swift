import CoreData
import SwiftUI

/// Content of the edge panel: the notch-like tab while collapsed, the clipboard list while open.
struct EdgePanelView: View {
    @EnvironmentObject private var state: EdgePanelState

    private var alignment: Alignment { state.edge == .right ? .leading : .trailing }

    var body: some View {
        ZStack(alignment: alignment) {
            if state.isOpen {
                EdgePanelContent()
                    .frame(width: EdgePanelController.openWidth)
                    .frame(maxHeight: .infinity)
                    .panelGlass(in: shape(radius: 20))
                    // Slides out past the screen edge; the window clips whatever is beyond it.
                    .offset(x: state.isPresented ? 0 : (state.edge == .right ? 1 : -1) * (EdgePanelController.openWidth + 24))
            } else {
                shape(radius: 9)
                    .fill(.black)
                    .overlay(Capsule().fill(.white.opacity(0.55)).frame(width: 3, height: 28))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .animation(.easeInOut(duration: EdgePanelController.slideDuration), value: state.isPresented)
    }

    /// Rounded on the inner side only; the outer side sits flush against the screen edge.
    private func shape(radius: CGFloat) -> UnevenRoundedRectangle {
        let leading = state.edge == .right ? radius : 0
        let trailing = state.edge == .right ? 0 : radius
        return UnevenRoundedRectangle(topLeadingRadius: leading, bottomLeadingRadius: leading,
                                      bottomTrailingRadius: trailing, topTrailingRadius: trailing)
    }
}

private struct EdgePanelContent: View {
    @EnvironmentObject private var store: ClipStore
    @Environment(\.managedObjectContext) private var context
    @AppStorage(SettingsKey.capturePaused) private var capturePaused = false
    @State private var filter = LibraryFilter.history
    @State private var query = ""
    @State private var results: [NSManagedObjectID] = []
    @State private var copied: NSManagedObjectID?
    @State private var confirmingClear = false
    @FocusState private var searchFocused: Bool

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search by meaning or keyword", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                }
                .padding(7)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))

                // Hand-made tabs: a segmented picker cannot tint each segment with its own colour.
                HStack(spacing: 4) {
                    ForEach(LibraryFilter.allCases) { tab in
                        Button { filter = tab } label: {
                            Image(systemName: tab.symbol)
                                .foregroundStyle(tab.color)
                                .frame(maxWidth: .infinity, minHeight: 26)
                                .background(tab.color.opacity(filter == tab ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(tab.color.opacity(filter == tab ? 0.5 : 0)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(tab.title)
                        .accessibilityLabel(tab.title)
                    }
                }
            }
            .padding(10)
            Divider()
            ScrollView {
                LazyVStack(spacing: 8) {
                    if trimmedQuery.isEmpty {
                        RecentRows(filter: filter, row: row)
                    } else {
                        ForEach(results.compactMap(item(for:)), id: \.objectID, content: row)
                    }
                }
                .padding(10)
            }
            Divider()
            footer
        }
        .onAppear { searchFocused = true }
        .onExitCommand { EdgePanelController.shared.close() }
        .task(id: "\(filter.rawValue)|\(trimmedQuery)") {
            let query = trimmedQuery
            guard !query.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let found = await SearchEngine.search(query, filter: filter, container: store.persistence.container,
                                                  provider: store.embeddings)
            if !Task.isCancelled { results = found }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                store.reveal(store.newSnippet())
                AppWindows.showLibrary()
            } label: {
                Image(systemName: "plus")
            }
            .help("New Snippet")
            Button { AppWindows.showLibrary() } label: {
                Image(systemName: "macwindow")
            }
            .help("Open Library")
            Button { capturePaused.toggle() } label: {
                Image(systemName: capturePaused ? "play.fill" : "pause.fill")
            }
            .help(capturePaused ? "Resume Capture" : "Pause Capture")
            Spacer()
            // Two clicks to clear: a dialog would not survive the panel closing when the pointer leaves it.
            Button {
                if confirmingClear { store.clearHistory() }
                confirmingClear.toggle()
            } label: {
                if confirmingClear {
                    Text("Clear all?").foregroundStyle(.red)
                } else {
                    Image(systemName: "trash")
                }
            }
            .help("Delete everything except pinned items and snippets")
            .task(id: confirmingClear) {
                guard confirmingClear else { return }
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { confirmingClear = false }
            }
            Button { AppWindows.showSettings() } label: {
                Image(systemName: "gear")
            }
            .help("Settings")
            Button { NSApp.terminate(nil) } label: {
                Image(systemName: "power")
            }
            .help("Quit Mnemo")
        }
        .buttonStyle(.borderless)
        .padding(10)
    }

    private func row(_ item: ClipItem) -> some View {
        PanelCard(item: item, isCopied: copied == item.objectID) {
            store.copyToPasteboard(item)
            copied = item.objectID
            if UserDefaults.standard.pasteOnClick { EdgePanelController.shared.pasteIntoFrontApp() }
        }
    }

    private func item(for id: NSManagedObjectID) -> ClipItem? {
        guard let item = try? context.existingObject(with: id) as? ClipItem, !item.isDeleted else { return nil }
        return item
    }
}

private struct RecentRows<Row: View>: View {
    @FetchRequest private var items: FetchedResults<ClipItem>
    private let row: (ClipItem) -> Row

    init(filter: LibraryFilter, row: @escaping (ClipItem) -> Row) {
        let request = ClipItem.request()
        request.predicate = filter.predicate
        request.sortDescriptors = ClipItem.listOrder
        request.fetchLimit = 100
        _items = FetchRequest(fetchRequest: request)
        self.row = row
    }

    var body: some View {
        if items.isEmpty {
            Text("Nothing here yet")
                .foregroundStyle(.secondary)
                .padding(.top, 40)
        } else {
            // Light separator between the pinned block and the rest.
            let firstUnpinned = items.first?.isPinned == true ? items.first { !$0.isPinned }?.objectID : nil
            ForEach(items, id: \.objectID) { item in
                if item.objectID == firstUnpinned {
                    Divider().padding(.horizontal, 6)
                }
                row(item)
            }
        }
    }
}

/// One clipboard entry as a card. Click to copy (and paste, when enabled); hover for pin and delete;
/// right-click for the other actions.
private struct PanelCard: View {
    @ObservedObject var item: ClipItem
    let isCopied: Bool
    let copy: () -> Void
    @EnvironmentObject private var store: ClipStore
    @State private var isHovered = false

    private static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    private static let contentWidth = EdgePanelController.openWidth - 40

    var body: some View {
        Button(action: copy) {
            VStack(alignment: .leading, spacing: 0) {
                preview
                caption
                    .padding(.leading, 14)
                    .padding(.trailing, 10)
                    .padding(.vertical, 7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Plain fill rather than glass: the cards sit on the panel's glass and should not stack another layer.
            .background(.primary.opacity(isHovered ? 0.12 : 0.06), in: Self.shape)
            .overlay(Self.shape.strokeBorder(.primary.opacity(0.08)))
            // Coloured edge: the kind of entry is recognisable without reading the card.
            .overlay(alignment: .leading) {
                Rectangle().fill(item.kindColor).frame(width: 4)
            }
            .clipShape(Self.shape)
            .contentShape(Self.shape)
        }
        .buttonStyle(.plain)
        // Quick actions are laid over the card, not inside its button, so they get their own clicks.
        .overlay(alignment: .topTrailing) {
            if isHovered { quickActions.padding(6) }
        }
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .contextMenu {
            ItemActions(item: item)
            Button {
                store.reveal(item)
                AppWindows.showLibrary()
            } label: {
                Label(item.kind == .snippet ? "Edit in Library" : "Show in Library", systemImage: "macwindow")
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        if item.kind == .audio {
            audioPreview
        } else if item.kind == .image || item.kind == .files, let image = ThumbnailCache.image(for: item) {
            let aspect = CGFloat(image.width) / CGFloat(max(image.height, 1))
            let height = min(210, max(90, Self.contentWidth / aspect))
            // Inset from the card's edges so the coloured edge stays on the card background, whatever the picture.
            Color.black.opacity(0.18)
                .frame(height: height)
                .overlay(Image(decorative: image, scale: 1).resizable().scaledToFit())
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .padding(.leading, 12)
                .padding([.top, .trailing], 8)
        } else if item.kind != .image {
            Text(item.kind == .snippet || item.kind == .files ? item.displayTitle : item.previewText)
                .font(item.codeLanguage == nil ? .callout : .system(.caption, design: .monospaced))
                .lineLimit(item.codeLanguage == nil ? 3 : 5)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.top, 9)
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
        .padding(.leading, 12)
        .padding([.top, .trailing], 8)
    }

    private var caption: some View {
        HStack(spacing: 5) {
            Image(systemName: item.kindSymbol).foregroundStyle(item.kindColor)
            if item.kind == .files {
                Text("\(item.filePaths.count) files")
            }
            // Under a picture the names are the only text on the card; elsewhere the preview already shows them.
            if item.kind != .audio, item.thumbnailData != nil, let title = item.title, !title.isEmpty {
                Text(title).truncationMode(.middle)
            }
            if let language = item.codeLanguage, language != .plain {
                Text(language.displayName)
            }
            if let icon = AppIconCache.icon(for: item.sourceBundleID) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 16, height: 16)
            }
            if let source = item.sourceApp {
                Text(source)
            }
            if let date = item.createdAt {
                Text(date, format: .relative(presentation: .named))
            }
            Spacer(minLength: 0)
            if isCopied {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
            if item.isPinned {
                Image(systemName: "pin.fill").foregroundStyle(.orange)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var quickActions: some View {
        HStack(spacing: 4) {
            if item.kind != .snippet {
                Button { store.togglePin(item) } label: {
                    Image(systemName: item.isPinned ? "pin.slash" : "pin")
                }
                .help(item.isPinned ? "Unpin" : "Pin")
            }
            Button { store.delete(item) } label: {
                Image(systemName: "trash")
            }
            .help("Delete")
        }
        .quickActionStyle()
    }
}

/// Decoded card previews, so scrolling does not decode the same JPEG again and again.
@MainActor
private enum ThumbnailCache {
    private static let cache = NSCache<NSData, CGImage>()

    static func image(for item: ClipItem) -> CGImage? {
        guard let data = item.thumbnailData else { return nil }
        if let cached = cache.object(forKey: data as NSData) { return cached }
        guard let image = ImageCoding.cgImage(from: data) else { return nil }
        cache.setObject(image, forKey: data as NSData)
        return image
    }
}

/// Icons of the apps content was copied from. Apps that are no longer installed simply have none.
@MainActor
private enum AppIconCache {
    private static let cache = NSCache<NSString, NSImage>()
    private static var missing = Set<String>()

    static func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID, !missing.contains(bundleID) else { return nil }
        if let cached = cache.object(forKey: bundleID as NSString) { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            missing.insert(bundleID)
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(icon, forKey: bundleID as NSString)
        return icon
    }
}

private extension View {
    /// Liquid Glass where the system has it (macOS 26+), the classic material before.
    @ViewBuilder
    func panelGlass(in shape: some InsettableShape) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.separator))
        }
    }

    @ViewBuilder
    func quickActionStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.small)
        } else {
            buttonStyle(.bordered)
                .controlSize(.small)
        }
    }
}
