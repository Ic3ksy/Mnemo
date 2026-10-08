import CoreData
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ClipStore
    @Environment(\.managedObjectContext) private var context
    @State private var filter: LibraryFilter? = .history
    @State private var selection: NSManagedObjectID?
    @State private var query = ""

    var body: some View {
        NavigationSplitView {
            List(LibraryFilter.allCases, selection: $filter) { filter in
                Label {
                    Text(filter.title)
                } icon: {
                    // History's own colour is the text colour, which a white symbol would vanish on.
                    IconBadge(symbol: filter.symbol, color: filter == .history ? .gray : filter.color, size: 22)
                }
                .tag(filter)
            }
            .navigationTitle("Mnemo")
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
        } content: {
            ItemListView(filter: filter ?? .history, query: query, selection: $selection)
                .navigationTitle((filter ?? .history).title)
                .navigationSplitViewColumnWidth(min: 300, ideal: 340)
                .toolbar { toolbar }
        } detail: {
            if let selection, let item = try? context.existingObject(with: selection) as? ClipItem, !item.isDeleted {
                ItemDetailView(item: item, onDelete: { self.selection = nil })
                    .id(selection)
            } else {
                ContentUnavailableView("No Selection", systemImage: "doc.on.clipboard",
                                       description: Text("Copy something, or pick an item from the list."))
            }
        }
        .searchable(text: $query, prompt: "Search by meaning or keyword")
        .onReceive(store.$revealRequest) { id in
            guard let id else { return }
            show(id)
            store.revealRequest = nil
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button(action: newSnippet) {
                Label("New Snippet", systemImage: "plus")
            }
        }
    }

    private func newSnippet() {
        show(store.newSnippet().objectID)
    }

    private func show(_ id: NSManagedObjectID) {
        let kind = (try? context.existingObject(with: id) as? ClipItem)?.kind
        query = ""
        filter = kind == .snippet ? .snippets : .history
        selection = id
    }
}
