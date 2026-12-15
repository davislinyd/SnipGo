import AppKit
#if !APP_STORE
import Sparkle
#endif

/// Sparkle 更新器。選單列 App 沒有前景視窗，背景排程找到新版時若不是剛啟動或閒置中，
/// 不直接跳視窗（會被壓在其他 App 後面），改在選單列圖示加點、選單項目改為安裝新版（gentle reminder）。
/// App Store 版由 App Store 更新（Apple 不允許自行更新），只保留選單列圖示，pendingVersion 恆為 nil。
@Observable
final class Updater: NSObject {
    /// 等使用者處理的新版本號；nil 表示沒有提醒。
    private(set) var pendingVersion: String?
#if !APP_STORE
    @ObservationIgnored private var controller: SPUStandardUpdaterController?

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
    }

    /// 有待處理的新版時，Sparkle 會把它的更新視窗帶到最前面。
    func checkForUpdates() { controller?.checkForUpdates(nil) }
#endif

    /// 選單列圖示；有待處理的新版時右上角加一個點。
    static func menuBarIcon(badged: Bool) -> NSImage {
        let base = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Snip Go")!
        guard badged else { return base }
        let image = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            let dot = NSRect(x: rect.maxX - 6, y: rect.maxY - 6, width: 6, height: 6)
            // 先挖掉點周圍一圈，點才不會和取景框的角黏在一起。
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = String(localized: "Snip Go（有新版本）")
        return image
    }
}

#if !APP_STORE
extension Updater: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate { pendingVersion = update.displayVersionString }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) { pendingVersion = nil }

    func standardUserDriverWillFinishUpdateSession() { pendingVersion = nil }
}
#endif
