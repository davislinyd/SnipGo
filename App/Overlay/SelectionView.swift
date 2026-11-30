import AppKit
import Carbon.HIToolbox
import SnipGoCore
import SwiftUI

/// 遮罩、十字線、選取框與尺寸標籤。座標原點在左上，與影像一致。
final class SelectionView: NSView {
    private static let windowRadius: CGFloat = 12

    private let snapshot: DisplaySnapshot
    private let windows: [WindowInfo]
    /// ⌘⇧1：固定選取整個螢幕。
    private let fullScreen: Bool
    private let onFinish: (SelectionResult) -> Void

    private var cursor: CGPoint?
    private var dragStart: CGPoint?
    private var isDragging = false
    /// 按住 ⌥ 時顯示放大鏡。
    private var isMagnifying = false
    /// 按住空白鍵時改選整個螢幕。
    private var isSpaceDown = false
    private var wantsFullScreen: Bool { fullScreen || isSpaceDown }
    private lazy var badge: SizeBadge = {
        let badge = SizeBadge(rootView: BadgeLabel(text: ""))
        addSubview(badge)
        return badge
    }()
    private lazy var loupe: Loupe = {
        let loupe = Loupe(image: snapshot.image)
        addSubview(loupe)
        return loupe
    }()

    init(
        snapshot: DisplaySnapshot, windows: [WindowInfo], fullScreen: Bool,
        onFinish: @escaping (SelectionResult) -> Void
    ) {
        self.snapshot = snapshot
        self.windows = windows
        self.fullScreen = fullScreen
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
        isMagnifying = NSEvent.modifierFlags.contains(.option)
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
        // 空白鍵狀態只有 key 視窗知道；仍按著時由 key repeat 接手。
        isSpaceDown = false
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
        if wantsFullScreen {
            isDragging = false
            onFinish(.region(snapshot, pixelRect: CGRect(x: 0, y: 0, width: snapshot.image.width, height: snapshot.image.height)))
        } else if isDragging || Geometry.isDrag(from: start, to: end) {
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
        switch Int(event.keyCode) {
        case kVK_Escape: onFinish(.cancelled)
        case kVK_Space:
            isSpaceDown = true
            refresh()
        default: break
        }
    }

    override func keyUp(with event: NSEvent) {
        guard Int(event.keyCode) == kVK_Space else { return }
        isSpaceDown = false
        refresh()
    }

    override func flagsChanged(with event: NSEvent) {
        isMagnifying = event.modifierFlags.contains(.option)
        refresh()
    }

    override func draw(_ dirtyRect: NSRect) {
        let selection = selectionToHighlight()
        // 拖出的區域是直角細框；hover 的視窗是圓角淡填色；整個螢幕是直角淡填色（外側細框會在螢幕外）。
        let isRegion = isDragging && !wantsFullScreen
        let radius = isDragging || wantsFullScreen ? 0 : Self.windowRadius
        let outline = selection.map { NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius) }

        let dim = NSBezierPath(rect: bounds)
        if let outline { dim.append(outline) }
        dim.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.3).setFill()
        dim.fill()

        if let selection, let outline {
            if isRegion {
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
        // 游標從別的螢幕移過來時這個 view 收不到 flagsChanged。
        isMagnifying = event.modifierFlags.contains(.option)
        NSCursor.crosshair.set()
        refresh()
    }

    private func refresh() {
        needsDisplay = true
        updateCallouts()
    }

    /// 拖曳時顯示選取範圍、hover 時顯示視窗的像素尺寸；按住 ⌥ 時放大鏡在尺寸上方，兩者一起避開螢幕邊緣。
    private func updateCallouts() {
        guard let cursor else {
            badge.isHidden = true
            loupe.isHidden = true
            return
        }
        let size = isDragging || wantsFullScreen ? selectionToHighlight()?.size : windowUnder(cursor)?.frame.size
        if let size {
            badge.rootView = BadgeLabel(
                text: "\(Int((size.width * snapshot.scale).rounded())) × \(Int((size.height * snapshot.scale).rounded()))")
        }
        let badgeSize = size == nil ? CGSize.zero : badge.fittingSize
        let loupeSize = isMagnifying ? Loupe.size : .zero
        let gap: CGFloat = size != nil && isMagnifying ? 6 : 0
        let origin = Geometry.calloutOrigin(
            size: CGSize(
                width: max(badgeSize.width, loupeSize.width), height: loupeSize.height + gap + badgeSize.height),
            near: cursor, offset: 14, in: bounds)

        if isMagnifying {
            let imageSize = CGSize(width: snapshot.image.width, height: snapshot.image.height)
            let selection = isDragging || wantsFullScreen ? selectionToHighlight().map {
                Geometry.pixelRect(for: $0, viewSize: bounds.size, imageSize: imageSize)
            } : nil
            loupe.show(
                center: Geometry.pixelPoint(cursor, viewSize: bounds.size, imageSize: imageSize), selection: selection)
            loupe.frame = CGRect(origin: origin, size: loupeSize)
        }
        loupe.isHidden = !isMagnifying
        badge.frame = CGRect(origin: CGPoint(x: origin.x, y: origin.y + loupeSize.height + gap), size: badgeSize)
        badge.isHidden = size == nil
    }

    private func selectionToHighlight() -> CGRect? {
        guard let cursor else { return nil }
        if wantsFullScreen { return bounds }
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

/// 定格影像游標附近的原生像素，不內插放大；底部是像素座標。
private final class Loupe: NSView {
    private static let radius = 7
    private static let cell: CGFloat = 10
    private static let footer: CGFloat = 22
    private static let side = CGFloat(radius * 2 + 1) * cell
    static let size = CGSize(width: side, height: side + footer)

    private let image: CGImage
    /// 游標的像素邊界；以它為左上角的像素畫在正中央。
    private var center = CGPoint.zero
    /// 拖曳中會擷取的像素範圍。
    private var selection: CGRect?

    init(image: CGImage) {
        self.image = image
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(String(localized: "放大鏡"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(center: CGPoint, selection: CGRect?) {
        self.center = center
        self.selection = selection
        setAccessibilityValue(coordinates)
        needsDisplay = true
    }

    private var coordinates: String { "\(Int(center.x)), \(Int(center.y))" }

    /// 影像像素範圍在放大鏡內的位置。
    private func cells(_ pixels: CGRect) -> CGRect {
        let r = CGFloat(Self.radius)
        return CGRect(
            x: (pixels.minX - center.x + r) * Self.cell, y: (pixels.minY - center.y + r) * Self.cell,
            width: pixels.width * Self.cell, height: pixels.height * Self.cell)
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = CGFloat(Self.radius), cell = Self.cell
        let grid = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)

        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        // 影像外的格子保持黑色。
        NSColor.black.setFill()
        bounds.fill()
        let visible = CGRect(x: center.x - r, y: center.y - r, width: r * 2 + 1, height: r * 2 + 1)
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if !visible.isEmpty, let pixels = image.cropping(to: visible) {
            NSGraphicsContext.current?.imageInterpolation = .none
            NSImage(cgImage: pixels, size: visible.size).draw(
                in: cells(visible), from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
        }

        let lines = NSBezierPath()
        for i in 1...(Self.radius * 2) {
            let offset = CGFloat(i) * cell
            lines.move(to: CGPoint(x: offset, y: 0))
            lines.line(to: CGPoint(x: offset, y: Self.side))
            lines.move(to: CGPoint(x: 0, y: offset))
            lines.line(to: CGPoint(x: Self.side, y: offset))
        }
        lines.lineWidth = 0.5
        NSColor.black.withAlphaComponent(0.25).setStroke()
        lines.stroke()

        if let selection {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: grid).addClip()
            let outline = NSBezierPath(rect: cells(selection))
            outline.lineWidth = 2
            NSColor.controlAccentColor.setStroke()
            outline.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }

        let target = cells(CGRect(x: center.x, y: center.y, width: 1, height: 1))
        NSColor.black.setStroke()
        NSBezierPath(rect: target.insetBy(dx: -0.5, dy: -0.5)).stroke()
        NSColor.white.setStroke()
        NSBezierPath(rect: target.insetBy(dx: 0.5, dy: 0.5)).stroke()

        let text = NSAttributedString(string: coordinates, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white,
        ])
        let textSize = text.size()
        text.draw(at: CGPoint(
            x: (bounds.width - textSize.width) / 2, y: Self.side + (Self.footer - textSize.height) / 2))
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.8).setStroke()
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7.5, yRadius: 7.5)
        border.stroke()
    }
}
