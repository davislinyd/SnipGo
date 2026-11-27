import AppKit
import SnipGoCore
import SwiftUI

/// 螢幕右下角的浮動面板，不搶焦點，只用滑鼠操作。
final class SpeedDialController {
    private static let lifetime = Duration.seconds(6)
    private static let margin: CGFloat = 16
    private static let slide: CGFloat = 24

    private var panel: NSPanel?
    /// 淡出中的面板仍在畫面上，下一次擷取要一併排除。
    private var fading: [NSPanel] = []
    private var countdown: Task<Void, Never>?

    func show(_ session: CaptureSession, onAnnotate: @escaping () -> Void, onEditText: @escaping () -> Void) {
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

        let content = FirstMouseHostingView(rootView: SpeedDialView(
            session: session, onAnnotate: onAnnotate, onEditText: onEditText,
            onClose: { [weak self] in self?.close() }))
        let size = content.fittingSize
        panel.contentView = content
        self.panel = panel
        present(panel, size: size)
        startCountdown(for: panel, session: session)
    }

    /// 立即移除所有面板，回傳視窗編號供下一次擷取排除。
    @discardableResult
    func dismiss() -> Set<CGWindowID> {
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

    private func present(_ panel: NSPanel, size: CGSize) {
        guard let screen = NSScreen.underMouse else { return }
        let origin = Geometry.cornerOrigin(size: size, in: screen.visibleFrame, margin: Self.margin)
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

    /// 游標停在面板上或正在辨識文字時暫停倒數。
    private func startCountdown(for panel: NSPanel, session: CaptureSession) {
        countdown = Task { [weak self, weak panel, weak session] in
            var remaining = Self.lifetime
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

private final class SpeedDialPanel: NSPanel {
    override var canBecomeKey: Bool { false }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
