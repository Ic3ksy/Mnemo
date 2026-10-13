import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Sends ⌘V to the frontmost app. macOS only allows this for apps the user has enabled under
/// Privacy & Security › Accessibility.
enum AutoPaste {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that leads the user to the Accessibility settings.
    static func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor private static var didRequestAccess = false

    /// Closes the window the item was picked in, then pastes into the app the user was working in.
    /// Without the Accessibility permission the item is only copied, and the system prompt is shown once.
    @MainActor
    static func paste(afterClosing close: (@escaping @MainActor @Sendable () -> Void) -> Void) {
        guard isTrusted else {
            if !didRequestAccess {
                didRequestAccess = true
                requestAccess()
            }
            return
        }
        close {
            // Leave the front app a moment to become key again before the keystroke arrives.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { paste() }
        }
    }

    static func paste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: keyDown)
            event?.flags = .maskCommand
            event?.post(tap: .cgSessionEventTap)
        }
    }
}
