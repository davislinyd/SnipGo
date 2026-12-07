import AppKit

/// 介面語言。存在 App 自己 domain 的 AppleLanguages，與「系統設定 → 一般 → 語言與地區 → App」共用同一個值。
enum AppLanguage: String, CaseIterable {
    case system, english = "en", chinese = "zh-Hant"

    private static let key = "AppleLanguages"

    /// 語言名稱一律顯示原文。
    var title: String {
        switch self {
        case .system: String(localized: "跟隨系統")
        case .english: "English"
        case .chinese: "繁體中文"
        }
    }

    /// 只看 App 自己的設定；`UserDefaults.array(forKey:)` 會讀到全域的語言清單。
    static var current: AppLanguage {
        let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        guard let code = (domain?[key] as? [String])?.first else { return .system }
        return allCases.first { $0 != .system && code.hasPrefix($0.rawValue) } ?? .system
    }

    /// 語系在啟動時決定，寫入後詢問是否重新啟動。
    static func select(_ language: AppLanguage) {
        guard language != current else { return }
        if language == .system {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set([language.rawValue], forKey: key)
        }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(localized: "重新啟動 Snip Go 後套用新語言")
        alert.addButton(withTitle: String(localized: "立即重新啟動"))
        alert.addButton(withTitle: String(localized: "稍後"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        relaunch()
    }

    /// 等目前的程序結束才開新的，避免兩個實例同時註冊全域快捷鍵。
    /// 要用 -n：程序剛結束時 LaunchServices 可能還認為它在執行，只送重開事件而失敗（-600）。
    private static func relaunch() {
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = [
            "-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.1; done; open -n "$2""#, "sh",
            "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundleURL.path(percentEncoded: false),
        ]
        do {
            try shell.run()
        } catch {
            Log.app.error("relaunch failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        NSApp.terminate(nil)
    }
}
