import SnipGoCore
import SwiftUI

@main
struct SnipGoApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("SnipGo", systemImage: "camera.viewfinder") {
            MenuContent(coordinator: delegate.coordinator)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = CaptureCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        coordinator.start()
    }

    /// 執行中再次開啟 App（Finder、Spotlight）時打開設定；選單列圖示被系統隱藏時也找得到。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        coordinator.showShortcutSettings()
        return false
    }
}

struct MenuContent: View {
    let coordinator: CaptureCoordinator

    var body: some View {
        // 快捷鍵由 HotKeyCenter 全域註冊，這裡只供顯示。
        Section {
            Button(CaptureAction.selection.title, systemImage: "rectangle.dashed") { coordinator.captureSelection() }
                .keyboardShortcut(coordinator.shortcut(.selection))
            Button(CaptureAction.fullScreen.title, systemImage: "display") { coordinator.captureFullScreen() }
                .keyboardShortcut(coordinator.shortcut(.fullScreen))
            ForEach(coordinator.hotKeyErrors, id: \.self) { Label($0, systemImage: "exclamationmark.triangle") }
        }
        Section {
            Button("快捷鍵設定…", systemImage: "keyboard") { coordinator.showShortcutSettings() }
            Button("存檔資料夾…", systemImage: "folder") { FileSaver.chooseFolder() }
            Button("螢幕錄製權限…", systemImage: "lock.shield") { PermissionGate.showGuide() }
        }
        Section {
            Text(Self.version)
            Button("結束 SnipGo", systemImage: "power") { NSApp.terminate(nil) }
        }
    }

    // 例如「SnipGo 0.1.0 (6 · d035848)」；建置號與 commit 由 project.yml 的 Stamp Version 寫入。
    private static let version: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let commit = info["SnipGoCommit"] as? String ?? "?"
        return "SnipGo \(short) (\(build) · \(commit))"
    }()
}

private extension View {
    func keyboardShortcut(_ shortcut: Shortcut) -> some View {
        keyboardShortcut(shortcut.keyEquivalent, modifiers: shortcut.eventModifiers)
    }
}
