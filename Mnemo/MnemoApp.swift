import SwiftUI

@main
struct MnemoApp: App {
    @StateObject private var store = ClipStore.shared
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Mnemo lives in the edge panel and the popin; this scene only backs the standard ⌘, shortcut.
        Settings {
            SettingsView()
                .environmentObject(store)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var monitor: ClipboardMonitor?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = ClipStore.shared
        store.start()
        monitor = ClipboardMonitor(store: store)
        monitor?.start()

        EdgePanelController.shared.install(store: store)
        CursorPopinController.shared.install(store: store)
        HotKey.shared.handler = { CursorPopinController.shared.toggle() }
        HotKey.shared.register()
    }

    // Capture continues from the edge panel after the library window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
