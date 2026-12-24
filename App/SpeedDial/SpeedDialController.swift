import AppKit
import Carbon.HIToolbox
import SnipGoCore
import SwiftUI

/// 螢幕右下角的浮動面板，不搶焦點；以滑鼠或顯示期間暫時註冊的 ⌥ 全域快捷鍵操作。
final class SpeedDialController {
    static let lifetimeKey = "dialSeconds"
    static let lifetimeRange = 2...10
    static let defaultLifetime = 6
    private static let margin: CGFloat = 16
    private static let slide: CGFloat = 24

    private var panel: NSPanel?
    /// 淡出中的面板仍在畫面上，下一次擷取要一併排除。
    private var fading: [NSPanel] = []
    private var countdown: Task<Void, Never>?
    private let hotKeys: HotKeyCenter
    private var keyIDs: [UInt32] = []

    init(hotKeys: HotKeyCenter) {
        self.hotKeys = hotKeys
    }

    func show(
        _ session: CaptureSession, onCrop: @escaping () -> Void, onAnnotate: @escaping () -> Void,
        onEditText: @escaping () -> Void, onStash: @escaping () -> Void
    ) {
        dismiss()
        let panel = SpeedDialPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.animationBehavior = .none
        panel.onSwipeAway = { [weak self] in self?.close() }

        let content = FirstMouseHostingView(rootView: SpeedDialView(
            session: session, onCrop: onCrop, onAnnotate: onAnnotate, onEditText: onEditText, onStash: onStash,
            onClose: { [weak self] in self?.close() }))
        let size = content.fittingSize
        panel.contentView = content
        self.panel = panel
        present(panel, size: size)
        startCountdown(for: panel, session: session)
        registerKeys(session, onCrop: onCrop, onAnnotate: onAnnotate, onEditText: onEditText, onStash: onStash)
    }

    /// 立即移除所有面板，回傳視窗編號供下一次擷取排除。
    @discardableResult
    func dismiss() -> Set<CGWindowID> {
        unregisterKeys()
        countdown?.cancel()
        countdown = nil
        let panels = fading + [panel].compactMap { $0 }
        let ids = Set(panels.filter { $0.windowNumber > 0 }.map { CGWindowID($0.windowNumber) })
        panels.forEach { $0.orderOut(nil) }
        panel = nil
        fading = []
        return ids
    }

    /// 逾時或按關閉鈕：淡出。
    private func close() {
        unregisterKeys()
        countdown?.cancel()
        countdown = nil
        guard let panel else { return }
        self.panel = nil
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return panel.orderOut(nil) }
        fading.append(panel)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { [weak self] in
                panel.orderOut(nil)
                self?.fading.removeAll { $0 === panel }
            }
        }
    }

    /// 面板不會成為 key，收不到一般按鍵，只能暫時註冊全域快捷鍵；面板關閉時立即解除。
    private func registerKeys(
        _ session: CaptureSession, onCrop: @escaping () -> Void, onAnnotate: @escaping () -> Void,
        onEditText: @escaping () -> Void, onStash: @escaping () -> Void
    ) {
        let keys: [(Int, () -> Void)] = [
            (kVK_ANSI_S, { session.save() }),
            (kVK_ANSI_C, onCrop),
            (kVK_ANSI_A, onAnnotate),
            (kVK_ANSI_O, { session.recognizeText() }),
            (kVK_ANSI_1, { session.select(.full) }),
            (kVK_ANSI_2, { session.select(.threeQuarters) }),
            (kVK_ANSI_3, { session.select(.half) }),
            (kVK_ANSI_P, { session.select(.png) }),
            (kVK_ANSI_J, { session.select(.jpeg) }),
            (kVK_ANSI_E, { if session.recognizedText != nil { onEditText() } }),
            (kVK_ANSI_K, onStash),
            (kVK_ANSI_W, { [weak self] in self?.close() }),
        ]
        for (keyCode, action) in keys {
            if let id = hotKeys.register(keyCode: keyCode, modifiers: optionKey, action: action) {
                keyIDs.append(id)
            } else {
                Log.app.error("speed dial hot key \(keyCode, privacy: .public) registration failed")
            }
        }
    }

    private func unregisterKeys() {
        keyIDs.forEach(hotKeys.unregister)
        keyIDs = []
    }

    private func present(_ panel: SpeedDialPanel, size: CGSize) {
        guard let screen = NSScreen.underMouse else { return }
        let origin = Geometry.cornerOrigin(size: size, in: screen.visibleFrame, margin: Self.margin)
        panel.restingOrigin = origin
        let target = NSRect(origin: origin, size: size)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.setFrame(target, display: true)
            return panel.orderFrontRegardless()
        }
        panel.setFrame(target.offsetBy(dx: Self.slide, dy: 0), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        }
    }

    /// 偏好設定可被 `defaults write` 或啟動參數寫入任意值，讀取時限制在範圍內。
    static var lifetime: Int {
        guard UserDefaults.standard.object(forKey: lifetimeKey) != nil else { return defaultLifetime }
        let seconds = UserDefaults.standard.integer(forKey: lifetimeKey)
        return min(max(seconds, lifetimeRange.lowerBound), lifetimeRange.upperBound)
    }

    /// 游標停在面板上或正在辨識文字時暫停倒數。
    private func startCountdown(for panel: NSPanel, session: CaptureSession) {
        countdown = Task { [weak self, weak panel, weak session] in
            var remaining = Duration.seconds(Self.lifetime)
            var last = ContinuousClock.now
            while remaining > .zero {
                try? await Task.sleep(for: min(remaining, .milliseconds(200)))
                guard !Task.isCancelled, let panel, let session else { return }
                let now = ContinuousClock.now
                if !panel.frame.contains(NSEvent.mouseLocation), !session.isRecognizing {
                    remaining -= now - last
                }
                last = now
            }
            self?.close()
        }
    }
}

/// 右鍵往右拖或 trackpad 兩指往右滑：面板跟著移動，放開時超過門檻就關閉，否則彈回。
private final class SpeedDialPanel: NSPanel {
    private static let swipeThreshold: CGFloat = 60

    var restingOrigin = NSPoint.zero
    var onSwipeAway: (() -> Void)?
    private var dragStartX: CGFloat?
    private var swipeOffset: CGFloat = 0

    override var canBecomeKey: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .rightMouseDown:
            dragStartX = NSEvent.mouseLocation.x
        case .rightMouseDragged:
            guard let dragStartX else { return }
            follow(NSEvent.mouseLocation.x - dragStartX)
        case .rightMouseUp:
            guard dragStartX != nil else { return }
            dragStartX = nil
            release()
        case .scrollWheel where !event.phase.isEmpty:
            if event.phase.contains(.began) { swipeOffset = 0 }
            if event.phase.contains(.changed) {
                // 以手指方向為準，不受「自然捲動」設定影響。
                follow(swipeOffset + (event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX))
            }
            if !event.phase.isDisjoint(with: [.ended, .cancelled]) { release() }
        default:
            super.sendEvent(event)
        }
    }

    private func follow(_ offset: CGFloat) {
        swipeOffset = max(0, offset)
        setFrameOrigin(NSPoint(x: restingOrigin.x + swipeOffset, y: restingOrigin.y))
    }

    private func release() {
        defer { swipeOffset = 0 }
        if swipeOffset >= Self.swipeThreshold {
            onSwipeAway?()
            return
        }
        let target = NSRect(origin: restingOrigin, size: frame.size)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return setFrame(target, display: true) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            animator().setFrame(target, display: true)
        }
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
