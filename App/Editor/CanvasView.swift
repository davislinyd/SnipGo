import AppKit
import SnipGoCore

/// 顯示原圖與標註，滑鼠操作轉成原圖像素座標。
final class CanvasView: NSView, NSTextFieldDelegate {
    var onReturn: () -> Void = {}

    private let image: CGImage
    private let unit: CGFloat
    private let model: EditorModel
    private var dragStart: CGPoint?
    private var draft: Annotation?
    private var textField: NSTextField?
    private var textOrigin = CGPoint.zero

    init(image: CGImage, unit: CGFloat, model: EditorModel) {
        self.image = image
        self.unit = unit
        self.model = model
        super.init(frame: .zero)
        model.onChange = { [weak self] in
            guard let self else { return }
            textField?.textColor = NSColor(cgColor: self.model.color.cgColor)
            needsDisplay = true
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("標註畫布")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var imageSize: CGSize { CGSize(width: image.width, height: image.height) }
    /// 最大顯示成螢幕上的原尺寸，放不下才縮小。
    private var imageRect: CGRect { Geometry.fitRect(imageSize, in: bounds, maxScale: 1 / unit) }

    override func accessibilityFrame() -> NSRect {
        window?.convertToScreen(convert(imageRect, to: nil)) ?? .zero
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = imageRect
        let full = CGRect(origin: .zero, size: imageSize)
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / full.width, y: rect.height / full.height)
        context.clip(to: full)
        context.interpolationQuality = .high
        Renderer.drawImage(image, in: full, context: context)
        Renderer.draw(model.history.items + [draft].compactMap { $0 }, over: image, unit: unit, in: context)
        context.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        finishTextEditing()
        let point = convert(event.locationInWindow, from: nil)
        guard imageRect.contains(point) else { return }
        if model.tool == .text {
            beginTextEditing(at: point)
        } else {
            dragStart = point
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        draft = annotation(from: start, to: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart else { return }
        let end = convert(event.locationInWindow, from: nil)
        dragStart = nil
        draft = nil
        if Geometry.isDrag(from: start, to: end), let annotation = annotation(from: start, to: end) {
            model.history.add(annotation)
        }
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        // Return 與數字鍵盤 Enter。
        if event.keyCode == 36 || event.keyCode == 76 {
            onReturn()
        } else {
            super.keyDown(with: event)
        }
    }

    /// 把輸入中的文字變成標註。
    func finishTextEditing() {
        guard let field = textField else { return }
        textField = nil
        // 先交回焦點，讓輸入法組字中的內容寫回欄位。
        window?.makeFirstResponder(self)
        let string = field.stringValue
        field.removeFromSuperview()
        if !string.trimmingCharacters(in: .whitespaces).isEmpty {
            model.history.add(.text(string, at: textOrigin, color: model.color))
        }
    }

    private func cancelTextEditing() {
        guard let field = textField else { return }
        textField = nil
        window?.makeFirstResponder(self)
        field.removeFromSuperview()
    }

    private func annotation(from start: CGPoint, to end: CGPoint) -> Annotation? {
        let a = Geometry.imagePoint(start, in: imageRect, imageSize: imageSize)
        let b = Geometry.imagePoint(end, in: imageRect, imageSize: imageSize)
        let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        return switch model.tool {
        case .arrow: .arrow(from: a, to: b, color: model.color)
        case .rectangle: .rectangle(rect, color: model.color)
        case .mosaic: .mosaic(rect)
        case .text: nil
        }
    }

    private func beginTextEditing(at point: CGPoint) {
        textOrigin = Geometry.imagePoint(point, in: imageRect, imageSize: imageSize)
        let size = Renderer.fontSize * unit * imageRect.width / imageSize.width
        let field = NSTextField(string: "")
        field.font = .systemFont(ofSize: size, weight: .bold)
        field.textColor = NSColor(cgColor: model.color.cgColor)
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor.withAlphaComponent(0.6)
        field.focusRingType = .none
        field.cell?.isScrollable = true
        field.delegate = self
        field.setAccessibilityLabel("標註文字")
        // 欄位內有約 2pt 的左右留白。
        field.frame = CGRect(
            x: point.x - 2, y: point.y,
            width: max(80, bounds.maxX - point.x), height: field.intrinsicContentSize.height)
        addSubview(field)
        textField = field
        window?.makeFirstResponder(field)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): finishTextEditing()
        case #selector(NSResponder.cancelOperation(_:)): cancelTextEditing()
        default: return false
        }
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        finishTextEditing()
    }
}
