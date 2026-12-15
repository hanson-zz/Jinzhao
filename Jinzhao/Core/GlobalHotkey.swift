import AppKit
import Carbon

/// A system-wide Option+Space hotkey, registered through the Carbon hotkey API.
/// Unlike a key-event monitor, RegisterEventHotKey does not require Input Monitoring permission.
final class JZGlobalHotkey {
    static let shared = JZGlobalHotkey()
    private var hotkey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var stickyHotkey: EventHotKeyRef?
    private var stickyHandler: EventHandlerRef?
    private init() {}

    func install() {
        guard hotkey == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async {
                NSApp.activate(ignoringOtherApps: true)
                NotificationCenter.default.post(name: .jinzhaoQuickLaunch, object: nil)
            }
            return noErr
        }, 1, &spec, nil, &handler)
        guard status == noErr else { return }

        let identifier = EventHotKeyID(signature: OSType(0x4A5A484F), id: 1) // JZHO
        let result = RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey),
                                         identifier, GetApplicationEventTarget(), 0, &hotkey)
        if result != noErr {
            if let handler { RemoveEventHandler(handler) }
            handler = nil
            NSLog("Jinzhao: Option+Space global shortcut unavailable (code %d)", result)
        }

        // 独立的桌面便签快捷键：⌥⇧J。不依赖主窗口是否位于前台。
        var stickySpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                       eventKind: UInt32(kEventHotKeyPressed))
        let stickyStatus = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async {
                NSApp.activate(ignoringOtherApps: true)
                NotificationCenter.default.post(name: .jinzhaoShowFloatingToday, object: nil)
            }
            return noErr
        }, 1, &stickySpec, nil, &stickyHandler)
        guard stickyStatus == noErr else { return }

        let stickyID = EventHotKeyID(signature: OSType(0x4A5A484F), id: 2)
        let stickyResult = RegisterEventHotKey(UInt32(kVK_ANSI_J),
                                                UInt32(optionKey | shiftKey),
                                                stickyID, GetApplicationEventTarget(), 0,
                                                &stickyHotkey)
        if stickyResult != noErr {
            if let stickyHandler { RemoveEventHandler(stickyHandler) }
            stickyHandler = nil
            NSLog("Jinzhao: Option+Shift+J global shortcut unavailable (code %d)", stickyResult)
        }
    }

    deinit {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let stickyHotkey { UnregisterEventHotKey(stickyHotkey) }
        if let handler { RemoveEventHandler(handler) }
        if let stickyHandler { RemoveEventHandler(stickyHandler) }
    }
}
