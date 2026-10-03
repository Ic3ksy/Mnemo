import SwiftUI

@main
struct MnemoApp: App {
    @StateObject private var store = ClipStore.shared
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    var body: some Scene {
        #if os(macOS)
        // Mnemo lives in the edge panel; this scene only backs the standard ⌘, shortcut.
        Settings {
            SettingsView()
                .environmentObject(store)
        }
        #else
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, store.context)
                .environmentObject(store)
                .task { store.start() }
        }
        #endif
    }
}

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var monitor: ClipboardMonitor?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = ClipStore.shared
        store.start()
        monitor = ClipboardMonitor(store: store)
        monitor?.start()

        EdgePanelController.shared.install(store: store)
        HotKey.shared.handler = { EdgePanelController.shared.toggle() }
        HotKey.shared.register()
    }

    // Capture continues from the edge panel after the library window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
#endif
