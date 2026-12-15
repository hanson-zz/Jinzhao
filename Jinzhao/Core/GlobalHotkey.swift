import AppKit
import Carbon

/// 系统级快捷键。Carbon 热键不需要输入监控权限。
/// ⌥Space 打开全局启动器；⌥⇧J 唤出今日便签。
final class JZGlobalHotkey {
    static let shared = JZGlobalHotkey()
    private var launcherHotkey: EventHotKeyRef?
    private var stickyHotkey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private init() {}

    func install() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let readStatus = GetEventParameter(
                event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil,
                UInt32(MemoryLayout<EventHotKeyID>.size), nil, &identifier
            )
            guard readStatus == noErr, identifier.signature == OSType(0x4A5A484F) else {
                return OSStatus(eventNotHandledErr)
            }
            let notification: Notification.Name
            switch identifier.id {
            case 1: notification = .jinzhaoQuickLaunch
            case 2: notification = .jinzhaoShowFloatingToday
            default: return OSStatus(eventNotHandledErr)
            }
            let pressedID = identifier.id
            DispatchQueue.main.async {
                // 便签走独立唤出通道；避免无条件激活主窗口。
                if pressedID == 1 {
                    NSApp.activate(ignoringOtherApps: true)
                }
                NotificationCenter.default.post(name: notification, object: nil)
            }
            return noErr
        }, 1, &spec, nil, &handler)
        guard status == noErr else { return }

        let launcherID = EventHotKeyID(signature: OSType(0x4A5A484F), id: 1)
        let launcherStatus = RegisterEventHotKey(
            UInt32(kVK_Space), UInt32(optionKey), launcherID,
            GetApplicationEventTarget(), 0, &launcherHotkey
        )
        if launcherStatus != noErr {
            NSLog("Jinzhao: Option+Space shortcut unavailable (code %d)", launcherStatus)
        }

        let stickyID = EventHotKeyID(signature: OSType(0x4A5A484F), id: 2)
        let stickyStatus = RegisterEventHotKey(
            UInt32(kVK_ANSI_J), UInt32(optionKey | shiftKey), stickyID,
            GetApplicationEventTarget(), 0, &stickyHotkey
        )
        if stickyStatus != noErr {
            NSLog("Jinzhao: Option+Shift+J shortcut unavailable (code %d)", stickyStatus)
        }
    }

    deinit {
        if let launcherHotkey { UnregisterEventHotKey(launcherHotkey) }
        if let stickyHotkey { UnregisterEventHotKey(stickyHotkey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
