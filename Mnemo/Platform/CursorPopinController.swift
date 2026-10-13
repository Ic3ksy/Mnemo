import AppKit
import SwiftUI

@MainActor
final class CursorPopinState: ObservableObject {
    /// The window is on screen and the content exists.
    @Published var isOpen = false
    /// The content is faded in. It trails `isOpen` on opening and leads it on closing.
    @Published var isPresented = false
    /// Corner of the popin that sits at the pointer; it grows out of that corner.
    @Published var anchor = UnitPoint.topLeading
}

/// Owns the small popin the global shortcut opens at the pointer, like a context menu.
@MainActor
final class CursorPopinController {
    static let shared = CursorPopinController()
    static let size = NSSize(width: 340, height: 440)
    /// Transparent border of the window, so the glass shadow is not cut off.
    static let margin: CGFloat = 20
    static let fadeDuration: TimeInterval = 0.14

    let state = CursorPopinState()
    private var panel: Panel?
    private var clickMonitor: Any?
    private var finishClose: DispatchWorkItem?

    func install(store: ClipStore) {
        guard panel == nil else { return }
        let panel = Panel(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        // Covers what the click monitor cannot see: a click in one of Mnemo's own windows.
        panel.onResignKey = { [weak self] in self?.close() }

        let root = CursorPopinView()
            .environment(\.managedObjectContext, store.context)
            .environmentObject(store)
            .environmentObject(state)
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        panel.contentView = hosting
        self.panel = panel
    }

    func toggle() {
        if state.isOpen, finishClose == nil { close() } else { open() }
    }

    func open() {
        guard let panel else { return }
        finishClose?.cancel()
        finishClose = nil
        EdgePanelController.shared.close()
        let (frame, anchor) = placement()
        state.anchor = anchor
        panel.setFrame(frame, display: true)
        state.isOpen = true
        panel.orderFrontRegardless()
        panel.makeKey()
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in self?.close(completion: nil) }
            }
        }
        // On the next turn, so the content is first laid out hidden and then animates in.
        DispatchQueue.main.async { [state] in
            if state.isOpen { state.isPresented = true }
        }
    }

    func close(completion: (@MainActor @Sendable () -> Void)? = nil) {
        guard let panel, state.isOpen, finishClose == nil else {
            completion?()
            return
        }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        state.isPresented = false
        let finish = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.finishClose = nil
            self.state.isOpen = false
            // Taking the panel off screen is what hands the keyboard back to the user's app.
            panel.orderOut(nil)
            completion?()
        }
        finishClose = finish
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fadeDuration, execute: finish)
    }

    /// Window frame and the corner of the popin that touches the pointer. The popin hangs below and to the
    /// right of the pointer, and flips to the other side where the screen leaves no room.
    private func placement() -> (NSRect, UnitPoint) {
        let pointer = NSEvent.mouseLocation
        let size = Self.size
        guard let visible = (NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main)?.visibleFrame else {
            return (NSRect(origin: pointer, size: size), .topLeading)
        }
        let opensLeft = pointer.x + size.width > visible.maxX
        let opensUp = pointer.y - size.height < visible.minY
        let x = opensLeft ? pointer.x - size.width : pointer.x
        let y = opensUp ? pointer.y : pointer.y - size.height
        let origin = NSPoint(x: max(visible.minX, min(x, visible.maxX - size.width)),
                             y: max(visible.minY, min(y, visible.maxY - size.height)))
        let frame = NSRect(origin: origin, size: size).insetBy(dx: -Self.margin, dy: -Self.margin)
        return (frame, UnitPoint(x: opensLeft ? 1 : 0, y: opensUp ? 1 : 0))
    }

    private final class Panel: NSPanel {
        var onResignKey: (() -> Void)?

        override var canBecomeKey: Bool { true }

        override func resignKey() {
            super.resignKey()
            onResignKey?()
        }
    }
}
