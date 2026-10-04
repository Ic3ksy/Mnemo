import SwiftUI

struct ItemDetailView: View {
    @ObservedObject var item: ClipItem
    var onDelete: () -> Void
    @EnvironmentObject private var store: ClipStore

    var body: some View {
        Group {
            switch item.kind {
            case .image: imageDetail
            case .link: linkDetail
            case .text: CodeTextView(text: .constant(item.text ?? ""), language: item.codeLanguage ?? .plain, isEditable: false)
            case .snippet: snippetEditor
            case .files: filesDetail
            case .audio: audioDetail
            }
        }
        .toolbar {
            ToolbarItemGroup {
                ItemActions(item: item, onDelete: onDelete)
            }
        }
        .onDisappear { store.commitEdits(to: item) }
    }

    private var imageDetail: some View {
        VStack(spacing: 0) {
            if let data = item.imageData, let image = ImageCoding.cgImage(from: data) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let analysis = item.analysisText, !analysis.isEmpty {
                Divider()
                ScrollView {
                    Text(analysis)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .frame(maxHeight: 120)
            }
        }
    }

    private var audioDetail: some View {
        List(Array(MusicTrack.tracks(for: item).enumerated()), id: \.offset) { _, track in
            HStack(spacing: 12) {
                if let data = item.thumbnailData, let image = ImageCoding.cgImage(from: data) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name).font(.headline)
                    Text(track.subtitle).foregroundStyle(.secondary)
                }
                Spacer()
                if let duration = track.formattedDuration {
                    Text(duration).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    private var filesDetail: some View {
        List(item.filePaths, id: \.self) { path in
            let exists = FileManager.default.fileExists(atPath: path)
            VStack(alignment: .leading, spacing: 2) {
                Label((path as NSString).lastPathComponent, systemImage: exists ? "doc" : "questionmark.folder")
                Text(exists ? path : "No longer at \(path)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private var linkDetail: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let string = item.text?.trimmingCharacters(in: .whitespacesAndNewlines), let url = URL(string: string) {
                Link(destination: url) {
                    Label(url.host ?? string, systemImage: "safari")
                        .font(.title3)
                }
                Text(string)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }

    private var snippetEditor: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Title", text: binding(\.title))
                    .textFieldStyle(.plain)
                    .font(.headline)
                Picker("Language", selection: languageChoice) {
                    // nil is "guess from the content"; the label shows the current guess.
                    Text(item.isLanguageAutomatic ? "Auto · \((item.codeLanguage ?? .plain).displayName)" : "Auto-detect")
                        .tag(CodeLanguage?.none)
                    Divider()
                    ForEach(CodeLanguage.allCases) { Text($0.displayName).tag(CodeLanguage?.some($0)) }
                }
                .labelsHidden()
                .fixedSize()
            }
            .padding(10)
            Divider()
            CodeTextView(text: binding(\.text), language: item.codeLanguage ?? .plain)
        }
        // Autosave one second after the last edit.
        .task(id: "\(item.title ?? "")|\(item.language ?? "")|\(item.text ?? "")") {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            store.commitEdits(to: item)
        }
    }

    private var languageChoice: Binding<CodeLanguage?> {
        Binding(get: { item.isLanguageAutomatic ? nil : (item.codeLanguage ?? .plain) },
                set: { choice in
                    if let choice { item.codeLanguage = choice } else { item.detectLanguage() }
                })
    }

    private func binding(_ keyPath: ReferenceWritableKeyPath<ClipItem, String?>) -> Binding<String> {
        Binding(get: { item[keyPath: keyPath] ?? "" }, set: {
            item[keyPath: keyPath] = $0
            // Keep the guess in step with the code as it is typed or pasted.
            if keyPath == \ClipItem.text, item.isLanguageAutomatic { item.detectLanguage() }
        })
    }
}
