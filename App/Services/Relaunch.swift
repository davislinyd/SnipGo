import AppKit

enum Relaunch {
    /// 等目前的程序結束才開新的，避免兩個實例同時註冊全域快捷鍵。
    /// 要用 -n：程序剛結束時 LaunchServices 可能還認為它在執行，只送重開事件而失敗（-600）。
    static func now() {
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
