import SwiftUI

/// Third-party components shipped inside the app, with the licence notices they require.
struct AcknowledgementsView: View {
    @Environment(\.dismiss) private var dismiss

    private struct Component: Identifiable {
        let id: String
        let name: String
        let use: String
        let notice: String
        let license: String
        let licenseFile: String
    }

    private static let components = [
        Component(id: "text",
                  name: "clip-ViT-B-32-multilingual-v1",
                  use: String(localized: "Understands search queries in many languages, to find pictures by what they show."),
                  notice: String(localized: "By the Sentence-Transformers project (Nils Reimers and Iryna Gurevych, UKP Lab). Modified for Mnemo: converted to Core ML and quantized to 8 bits."),
                  license: "Apache License 2.0",
                  licenseFile: "License-Apache-2.0"),
        Component(id: "image",
                  name: "CLIP ViT-B/32",
                  use: String(localized: "Describes copied pictures so they can be searched."),
                  notice: String(localized: "Copyright © 2021 OpenAI. Modified for Mnemo: converted to Core ML and quantized to 8 bits."),
                  license: "MIT License",
                  licenseFile: "License-MIT-OpenAI-CLIP"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Mnemo includes the following machine-learning models. They run entirely on this Mac.")
                        .foregroundStyle(.secondary)
                    ForEach(Self.components) { component in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(component.name).font(.headline)
                            Text(component.use)
                            Text(component.notice)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            DisclosureGroup(component.license) {
                                Text(Self.licenseText(component.licenseFile))
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 6)
                            }
                        }
                    }
                }
                .padding(20)
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 480)
    }

    private static func licenseText(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return String(localized: "Licence text unavailable.") }
        return text
    }
}
