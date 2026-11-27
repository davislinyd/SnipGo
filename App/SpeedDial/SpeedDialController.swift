import AppKit
import SnipGoCore
import SwiftUI

/// 不搶焦點的浮動面板，只用滑鼠操作。
final class SpeedDialController {
    private static let lifetime = Duration.seconds(6)

    private var panel: NSPanel?
    private var countdown: Task<Void, Never>?

    func show(_ session: CaptureSession, onAnnotate: @escaping () -> Void) {
        dismiss()
        let panel = SpeedDialPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear

        let content = FirstMouseHostingView(rootView: SpeedDialView(
            session: session, onAnnotate: onAnnotate, onClose: { [weak self] in self?.dismiss() }))
        let size = content.fittingSize
        panel.contentView = content
        if let screen = NSScreen.underMouse {
            let origin = Geometry.panelOrigin(near: NSEvent.mouseLocation, size: size, visibleFrame: screen.visibleFrame)
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
        }
        panel.orderFrontRegardless()
        self.panel = panel
        startCountdown(for: panel, session: session)
    }

    /// 回傳剛關閉的視窗編號，供下一次擷取排除。
    @discardableResult
    func dismiss() -> Set<CGWindowID> {
        countdown?.cancel()
        countdown = nil
        guard let panel else { return [] }
        let ids: Set<CGWindowID> = panel.windowNumber > 0 ? [CGWindowID(panel.windowNumber)] : []
        panel.orderOut(nil)
        self.panel = nil
        return ids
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
            self?.dismiss()
        }
    }
}

private final class SpeedDialPanel: NSPanel {
    override var canBecomeKey: Bool { false }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
