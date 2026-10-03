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
        .contextMenu(forSelectionType: NSManagedObjectID.self) { ids in
            if let item = ids.first.flatMap(item(for:)) {
                ItemActions(item: item) { selection = nil }
            }
        } primaryAction: { ids in
            if let item = ids.first.flatMap(item(for:)) { store.copyToPasteboard(item) }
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
            List(selection: $selection) {
                ForEach(items, id: \.objectID) { item in
                    ItemRow(item: item).tag(item.objectID)
                }
            }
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
        // fetchLimit keeps large (and CloudKit-synced) libraries cheap to display.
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
            let firstUnpinned = items.first?.isPinned == true ? items.first { !$0.isPinned }?.objectID : nil
            List(selection: $selection) {
                ForEach(items, id: \.objectID) { item in
                    if item.objectID == firstUnpinned {
                        Divider()
                    }
                    ItemRow(item: item).tag(item.objectID)
                }
                if items.count >= limit {
                    Button("Load More", action: loadMore)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

struct ItemRow: View {
    @ObservedObject var item: ClipItem

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle)
                    .lineLimit(2)
                    .font(item.codeLanguage == nil ? .body : .system(.callout, design: .monospaced))
                HStack(spacing: 4) {
                    if item.isPinned {
                        Image(systemName: "pin.fill").foregroundStyle(.orange)
                    }
                    if item.kind == .files {
                        Text("\(item.filePaths.count) files")
                    }
                    if let language = item.codeLanguage, language != .plain {
                        Text(language.displayName)
                    }
                    if let source = item.sourceApp {
                        Text(source)
                    }
                    if let date = item.createdAt {
                        Text(date, format: .relative(presentation: .named))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var icon: some View {
        if item.kind != .text, let data = item.thumbnailData, let image = ImageCoding.cgImage(from: data) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            Image(systemName: item.kindSymbol)
                .font(.title3)
                .foregroundStyle(item.kindColor)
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
