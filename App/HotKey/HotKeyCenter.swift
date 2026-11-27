import Carbon.HIToolbox

/// Carbon 全域快捷鍵：公開 API，不需要輔助使用權限。生命週期與 App 相同，不提供解除註冊。
final class HotKeyCenter {
    private var actions: [UInt32: () -> Void] = [:]
    private var isHandlerInstalled = false

    func register(keyCode: Int, modifiers: Int, action: @escaping () -> Void) -> Bool {
        guard installHandler() else { return false }
        let id = UInt32(actions.count + 1)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x534E_4750, id: id),
            GetApplicationEventTarget(), 0, &reference)
        guard status == noErr else { return false }
        actions[id] = action
        return true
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
