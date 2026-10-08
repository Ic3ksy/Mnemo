import SwiftUI

struct ItemDetailView: View {
    @ObservedObject var item: ClipItem
    var onDelete: () -> Void
    @EnvironmentObject private var store: ClipStore

    private static let cardShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        VStack(spacing: 12) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Same card as in the edge panel: faint fill, hairline in the kind's colour.
                .background(.primary.opacity(0.04), in: Self.cardShape)
                .overlay(Self.cardShape.strokeBorder(item.kindColor.opacity(0.3)))
                .clipShape(Self.cardShape)
        }
        .padding(16)
        // A wash of the kind's colour gives the glass header something to pick up.
        .background {
            LinearGradient(colors: [item.kindColor.opacity(0.14), .clear], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        }
        .toolbar {
            ToolbarItemGroup {
                ItemActions(item: item, onDelete: onDelete)
            }
        }
        .onDisappear { store.commitEdits(to: item) }
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .image: imageDetail
        case .link: linkDetail
        case .text: CodeTextView(text: .constant(item.text ?? ""), language: item.codeLanguage ?? .plain, isEditable: false)
        case .snippet: snippetEditor
        case .files: filesDetail
        case .audio: audioDetail
        }
    }

    /// What the entry is, where it came from and when; a snippet's title and language are edited here.
    private var header: some View {
        HStack(spacing: 12) {
            IconBadge(symbol: item.kindSymbol, color: item.kindColor, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                if item.kind == .snippet {
                    TextField("Title", text: binding(\.title))
                        .textFieldStyle(.plain)
                        .font(.title3.weight(.semibold))
                } else {
                    Text(item.displayTitle)
                        .font(.title3.weight(.semibold))
                        .truncationMode(.middle)
                }
                HStack(spacing: 5) {
                    Text(item.kindTitle)
                    if let source = item.sourceApp {
                        Text("·")
                        if let icon = AppIconCache.icon(for: item.sourceBundleID) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 14, height: 14)
                        }
                        Text(source)
                    }
                    if let date = item.createdAt {
                        Text("·")
                        Text(date, format: .dateTime.day().month().year().hour().minute())
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if item.isPinned {
                Image(systemName: "pin.fill").foregroundStyle(.orange)
            }
            if item.kind == .snippet {
                languagePicker
            } else if let language = item.codeLanguage, language != .plain {
                Text(language.displayName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(item.kindColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(item.kindColor.opacity(0.16), in: Capsule())
            }
        }
        .padding(12)
        .panelGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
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
        .scrollContentBackground(.hidden)
    }

    private var filesDetail: some View {
        List(item.filePaths, id: \.self) { path in
            let exists = FileManager.default.fileExists(atPath: path)
            VStack(alignment: .leading, spacing: 2) {
                Label((path as NSString).lastPathComponent, systemImage: exists ? "doc" : "questionmark.folder")
                Text(exists ? path : String(localized: "No longer at \(path)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .scrollContentBackground(.hidden)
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

    private var languagePicker: some View {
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

    private var snippetEditor: some View {
        CodeTextView(text: binding(\.text), language: item.codeLanguage ?? .plain)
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
