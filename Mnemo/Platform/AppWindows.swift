#if os(macOS)
import AppKit
import SwiftUI

/// Regular windows opened on demand. Mnemo has no Dock icon, so nothing opens at launch.
@MainActor
enum AppWindows {
    private static var library: NSWindow?
    private static var settings: NSWindow?

    static func showLibrary() {
        let store = ClipStore.shared
        if library == nil {
            let root = ContentView()
                .environment(\.managedObjectContext, store.context)
                .environmentObject(store)
                .frame(minWidth: 760, minHeight: 420)
            library = makeWindow(title: "Mnemo", root: root, style: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                 size: NSSize(width: 960, height: 600), autosaveName: "MnemoLibrary")
        }
        present(library)
    }

    static func showSettings() {
        if settings == nil {
            let root = SettingsView().environmentObject(ClipStore.shared)
            settings = makeWindow(title: "Mnemo Settings", root: root, style: [.titled, .closable], size: nil, autosaveName: nil)
        }
        present(settings)
    }

    private static func makeWindow(title: String, root: some View, style: NSWindow.StyleMask, size: NSSize?,
                                   autosaveName: String?) -> NSWindow {
        // The style must be final before SwiftUI installs its toolbar: it lays the content out under the
        // title bar, and without .fullSizeContentView the toolbar backdrop ends up on top of the content.
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size ?? .zero), styleMask: style,
                              backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: root)
        window.title = title
        window.isReleasedWhenClosed = false
        if let size { window.setContentSize(size) }
        window.center()
        if let autosaveName { window.setFrameAutosaveName(autosaveName) }
        return window
    }

    private static func present(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
#endif
