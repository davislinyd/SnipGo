import AppKit
import SnipGoCore
import SwiftUI

/// 錄影中：範圍外圍的紅框與下方的計時／停止控制條。錄影時排除 SnipGo 的視窗，兩者都不會入鏡。
final class RecordingHUD {
    private static let level = NSWindow.Level.statusBar
    private static let gap: CGFloat = 10

    private var panels: [NSPanel] = []

    /// `rect` 為螢幕內座標（point，原點左上）。
    func show(around rect: CGRect, on screen: NSScreen, onStop: @escaping () -> Void) {
        close()
        let border = Self.panel(frame: Self.appKit(rect.insetBy(dx: -3, dy: -3), on: screen))
        border.ignoresMouseEvents = true
        border.contentView = BorderView()

        let bar = Self.panel(frame: .zero)
        let content = FirstMouseHostingView(rootView: ControlBar(started: .now, onStop: onStop))
        let size = content.fittingSize
        // 控制條放在可見範圍內（避開選單列與 Dock），原點左上。
        let visible = screen.visibleFrame
        let area = CGRect(
            x: visible.minX - screen.frame.minX, y: screen.frame.maxY - visible.maxY,
            width: visible.width, height: visible.height)
        let origin = RecordingGeometry.panelOrigin(
            size: size, around: rect.insetBy(dx: -3, dy: -3), in: area, gap: Self.gap)
        bar.setFrame(Self.appKit(CGRect(origin: origin, size: size), on: screen), display: false)
        bar.contentView = content

        panels = [border, bar]
        panels.forEach { $0.orderFrontRegardless() }
    }

    func close() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }

    private static func panel(frame: NSRect) -> NSPanel {
        let panel = HUDPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        return panel
    }

    /// 螢幕內座標（原點左上）轉為 AppKit 全域座標（原點左下）。
    private static func appKit(_ rect: CGRect, on screen: NSScreen) -> NSRect {
        NSRect(
            x: screen.frame.minX + rect.minX, y: screen.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}

private final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class BorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemRed.setStroke()
        let path = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        path.lineWidth = 2
        path.stroke()
    }
}

private struct ControlBar: View {
    let started: Date
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(.red).frame(width: 8, height: 8)
            TimelineView(.periodic(from: started, by: 1)) { context in
                Text(Self.elapsed(from: started, to: context.date))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .accessibilityLabel("錄影時間")
            }
            Button(action: onStop) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(.red, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("停止錄影")
        }
        .padding(.leading, 14)
        .padding(.trailing, 5)
        .frame(height: 36)
        .glassEffect(.regular.tint(.black.opacity(0.35)), in: .capsule)
        .fixedSize()
    }

    private static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
