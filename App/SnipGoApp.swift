import SnipGoCore
import SwiftUI

@main
struct SnipGoApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(coordinator: delegate.coordinator, updater: delegate.updater)
        } label: {
            Image(nsImage: Updater.menuBarIcon(badged: delegate.updater.pendingVersion != nil))
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = CaptureCoordinator()
    // 每天自動檢查一次（Info.plist 的 SUEnableAutomaticChecks），有新版時詢問是否安裝。
    let updater = Updater()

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
    let updater: Updater
    @State private var language = AppLanguage.current
    @AppStorage(SpeedDialController.lifetimeKey) private var dialSeconds = SpeedDialController.defaultLifetime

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
            Picker("縮圖卡片停留時間", systemImage: "timer", selection: $dialSeconds) {
                ForEach(SpeedDialController.lifetimeRange, id: \.self) { Text("\($0) 秒") }
            }
            .pickerStyle(.menu)
            Button("螢幕錄製權限…", systemImage: "lock.shield") { PermissionGate.showGuide() }
            // 語言名稱一律顯示原文。
            Picker("語言", systemImage: "globe", selection: $language) {
                Text("跟隨系統").tag(AppLanguage.system)
                Text(verbatim: "English").tag(AppLanguage.english)
                Text(verbatim: "繁體中文").tag(AppLanguage.chinese)
            }
            .pickerStyle(.menu)
            .onChange(of: language) { AppLanguage.select(language) }
            if let version = updater.pendingVersion {
                Button("安裝新版本 \(version)…", systemImage: "arrow.down.circle") { updater.checkForUpdates() }
            } else {
                Button("檢查更新…", systemImage: "arrow.triangle.2.circlepath") { updater.checkForUpdates() }
            }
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
