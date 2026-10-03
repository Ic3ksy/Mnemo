import SwiftUI
#if os(macOS)
import ServiceManagement
#endif

struct SettingsView: View {
    @EnvironmentObject private var store: ClipStore
    @AppStorage(SettingsKey.retentionDays) private var retentionDays = SettingsDefault.retentionDays
    @AppStorage(SettingsKey.maxItems) private var maxItems = SettingsDefault.maxItems
    @AppStorage(SettingsKey.captureImages) private var captureImages = true
    @AppStorage(SettingsKey.capturePaused) private var capturePaused = false
    @AppStorage(SettingsKey.iCloudSync) private var iCloudSync = true
    @State private var confirmingClear = false
    #if os(macOS)
    @AppStorage(SettingsKey.panelEdge) private var panelEdge = PanelEdge.right
    @AppStorage(SettingsKey.openOnHover) private var openOnHover = true
    @AppStorage(SettingsKey.pasteOnClick) private var pasteOnClick = true
    @State private var accessibilityGranted = AutoPaste.isTrusted
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    #endif

    var body: some View {
        Form {
            #if os(macOS)
            Section("Panel") {
                Picker("Screen edge", selection: $panelEdge) {
                    Text("Left").tag(PanelEdge.left)
                    Text("Right").tag(PanelEdge.right)
                }
                .pickerStyle(.segmented)
                Toggle("Open when the pointer touches the tab", isOn: $openOnHover)
                Text("Click the tab or press ⌃⌥⌘V to open the panel with the search field focused.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Paste into the active app when clicking an item", isOn: $pasteOnClick)
                if pasteOnClick, !accessibilityGranted {
                    HStack {
                        Text("Pasting needs the Accessibility permission. Until it is granted, clicking only copies.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Settings…") { AutoPaste.openAccessibilitySettings() }
                    }
                }
            }
            #endif
            Section("History") {
                Picker("Keep history for", selection: $retentionDays) {
                    Text("1 day").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                    Text("Forever").tag(0)
                }
                Picker("Maximum items", selection: $maxItems) {
                    Text("100").tag(100)
                    Text("500").tag(500)
                    Text("1,000").tag(1000)
                    Text("5,000").tag(5000)
                    Text("Unlimited").tag(0)
                }
                Text("Pinned items and snippets are never removed automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Clear History…", role: .destructive) { confirmingClear = true }
            }
            #if os(macOS)
            Section("Capture") {
                Toggle("Capture images", isOn: $captureImages)
                Toggle("Pause capture", isOn: $capturePaused)
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Text("Content marked as confidential by password managers is never recorded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #endif
            Section("iCloud") {
                Toggle("Sync with iCloud", isOn: $iCloudSync)
                    .disabled(!Persistence.cloudSyncAvailable)
                Text(syncStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Privacy") {
                Text("Search runs entirely on this device. Mnemo never sends your clipboard to any server other than your own iCloud account.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        #if os(macOS)
        // The permission is granted in System Settings, so re-check whenever Mnemo comes back to the front.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityGranted = AutoPaste.isTrusted
        }
        #endif
        .onChange(of: retentionDays) { store.purge() }
        .onChange(of: maxItems) { store.purge() }
        .confirmationDialog("Delete all unpinned history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) { store.clearHistory() }
        } message: {
            Text("Pinned items and snippets are kept.")
        }
        #if os(macOS)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        #endif
    }

    private var syncStatus: String {
        if !Persistence.cloudSyncAvailable { return "iCloud sync is not available in this build." }
        if iCloudSync != store.persistence.cloudSyncActive { return "Restart Mnemo to apply this change." }
        return iCloudSync ? "Your history and snippets sync across your Mac, iPhone and iPad." : "Data stays on this device only."
    }
}
