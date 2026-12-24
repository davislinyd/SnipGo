import AppKit

/// 變暗的背景。點空白處只結束文字輸入。
final class StageView: NSView {
    var onBackgroundClick: () -> Void = {}
    /// 畫布與背景上的捏合、捲動都會冒泡到這裡。
    var onMagnify: (NSEvent) -> Void = { _ in }
    var onScroll: (NSEvent) -> Void = { _ in }
    /// 點在背景上時可改由指定子視圖接手（例如裁剪模式中外緣握把）。參數為本視圖座標（原點左上）。
    var hitOverride: ((NSPoint) -> NSView?)?
    let dim = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        dim.frame = bounds
        dim.wantsLayer = true
        dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.5).cgColor
        addSubview(dim)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit === self || hit === dim, let target = hitOverride?(convert(point, from: superview)) { return target }
        return hit
    }
    override func mouseDown(with event: NSEvent) { onBackgroundClick() }
    override func magnify(with event: NSEvent) { onMagnify(event) }
    override func scrollWheel(with event: NSEvent) { onScroll(event) }
}
