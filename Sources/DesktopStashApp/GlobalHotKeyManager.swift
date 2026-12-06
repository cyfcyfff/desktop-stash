import Carbon
import DesktopStashCore
import Foundation

/// 基于 Carbon RegisterEventHotKey 的系统级全局快捷键管理器（免辅助功能权限）
@MainActor
final class GlobalHotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let hotKeyID = EventHotKeyID(signature: OSType(0x4453_5448), id: 1) // 'DSTH'
    private var onTrigger: (() -> Void)?

    private static weak var activeInstance: GlobalHotKeyManager?

    init(config: HotKeyConfig, onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
        Self.activeInstance = self
        installHandlerIfNeeded()
        register(config: config)
    }

    deinit {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    func updateHotKey(_ config: HotKeyConfig) {
        register(config: config)
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, eventRef, _ in
            guard let eventRef else { return noErr }
            var pressedID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &pressedID
            )
            if status == noErr && pressedID.signature == OSType(0x4453_5448) && pressedID.id == 1 {
                DispatchQueue.main.async {
                    GlobalHotKeyManager.activeInstance?.onTrigger?()
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )
    }

    private func register(config: HotKeyConfig) {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }

        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            config.keyCode,
            config.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &newRef
        )
        if status == noErr {
            hotKeyRef = newRef
        }
    }
}
