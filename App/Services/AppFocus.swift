import AppKit

/// 需要鍵盤的畫面（標註舞台、文字編輯視窗）開啟時取得焦點，結束後交回原本的 App。
enum AppFocus {
    private static var previous: NSRunningApplication?

    /// SnipGo 已在前景時沿用先前記下的 App。
    static func take() {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { previous = front }
        NSApp.activate()
    }

    static func giveBack() {
        guard let app = previous, !app.isTerminated else { return }
        NSApp.yieldActivation(to: app)
        app.activate()
    }
}
