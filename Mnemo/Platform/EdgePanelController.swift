import AppKit
import SwiftUI

enum PanelEdge: String, CaseIterable, Identifiable {
    case left, right

    var id: String { rawValue }
}

@MainActor
final class EdgePanelState: ObservableObject {
    /// The window is at its open size and the panel content exists.
    @Published var isOpen = false
    /// The content is slid into view. It trails `isOpen` on opening and leads it on closing.
    @Published var isPresented = false
    @Published var edge = UserDefaults.standard.panelEdge
}

/// Owns the notch-like tab on the screen edge and the side panel it expands into.
/// A single borderless panel is resized between the two states, so nothing covers the screen while collapsed.
@MainActor
final class EdgePanelController {
    static let shared = EdgePanelController()
    static let tabSize = NSSize(width: 14, height: 96)
    static let openWidth: CGFloat = 360
    private static let maxOpenHeight: CGFloat = 720
    private static let closeDelay: TimeInterval = 0.45
    static let slideDuration: TimeInterval = 0.22

    let state = EdgePanelState()
    private var panel: Panel?
    private var clickMonitor: Any?
    private var pendingClose: DispatchWorkItem?
    private var finishClose: DispatchWorkItem?
    private var didRequestAccess = false

    func install(store: ClipStore) {
        guard panel == nil else { return }
        let panel = Panel(contentRect: frame(open: false), styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false

        let root = EdgePanelView()
            .environment(\.managedObjectContext, store.context)
            .environmentObject(store)
            .environmentObject(state)
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]

        let container = TrackingView(frame: NSRect(origin: .zero, size: Self.tabSize))
        hosting.frame = container.bounds
        container.addSubview(hosting)
        container.onEnter = { [weak self] in self?.mouseEntered() }
        container.onExit = { [weak self] in self?.scheduleClose() }
        container.onClick = { [weak self] in self?.open(makeKey: true) }
        panel.contentView = container
        panel.orderFrontRegardless()
        self.panel = panel

        let center = NotificationCenter.default
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reposition() }
        }
        center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.edgeSettingChanged() }
        }
    }

    func toggle() {
        if state.isOpen { close() } else { open(makeKey: true) }
    }

    // The window itself is never animated: resizing it while SwiftUI lays the content out again made text
    // spill outside the glass. It jumps to its open size, and the content slides in and out inside it.

    /// `makeKey` gives the search field keyboard focus. Hover-opening leaves the focus with the user's app.
    func open(makeKey: Bool) {
        guard let panel else { return }
        pendingClose?.cancel()
        finishClose?.cancel()
        finishClose = nil
        if !state.isOpen {
            state.isOpen = true
            (panel.contentView as? TrackingView)?.capturesClicks = false
            panel.setFrame(frame(open: true), display: true)
        }
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in self?.close(completion: nil) }
            }
        }
        // On the next turn, so the content is first laid out off screen and then animates in.
        DispatchQueue.main.async { [state] in
            if state.isOpen { state.isPresented = true }
        }
        if makeKey { panel.makeKey() }
    }

    func close(completion: (@MainActor @Sendable () -> Void)? = nil) {
        guard let panel, state.isOpen, finishClose == nil else {
            completion?()
            return
        }
        pendingClose?.cancel()
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        state.isPresented = false
        let finish = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.finishClose = nil
            self.state.isOpen = false
            (panel.contentView as? TrackingView)?.capturesClicks = true
            panel.setFrame(self.frame(open: false), display: true)
            if panel.isKeyWindow {
                // Taking the panel off screen for an instant is what hands the keyboard back to the user's app.
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
            completion?()
        }
        finishClose = finish
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.slideDuration, execute: finish)
    }

    /// Closes the panel and pastes the current clipboard into the app the user was working in.
    /// Without the Accessibility permission the item is only copied, and the system prompt is shown once.
    func pasteIntoFrontApp() {
        guard AutoPaste.isTrusted else {
            if !didRequestAccess {
                didRequestAccess = true
                AutoPaste.requestAccess()
            }
            return
        }
        close {
            // Leave the front app a moment to become key again before the keystroke arrives.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { AutoPaste.paste() }
        }
    }

    private func mouseEntered() {
        pendingClose?.cancel()
        if !state.isOpen, UserDefaults.standard.openOnHover { open(makeKey: false) }
    }

    private func scheduleClose() {
        guard state.isOpen, finishClose == nil else { return }
        pendingClose?.cancel()
        let work = DispatchWorkItem { [weak self] in
            // Resizing fires spurious exit events, so trust the pointer position rather than the event.
            guard let self, let panel = self.panel, !panel.frame.contains(NSEvent.mouseLocation) else { return }
            self.close()
        }
        pendingClose = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.closeDelay, execute: work)
    }

    private func edgeSettingChanged() {
        let edge = UserDefaults.standard.panelEdge
        guard edge != state.edge else { return }
        state.edge = edge
        reposition()
    }

    private func reposition() {
        panel?.setFrame(frame(open: state.isOpen), display: true)
    }

    private func frame(open: Bool) -> NSRect {
        guard let screen = NSScreen.screens.first else { return NSRect(origin: .zero, size: Self.tabSize) }
        // visibleFrame keeps the tab clear of the Dock and menu bar.
        let visible = screen.visibleFrame
        let size = open ? NSSize(width: Self.openWidth, height: min(Self.maxOpenHeight, visible.height - 40)) : Self.tabSize
        let x = state.edge == .left ? visible.minX : visible.maxX - size.width
        return NSRect(x: x, y: visible.midY - size.height / 2, width: size.width, height: size.height)
    }

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
    }
}

/// Reports hover for the whole panel even while another app is active, and takes the click on the collapsed tab.
private final class TrackingView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    var onClick: (() -> Void)?
    var capturesClicks = true

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        capturesClicks ? self : super.hitTest(point)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if capturesClicks { onClick?() } else { super.mouseDown(with: event) }
    }
}
