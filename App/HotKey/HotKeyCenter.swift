import Carbon.HIToolbox

/// Carbon 全域快捷鍵：公開 API，不需要輔助使用權限。全 App 共用一個實例，只安裝一個事件 handler。
final class HotKeyCenter {
    private var actions: [UInt32: () -> Void] = [:]
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var nextID: UInt32 = 1
    private var isHandlerInstalled = false

    /// 回傳供 `unregister` 使用的編號；失敗（例如已被其他 App 佔用）回傳 nil。
    func register(keyCode: Int, modifiers: Int, action: @escaping () -> Void) -> UInt32? {
        guard installHandler() else { return nil }
        let id = nextID
        nextID += 1
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x534E_4750, id: id),
            GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else { return nil }
        actions[id] = action
        references[id] = reference
        return id
    }

    func unregister(_ id: UInt32) {
        guard let reference = references.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(reference)
        actions[id] = nil
    }

    private func installHandler() -> Bool {
        guard !isHandlerInstalled else { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, userData in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, let userData else { return OSStatus(eventNotHandledErr) }
            let id = hotKeyID.id
            // Carbon 事件在主執行緒派送。
            MainActor.assumeIsolated {
                Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue().actions[id]?()
            }
            return noErr
        }
        isHandlerInstalled = InstallEventHandler(
            GetApplicationEventTarget(), callback, 1, &spec,
            Unmanaged.passUnretained(self).toOpaque(), nil) == noErr
        return isHandlerInstalled
    }
}
