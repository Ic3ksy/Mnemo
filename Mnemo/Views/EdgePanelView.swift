import CoreData
import SwiftUI

/// Content of the edge panel: the notch-like tab while collapsed, the clipboard list while open.
struct EdgePanelView: View {
    @EnvironmentObject private var state: EdgePanelState

    private static let host = PanelHost(
        width: EdgePanelController.openWidth,
        close: { EdgePanelController.shared.close() },
        paste: { EdgePanelController.shared.pasteIntoFrontApp() }
    )

    private var alignment: Alignment { state.edge == .right ? .leading : .trailing }

    var body: some View {
        ZStack(alignment: alignment) {
            if state.isOpen {
                ClipPanelContent(host: Self.host)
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

/// What the clipboard list needs from the window showing it: the edge panel or the popin at the pointer.
struct PanelHost {
    let width: CGFloat
    let close: @MainActor () -> Void
    /// Closes the window and pastes the current clipboard into the app the user was working in.
    let paste: @MainActor () -> Void
}

/// Search field, tabs, cards and footer shared by the edge panel and the popin.
struct ClipPanelContent: View {
    let host: PanelHost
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
        .onExitCommand { host.close() }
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
            // Two clicks to clear: a dialog would take the keyboard and close the panel or the popin under it.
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
        PanelCard(item: item, contentWidth: host.width - 36, isCopied: copied == item.objectID) {
            store.copyToPasteboard(item)
            copied = item.objectID
            if UserDefaults.standard.pasteOnClick { host.paste() }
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
    let contentWidth: CGFloat
    let isCopied: Bool
    let copy: () -> Void
    @EnvironmentObject private var store: ClipStore
    @State private var isHovered = false

    var body: some View {
        Button(action: copy) {
            ClipCard(item: item, contentWidth: contentWidth,
                     isHovered: isHovered, isCopied: isCopied, hidesStatus: isHovered)
        }
        .buttonStyle(.plain)
        // Quick actions are laid over the card, not inside its button, so they get their own clicks.
        .overlay(alignment: .topTrailing) {
            if isHovered { quickActions.padding(9) }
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
enum ThumbnailCache {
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
enum AppIconCache {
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

extension View {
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
}

private extension View {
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
