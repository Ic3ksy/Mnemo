import CoreData
import SwiftUI

/// Middle column: recent items when the search field is empty, ranked search results otherwise.
struct ItemListView: View {
    let filter: LibraryFilter
    let query: String
    @Binding var selection: NSManagedObjectID?

    static let pageSize = 200

    @EnvironmentObject private var store: ClipStore
    @Environment(\.managedObjectContext) private var context
    @State private var limit = ItemListView.pageSize
    @State private var results: [NSManagedObjectID] = []
    @State private var isSearching = false

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Group {
            if trimmedQuery.isEmpty {
                RecentItemsList(filter: filter, limit: limit, selection: $selection) { limit += Self.pageSize }
            } else {
                searchResults
            }
        }
        .onChange(of: filter) { limit = Self.pageSize }
        .task(id: "\(filter.rawValue)|\(trimmedQuery)") { await runSearch() }
    }

    @ViewBuilder
    private var searchResults: some View {
        let items = results.compactMap(item(for:))
        if items.isEmpty {
            if isSearching {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView.search(text: trimmedQuery)
            }
        } else {
            CardList(items: items, selection: $selection)
        }
    }

    private func item(for id: NSManagedObjectID) -> ClipItem? {
        guard let item = try? context.existingObject(with: id) as? ClipItem, !item.isDeleted else { return nil }
        return item
    }

    private func runSearch() async {
        let query = trimmedQuery
        guard !query.isEmpty else {
            results = []
            return
        }
        isSearching = true
        // Debounce typing; the task is cancelled and restarted on every keystroke.
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        let found = await SearchEngine.search(query, filter: filter,
                                              container: store.persistence.container, provider: store.embeddings)
        guard !Task.isCancelled else { return }
        results = found
        isSearching = false
    }
}

private struct RecentItemsList: View {
    @FetchRequest private var items: FetchedResults<ClipItem>
    @Binding private var selection: NSManagedObjectID?
    private let limit: Int
    private let loadMore: () -> Void

    init(filter: LibraryFilter, limit: Int, selection: Binding<NSManagedObjectID?>, loadMore: @escaping () -> Void) {
        // fetchLimit keeps large libraries cheap to display.
        let request = ClipItem.request()
        request.predicate = filter.predicate
        request.sortDescriptors = ClipItem.listOrder
        request.fetchLimit = limit
        _items = FetchRequest(fetchRequest: request, animation: .default)
        _selection = selection
        self.limit = limit
        self.loadMore = loadMore
    }

    var body: some View {
        if items.isEmpty {
            ContentUnavailableView("Nothing Here Yet", systemImage: "tray")
        } else {
            CardList(items: Array(items), selection: $selection, separatesPinned: true,
                     loadMore: items.count >= limit ? loadMore : nil)
        }
    }
}

/// The edge panel's cards, in a column. Click selects, double-click or Return copies, arrows move the selection.
private struct CardList: View {
    let items: [ClipItem]
    @Binding var selection: NSManagedObjectID?
    var separatesPinned = false
    var loadMore: (() -> Void)?
    @EnvironmentObject private var store: ClipStore

    var body: some View {
        // Light separator between the pinned block and the rest.
        let firstUnpinned = separatesPinned && items.first?.isPinned == true ? items.first { !$0.isPinned }?.objectID : nil
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(items, id: \.objectID) { item in
                            if item.objectID == firstUnpinned {
                                Divider().padding(.horizontal, 6)
                            }
                            LibraryCard(item: item, contentWidth: geometry.size.width - 36, selection: $selection)
                                .id(item.objectID)
                        }
                        if let loadMore {
                            Button("Load More", action: loadMore)
                                .padding(.vertical, 4)
                        }
                    }
                    .padding(10)
                }
                // Also brings an item revealed from the edge panel into view.
                .onChange(of: selection) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(.upArrow) { move(by: -1) }
                .onKeyPress(.downArrow) { move(by: 1) }
                .onKeyPress(.return) {
                    guard let item = items.first(where: { $0.objectID == selection }) else { return .ignored }
                    store.copyToPasteboard(item)
                    return .handled
                }
            }
        }
    }

    private func move(by offset: Int) -> KeyPress.Result {
        guard !items.isEmpty else { return .ignored }
        let current = items.firstIndex { $0.objectID == selection }
        let index = min(max((current ?? (offset > 0 ? -1 : items.count)) + offset, 0), items.count - 1)
        selection = items[index].objectID
        return .handled
    }
}

private struct LibraryCard: View {
    @ObservedObject var item: ClipItem
    let contentWidth: CGFloat
    @Binding var selection: NSManagedObjectID?
    @EnvironmentObject private var store: ClipStore
    @State private var isHovered = false

    var body: some View {
        ClipCard(item: item, contentWidth: max(contentWidth, 120), isHovered: isHovered, isSelected: selection == item.objectID)
            .onTapGesture { selection = item.objectID }
            // Simultaneous, so selecting does not wait to see whether a second click follows.
            .simultaneousGesture(TapGesture(count: 2).onEnded { store.copyToPasteboard(item) })
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .contextMenu {
                ItemActions(item: item) {
                    if selection == item.objectID { selection = nil }
                }
            }
    }
}

/// Shared between the context menu and the detail toolbar.
struct ItemActions: View {
    @ObservedObject var item: ClipItem
    var onDelete: () -> Void = {}
    @EnvironmentObject private var store: ClipStore

    var body: some View {
        Button { store.copyToPasteboard(item) } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }
        if item.kind != .snippet {
            Button { store.togglePin(item) } label: {
                Label(item.isPinned ? "Unpin" : "Pin", systemImage: item.isPinned ? "pin.slash" : "pin")
            }
        }
        if item.kind == .text {
            Button { store.saveAsSnippet(item) } label: {
                Label("Save as Snippet", systemImage: "chevron.left.forwardslash.chevron.right")
            }
        }
        Button(role: .destructive) {
            onDelete()
            store.delete(item)
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}
