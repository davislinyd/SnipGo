import AppKit
import Carbon.HIToolbox
import SnipGoCore

/// 遮罩、十字線與選取框。座標原點在左上，與影像一致。
final class SelectionView: NSView {
    private let snapshot: DisplaySnapshot
    private let windows: [WindowInfo]
    private let onFinish: (SelectionResult) -> Void

    private var cursor: CGPoint?
    private var dragStart: CGPoint?
    private var isDragging = false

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
        needsDisplay = true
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
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) { track(event) }

    override func mouseDown(with event: NSEvent) {
        track(event)
        dragStart = cursor
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        track(event)
        if let dragStart, let cursor, Geometry.isDrag(from: dragStart, to: cursor) { isDragging = true }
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

        let dim = NSBezierPath(rect: bounds)
        if let selection { dim.appendRect(selection) }
        dim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.3).setFill()
        dim.fill()

        if let selection {
            NSColor.controlAccentColor.setStroke()
            let border = NSBezierPath(rect: selection)
            border.lineWidth = 2
            border.stroke()
        }

        guard let cursor else { return }
        NSColor.white.withAlphaComponent(0.8).setFill()
        NSRect(x: 0, y: cursor.y, width: bounds.width, height: 1).fill(using: .sourceOver)
        NSRect(x: cursor.x, y: 0, width: 1, height: bounds.height).fill(using: .sourceOver)

        if isDragging, let selection {
            drawSizeLabel(for: selection, at: cursor)
        }
    }

    private func track(_ event: NSEvent) {
        cursor = convert(event.locationInWindow, from: nil)
        NSCursor.crosshair.set()
        needsDisplay = true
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

    private func drawSizeLabel(for selection: CGRect, at point: CGPoint) {
        let text = "\(Int((selection.width * snapshot.scale).rounded())) × \(Int((selection.height * snapshot.scale).rounded()))"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        var origin = CGPoint(x: point.x + 12, y: point.y + 12)
        if origin.x + size.width + 8 > bounds.maxX { origin.x = point.x - size.width - 20 }
        if origin.y + size.height + 4 > bounds.maxY { origin.y = point.y - size.height - 16 }
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(
            roundedRect: NSRect(x: origin.x, y: origin.y, width: size.width + 8, height: size.height + 4),
            xRadius: 4, yRadius: 4
        ).fill()
        text.draw(at: CGPoint(x: origin.x + 4, y: origin.y + 2), withAttributes: attributes)
    }
}
