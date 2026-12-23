import AppKit
import ScreenCaptureKit

enum PermissionGate {
    /// 啟動時的狀態；之後在系統設定開啟權限，同一程序內仍回傳 false。
    static var isGranted: Bool { CGPreflightScreenCaptureAccess() }

    /// 即時反映系統設定的開關：未授權時取內容會失敗。
    static func probe() async -> Bool {
        (try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)) != nil
    }

    static func openSettings() {
        // 讓 SnipGo 出現在系統設定的清單中。
        CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
