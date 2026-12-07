import AppKit

enum PermissionGate {
    static var isGranted: Bool { CGPreflightScreenCaptureAccess() }

    static func showGuide() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(localized: "Snip Go 需要螢幕錄製權限")
        alert.informativeText = String(localized: "到「系統設定 → 隱私權與安全性 → 螢幕與系統音訊錄製」開啟 Snip Go，然後重新啟動 Snip Go。")
        alert.addButton(withTitle: String(localized: "打開系統設定"))
        alert.addButton(withTitle: String(localized: "稍後"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        // 讓 SnipGo 出現在系統設定的清單中。
        CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
