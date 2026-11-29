import AppKit
import Observation
@preconcurrency import ScreenCaptureKit
import SnipGoCore

@Observable
final class CaptureCoordinator {
    private(set) var hotKeyErrors: [String] = []
    private(set) var shortcuts = Dictionary(uniqueKeysWithValues: CaptureAction.allCases.map { ($0, $0.savedShortcut) })

    /// 定格與框選期間忽略新的截圖要求。
    private var isCapturing = false
    private let hotKeys = HotKeyCenter()
    @ObservationIgnored private var hotKeyIDs: [CaptureAction: UInt32] = [:]
    @ObservationIgnored private lazy var shortcutSettings = ShortcutSettingsController(coordinator: self)
    private let overlay = SelectionOverlayController()
    @ObservationIgnored private lazy var speedDial = SpeedDialController(hotKeys: hotKeys)
    private let editor = EditorController()
    private let textEditor = TextEditorController()
    private let clipboard = ClipboardWriter()
    /// 暫存的截圖（含標註），可在標註時貼上當子畫面。只留一張，新的取代舊的。
    private var stash: Backdrop?

    func start() {
        resumeHotKeys()
        Log.app.notice("launch: permission=\(PermissionGate.isGranted, privacy: .public) hotKeyErrors=\(self.hotKeyErrors.count, privacy: .public)")
        if !PermissionGate.isGranted { PermissionGate.showGuide() }
    }

    func captureSelection() {
        let started = ContinuousClock.now
        guard begin() else { return }
        let windows = ScreenCaptureService.selectableWindows()
        let excluded = speedDial.dismiss()
        Task {
            do {
                let content = try await ScreenCaptureService.shareableContent()
                let contentMS = started.elapsedMS
                let snapshots = try await ScreenCaptureService.captureDisplays(
                    NSScreen.screens, content: content, excluding: excluded)
                let captureMS = started.elapsedMS
                overlay.show(snapshots, windows: windows) { result in
                    self.handle(result, content: content)
                }
                CATransaction.flush()
                Log.app.notice("freeze: content=\(contentMS, privacy: .public)ms capture=\(captureMS, privacy: .public)ms overlay=\(started.elapsedMS, privacy: .public)ms displays=\(snapshots.count, privacy: .public) windows=\(windows.count, privacy: .public)")
            } catch {
                isCapturing = false
                fail(error)
            }
        }
    }

    func captureFullScreen() {
        let started = ContinuousClock.now
        guard let screen = NSScreen.underMouse, begin() else { return }
        let excluded = speedDial.dismiss()
        Task {
            do {
                let content = try await ScreenCaptureService.shareableContent()
                let snapshot = try await ScreenCaptureService.captureDisplay(
                    screen, content: content, excluding: excluded)
                isCapturing = false
                await deliver(snapshot.image, scale: snapshot.scale, at: snapshot.bounds.origin, since: started)
            } catch {
                isCapturing = false
                fail(error)
            }
        }
    }

    private func handle(_ result: SelectionResult, content: SCShareableContent) {
        let started = ContinuousClock.now
        isCapturing = false
        switch result {
        case .cancelled:
            break
        case .region(let snapshot, let pixelRect):
            guard let image = snapshot.image.cropping(to: pixelRect) else { return fail(CaptureError.noImage) }
            let origin = CGPoint(
                x: snapshot.bounds.minX + pixelRect.minX / snapshot.scale,
                y: snapshot.bounds.minY + pixelRect.minY / snapshot.scale)
            Task { await deliver(image, scale: snapshot.scale, at: origin, since: started) }
        case .window(let snapshot, let window):
            Task {
                do {
                    // overlay 剛關閉時立刻擷取，常拿到略微縮小、帶透明邊的畫面。
                    try await Task.sleep(for: .milliseconds(100))
                    let waited = started.elapsedMS
                    let (image, scale) = try await ScreenCaptureService.captureWindow(id: window.id, content: content)
                    Log.app.notice("window: waited=\(waited, privacy: .public)ms captured=\(started.elapsedMS, privacy: .public)ms")
                    await deliver(image, scale: scale, at: window.frame.origin, since: started)
                } catch {
                    Log.app.error("window capture failed, using frozen frame: \(error.localizedDescription, privacy: .public)")
                    guard let image = snapshot.crop(window.frame) else { return fail(error) }
                    await deliver(image, scale: snapshot.scale, at: window.frame.origin, since: started)
                }
            }
        }
    }

    private func begin() -> Bool {
        guard !isCapturing else { return false }
        // 暗場蓋住螢幕，此時再截只會截到編輯畫面。
        guard !editor.isActive else {
            NSSound.beep()
            return false
        }
        guard PermissionGate.isGranted else {
            PermissionGate.showGuide()
            return false
        }
        isCapturing = true
        return true
    }

    private func deliver(
        _ image: CGImage, scale: CGFloat, at origin: CGPoint, since started: ContinuousClock.Instant
    ) async {
        let session = CaptureSession(original: image, screenScale: scale, sourceOrigin: origin, clipboard: clipboard)
        do {
            guard let encoded = try await session.copy() else { return }
            Log.app.notice("clipboard: \(encoded.width, privacy: .public)x\(encoded.height, privacy: .public) bytes=\(encoded.data.count, privacy: .public) elapsed=\(started.elapsedMS, privacy: .public)ms")
            showSpeedDial(session)
        } catch {
            fail(error)
        }
    }

    private func showSpeedDial(_ session: CaptureSession) {
        guard !isCapturing else { return }
        speedDial.show(
            session,
            onAnnotate: { [weak self] in self?.annotate(session) },
            onEditText: { [weak self] in self?.editText(session) },
            onStash: { [weak self] in self?.stash(session) })
    }

    private func stash(_ session: CaptureSession) {
        Task {
            guard let image = await session.flattened() else { return }
            stash = image
        }
    }

    private func editText(_ session: CaptureSession) {
        guard let text = session.recognizedText else { return }
        speedDial.dismiss()
        textEditor.show(text, clipboard: clipboard)
    }

    /// 標註完成後面板重新出現，供存檔、改格式或辨識已遮蔽的影像。
    private func annotate(_ session: CaptureSession) {
        speedDial.dismiss()
        editor.show(session, stash: stash) { [weak self] in self?.showSpeedDial(session) }
    }

    private func fail(_ error: Error) {
        NSSound.beep()
        Log.app.error("capture failed: \(error.localizedDescription, privacy: .public)")
    }

    func shortcut(_ action: CaptureAction) -> Shortcut { shortcuts[action] ?? action.defaultShortcut }

    func showShortcutSettings() { shortcutSettings.show() }

    /// 錄製新組合期間暫停，否則按下目前的組合會直接截圖。
    func pauseHotKeys() {
        hotKeyIDs.values.forEach(hotKeys.unregister)
        hotKeyIDs = [:]
    }

    func resumeHotKeys() {
        pauseHotKeys()
        var errors: [String] = []
        for action in CaptureAction.allCases {
            let shortcut = shortcut(action)
            let handler: () -> Void = switch action {
            case .selection: { [weak self] in self?.captureSelection() }
            case .fullScreen: { [weak self] in self?.captureFullScreen() }
            }
            if let id = hotKeys.register(keyCode: Int(shortcut.keyCode), modifiers: shortcut.carbonModifiers, action: handler) {
                hotKeyIDs[action] = id
                // 系統的同組快捷鍵優先，註冊成功也收不到；系統關閉後即生效。
                if shortcut.conflictsWithSystem { errors.append(String(localized: "快捷鍵 \(shortcut.symbol) 被系統快捷鍵佔用")) }
            } else {
                errors.append(String(localized: "快捷鍵 \(shortcut.symbol) 註冊失敗"))
            }
        }
        hotKeyErrors = errors
    }

    /// 失敗時保留原本的組合並回傳原因。
    func apply(_ shortcut: Shortcut, for action: CaptureAction) -> String? {
        guard shortcut.isAllowed else { return String(localized: "需包含 ⌘ 或 ⌃") }
        if let other = CaptureAction.allCases.first(where: { $0 != action && self.shortcut($0) == shortcut }) {
            return String(localized: "\(shortcut.symbol) 已用於「\(other.title)」")
        }
        let previous = shortcuts[action]
        shortcuts[action] = shortcut
        resumeHotKeys()
        guard hotKeyIDs[action] != nil else {
            shortcuts[action] = previous
            resumeHotKeys()
            return String(localized: "\(shortcut.symbol) 已被其他 App 佔用")
        }
        action.save(shortcut)
        return nil
    }

    func resetShortcuts() {
        for action in CaptureAction.allCases {
            shortcuts[action] = action.defaultShortcut
            action.save(action.defaultShortcut)
        }
        resumeHotKeys()
    }
}
