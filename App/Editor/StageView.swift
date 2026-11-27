import AppKit

/// 變暗的背景。點空白處只結束文字輸入。
final class StageView: NSView {
    var onBackgroundClick: () -> Void = {}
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
    override func mouseDown(with event: NSEvent) { onBackgroundClick() }
}
