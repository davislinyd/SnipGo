import AppKit
import Carbon.HIToolbox
import SnipGoCore
import SwiftUI

/// 遮罩、十字線、選取框與尺寸標籤。座標原點在左上，與影像一致。
final class SelectionView: NSView {
    private static let windowRadius: CGFloat = 12

    private let snapshot: DisplaySnapshot
    private let windows: [WindowInfo]
    private let onFinish: (SelectionResult) -> Void

    private var cursor: CGPoint?
    private var dragStart: CGPoint?
    private var isDragging = false
    private lazy var badge: SizeBadge = {
        let badge = SizeBadge(rootView: BadgeLabel(text: ""))
        addSubview(badge)
        return badge
    }()

    init(snapshot: DisplaySnapshot, windows: [WindowInfo], onFinish: @escaping (SelectionResult) -> Void) {
        self.snapshot = snapshot
        self.windows = windows
        self.onFinish = onFinish
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 讓高亮在滑鼠移動前就出現。
    func syncCursor() {
        guard let window else { return }
        cursor = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        refresh()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        track(event)
    }

    override func mouseExited(with event: NSEvent) {
        guard dragStart == nil else { return }
        cursor = nil
        refresh()
    }

    override func mouseMoved(with event: NSEvent) { track(event) }

    override func mouseDown(with event: NSEvent) {
        track(event)
        dragStart = cursor
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        track(event)
        if let dragStart, let cursor, !isDragging, Geometry.isDrag(from: dragStart, to: cursor) {
            isDragging = true
            refresh()
        }
    }

    override func mouseUp(with event: NSEvent) {
        track(event)
        guard let start = dragStart, let end = cursor else { return }
        dragStart = nil
        if isDragging || Geometry.isDrag(from: start, to: end) {
            isDragging = false
            let pixels = Geometry.pixelRect(
                for: Geometry.selectionRect(from: start, to: end, within: bounds), viewSize: bounds.size,
                imageSize: CGSize(width: snapshot.image.width, height: snapshot.image.height))
            if pixels.width >= 1, pixels.height >= 1 {
                onFinish(.region(snapshot, pixelRect: pixels))
            }
        } else if let target = windowUnder(end) {
            onFinish(.window(snapshot, target))
        }
    }

    override func rightMouseDown(with event: NSEvent) { onFinish(.cancelled) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) { onFinish(.cancelled) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let selection = selectionToHighlight()
        // 拖出的區域是直角細框；hover 的視窗是圓角淡填色。
        let radius = isDragging ? 0 : Self.windowRadius
        let outline = selection.map { NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius) }

        let dim = NSBezierPath(rect: bounds)
        if let outline { dim.append(outline) }
        dim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.3).setFill()
        dim.fill()

        if let selection, let outline {
            if isDragging {
                // 框在選取範圍外側，不蓋住要擷取的像素。
                NSColor.black.withAlphaComponent(0.55).setStroke()
                NSBezierPath(rect: selection.insetBy(dx: -1.5, dy: -1.5)).stroke()
                NSColor.white.setStroke()
                NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5)).stroke()
            } else {
                NSColor.controlAccentColor.withAlphaComponent(0.14).setFill()
                outline.fill()
                NSColor.controlAccentColor.setStroke()
                outline.lineWidth = 2
                outline.stroke()
            }
        }

        guard let cursor else { return }
        // 深色描邊讓十字線在淺色背景上也看得見。
        for (color, width) in [(NSColor.black.withAlphaComponent(0.4), 3.0), (.white.withAlphaComponent(0.9), 1.0)] {
            color.setFill()
            let inset = (width - 1) / 2
            NSRect(x: 0, y: cursor.y - inset, width: bounds.width, height: width).fill(using: .sourceOver)
            NSRect(x: cursor.x - inset, y: 0, width: width, height: bounds.height).fill(using: .sourceOver)
        }
    }

    private func track(_ event: NSEvent) {
        cursor = convert(event.locationInWindow, from: nil)
        NSCursor.crosshair.set()
        refresh()
    }

    private func refresh() {
        needsDisplay = true
        updateBadge()
    }

    /// 拖曳時顯示選取範圍、hover 時顯示視窗的像素尺寸。
    private func updateBadge() {
        guard let cursor, let size = isDragging ? selectionToHighlight()?.size : windowUnder(cursor)?.frame.size
        else {
            badge.isHidden = true
            return
        }
        badge.rootView = BadgeLabel(
            text: "\(Int((size.width * snapshot.scale).rounded())) × \(Int((size.height * snapshot.scale).rounded()))")
        let fitting = badge.fittingSize
        var origin = CGPoint(x: cursor.x + 14, y: cursor.y + 14)
        if origin.x + fitting.width > bounds.maxX { origin.x = cursor.x - fitting.width - 14 }
        if origin.y + fitting.height > bounds.maxY { origin.y = cursor.y - fitting.height - 14 }
        badge.frame = CGRect(origin: origin, size: fitting)
        badge.isHidden = false
    }

    private func selectionToHighlight() -> CGRect? {
        guard let cursor else { return nil }
        if let dragStart, isDragging {
            return Geometry.selectionRect(from: dragStart, to: cursor, within: bounds)
        }
        guard let target = windowUnder(cursor) else { return nil }
        return target.frame.offsetBy(dx: -snapshot.bounds.minX, dy: -snapshot.bounds.minY).intersection(bounds)
    }

    private func windowUnder(_ point: CGPoint) -> WindowInfo? {
        WindowHitTest.topmost(
            at: CGPoint(x: point.x + snapshot.bounds.minX, y: point.y + snapshot.bounds.minY), in: windows)
    }
}

private struct BadgeLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 24)
            // 背景明暗不定，染深色讓白字可讀。
            .glassEffect(.regular.tint(.black.opacity(0.55)), in: .capsule)
    }
}

private final class SizeBadge: NSHostingView<BadgeLabel> {
    /// 滑鼠事件仍交給框選畫面。
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
