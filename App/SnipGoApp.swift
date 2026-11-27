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
}

struct MenuContent: View {
    let coordinator: CaptureCoordinator

    var body: some View {
        // 快捷鍵由 HotKeyCenter 全域註冊，這裡只供顯示。
        Section {
            Button("框選／視窗截圖", systemImage: "rectangle.dashed") { coordinator.captureSelection() }
                .keyboardShortcut("2", modifiers: [.command, .shift])
            Button("全螢幕截圖", systemImage: "display") { coordinator.captureFullScreen() }
                .keyboardShortcut("1", modifiers: [.command, .shift])
            ForEach(coordinator.hotKeyErrors, id: \.self) { Label($0, systemImage: "exclamationmark.triangle") }
        }
        Section {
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
