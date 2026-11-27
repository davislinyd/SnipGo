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
        Button("框選／視窗截圖　⌘⇧2") { coordinator.captureSelection() }
        Button("全螢幕截圖　⌘⇧1") { coordinator.captureFullScreen() }
        ForEach(coordinator.hotKeyErrors, id: \.self) { Text($0) }
        Divider()
        Button("存檔資料夾…") { FileSaver.chooseFolder() }
        Button("螢幕錄製權限…") { PermissionGate.showGuide() }
        Button("結束 SnipGo") { NSApp.terminate(nil) }
    }
}
