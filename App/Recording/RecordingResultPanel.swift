import AppKit
import Observation
import SnipGoCore
import SwiftUI

@Observable
final class RecordingResult {
    var status = SessionStatus(kind: .progress, message: String(localized: "處理中…"))
    var thumbnail: CGImage?
    /// 存檔完成後的位置。
    var url: URL?
}

/// 錄影結束後的右下角卡片：縮圖、狀態與「在 Finder 中顯示」。不搶焦點，逾時自動關閉。
final class RecordingResultController {
    private static let margin: CGFloat = 16

    private var panel: NSPanel?
    private var countdown: Task<Void, Never>?

    func show(_ result: RecordingResult) {
        dismiss()
        let panel = ResultPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.animationBehavior = .none
        let content = FirstMouseHostingView(rootView: RecordingResultView(
            result: result, onClose: { [weak self] in self?.dismiss() }))
        let size = content.fittingSize
        panel.contentView = content
        if let screen = NSScreen.underMouse {
            panel.setFrame(
                NSRect(origin: Geometry.cornerOrigin(size: size, in: screen.visibleFrame, margin: Self.margin), size: size),
                display: true)
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }

    /// 游標停在卡片上時暫停倒數。
    func startCountdown() {
        countdown?.cancel()
        countdown = Task { [weak self, weak panel] in
            var remaining = Duration.seconds(SpeedDialController.lifetime)
            var last = ContinuousClock.now
            while remaining > .zero {
                try? await Task.sleep(for: min(remaining, .milliseconds(200)))
                guard !Task.isCancelled, let panel else { return }
                let now = ContinuousClock.now
                if !panel.frame.contains(NSEvent.mouseLocation) { remaining -= now - last }
                last = now
            }
            self?.dismiss()
        }
    }

    /// 立即移除，回傳視窗編號供下一次擷取排除。
    @discardableResult
    func dismiss() -> Set<CGWindowID> {
        countdown?.cancel()
        countdown = nil
        guard let panel else { return [] }
        self.panel = nil
        let ids: Set<CGWindowID> = panel.windowNumber > 0 ? [CGWindowID(panel.windowNumber)] : []
        panel.orderOut(nil)
        return ids
    }
}

private final class ResultPanel: NSPanel {
    override var canBecomeKey: Bool { false }
}

private struct RecordingResultView: View {
    private static let width: CGFloat = 280
    private static let thumbnailSize = CGSize(width: 256, height: 150)

    let result: RecordingResult
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.5))
                if let thumbnail = result.thumbnail {
                    Image(thumbnail, scale: 1, label: Text("錄影縮圖"))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 6))
                        .padding(6)
                }
            }
            .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
            .overlay(alignment: .topTrailing) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("關閉")
                .padding(6)
            }
            StatusRow(status: result.status, onEditText: nil)
            Divider()
            Button {
                if let url = result.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            } label: {
                Label("在 Finder 中顯示", systemImage: "folder")
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .contentShape(.rect(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(result.url == nil)
        }
        .padding(12)
        .frame(width: Self.width)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .fixedSize()
    }
}
