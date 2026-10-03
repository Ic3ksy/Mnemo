#if os(macOS)
import AppKit
import Carbon.HIToolbox

/// Global ⌃⌥⌘V shortcut. Carbon hot keys work inside the sandbox and need no extra permission.
final class HotKey {
    static let shared = HotKey()
    var handler: (() -> Void)?
    private var reference: EventHotKeyRef?

    func register() {
        guard reference == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            HotKey.shared.handler?()
            return noErr
        }, 1, &spec, nil, nil)
        let identifier = EventHotKeyID(signature: OSType(0x4D4E_454D), id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(cmdKey | optionKey | controlKey), identifier,
                            GetApplicationEventTarget(), 0, &reference)
    }
}
#endif
