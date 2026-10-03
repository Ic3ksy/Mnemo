import CoreData
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct ContentView: View {
    @EnvironmentObject private var store: ClipStore
    @Environment(\.managedObjectContext) private var context
    @State private var filter: LibraryFilter? = .history
    @State private var selection: NSManagedObjectID?
    @State private var query = ""
    #if os(iOS)
    @State private var showingSettings = false
    #endif

    var body: some View {
        NavigationSplitView {
            List(LibraryFilter.allCases, selection: $filter) { filter in
                Label(filter.title, systemImage: filter.symbol).tag(filter)
            }
            .navigationTitle("Mnemo")
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 150, ideal: 170)
            #endif
        } content: {
            ItemListView(filter: filter ?? .history, query: query, selection: $selection)
                .navigationTitle((filter ?? .history).title)
                #if os(macOS)
                .navigationSplitViewColumnWidth(min: 260, ideal: 320)
                #endif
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
        #if os(iOS)
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                SettingsView()
                    .navigationTitle("Settings")
                    .toolbar { Button("Done") { showingSettings = false } }
            }
        }
        #endif
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button(action: newSnippet) {
                Label("New Snippet", systemImage: "plus")
            }
        }
        #if os(iOS)
        // iOS apps cannot watch the clipboard in the background, so capture is explicit there.
        ToolbarItem(placement: .primaryAction) {
            Button(action: captureClipboard) {
                Label("Save Clipboard", systemImage: "doc.on.clipboard")
            }
        }
        ToolbarItem(placement: .secondaryAction) {
            Button { showingSettings = true } label: {
                Label("Settings", systemImage: "gear")
            }
        }
        #endif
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

    #if os(iOS)
    private func captureClipboard() {
        let pasteboard = UIPasteboard.general
        var item: ClipItem?
        if let string = pasteboard.string {
            item = store.addText(string)
        } else if let data = pasteboard.image?.pngData() {
            item = store.addImage(data)
        }
        if let item { selection = item.objectID }
    }
    #endif
}
