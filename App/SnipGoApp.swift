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
            Button("結束 SnipGo", systemImage: "power") { NSApp.terminate(nil) }
        }
    }
}
