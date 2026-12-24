import AppKit
import QuartzCore
import SnipGoCore

/// 景深模糊暗場舞台與畫布浮起容器。點空白處只結束文字輸入。
final class StageView: NSView {
    var onBackgroundClick: () -> Void = {}
    /// 畫布與背景上的捏合、捲動都會冒泡到這裡。
    var onMagnify: (NSEvent) -> Void = { _ in }
    var onScroll: (NSEvent) -> Void = { _ in }
    /// 點在背景上時可改由指定子視圖接手（例如裁剪模式中外緣握把）。參數為本視圖座標（原點左上）。
    var hitOverride: ((NSPoint) -> NSView?)?

    private let backdrop: StageBackdropView
    private let elevation: CanvasElevationView

    override init(frame: NSRect) {
        backdrop = StageBackdropView(frame: CGRect(origin: .zero, size: frame.size))
        elevation = CanvasElevationView(frame: CGRect(origin: .zero, size: frame.size))
        super.init(frame: frame)
        backdrop.autoresizingMask = [.width, .height]
        elevation.autoresizingMask = [.width, .height]
        addSubview(backdrop)
        addSubview(elevation)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit === self, let target = hitOverride?(convert(point, from: superview)) { return target }
        return hit
    }

    override func mouseDown(with event: NSEvent) { onBackgroundClick() }
    override func magnify(with event: NSEvent) { onMagnify(event) }
    override func scrollWheel(with event: NSEvent) { onScroll(event) }

    func updateElevation(frame: CGRect, cornerRadii: CanvasCornerRadii, isCropping: Bool) {
        elevation.update(canvasFrame: frame, cornerRadii: cornerRadii, isCropping: isCropping)
    }

    func prepareEntrance(from start: CGRect, to target: CGRect) {
        backdrop.alphaValue = 0
        elevation.prepareEntrance(from: start, to: target)
    }

    func animateEntrance(duration: CFTimeInterval, timingFunction: CAMediaTimingFunction?) {
        backdrop.animator().alphaValue = 1
        elevation.animateEntrance(duration: duration, timingFunction: timingFunction)
    }

    func finishEntrance() {
        backdrop.alphaValue = 1
        elevation.finishEntrance()
    }
}

/// 景深背景層：系統 behind-window 模糊＋深炭灰霧面遮罩＋徑向舞台暗角。
private final class StageBackdropView: NSView {
    private let blurView = NSVisualEffectView()
    private let overlayView = NSView()
    private let scrimLayer = CALayer()
    private let vignetteLayer = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setupBackdrop()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateBackingScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBackingScale()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blurView.frame = bounds
        overlayView.frame = bounds
        scrimLayer.frame = bounds
        vignetteLayer.frame = bounds
        CATransaction.commit()
    }

    private func setupBackdrop() {
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

        // 1. 景深模糊：強制深色外觀，避免系統淺色模式時背景變白霧。
        blurView.frame = bounds
        blurView.autoresizingMask = [.width, .height]
        blurView.material = .fullScreenUI
        blurView.blendingMode = .behindWindow
        blurView.state = .active
        blurView.appearance = NSAppearance(named: .darkAqua)
        blurView.isHidden = reduceTransparency
        addSubview(blurView)

        // 2. 深炭灰霧面遮罩＋徑向暗角（保留暗背景下的陰影亮度空間）。
        overlayView.frame = bounds
        overlayView.autoresizingMask = [.width, .height]
        overlayView.wantsLayer = true
        addSubview(overlayView)

        scrimLayer.frame = bounds
        scrimLayer.backgroundColor = CGColor(
            srgbRed: 0.115, green: 0.13, blue: 0.165, alpha: reduceTransparency ? 0.94 : 0.58)
        overlayView.layer?.addSublayer(scrimLayer)

        vignetteLayer.isGeometryFlipped = true
        vignetteLayer.contentsFormat = .RGBA16Float
        vignetteLayer.type = .radial
        vignetteLayer.frame = bounds
        // 中心略高於垂直中點，呼應畫布在選單列與底部筆盒之間的位置；採緩降四段避免暗階色帶。
        vignetteLayer.startPoint = CGPoint(x: 0.5, y: 0.44)
        vignetteLayer.endPoint = CGPoint(x: 1.18, y: 1.18)
        vignetteLayer.locations = [0, 0.38, 0.72, 1]
        vignetteLayer.colors = [
            CGColor(srgbRed: 0.02, green: 0.025, blue: 0.04, alpha: 0.0),
            CGColor(srgbRed: 0.02, green: 0.025, blue: 0.04, alpha: 0.07),
            CGColor(srgbRed: 0.02, green: 0.025, blue: 0.04, alpha: 0.24),
            CGColor(srgbRed: 0.02, green: 0.025, blue: 0.04, alpha: 0.44),
        ]
        overlayView.layer?.addSublayer(vignetteLayer)

        updateBackingScale()
    }

    private func updateBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        scrimLayer.contentsScale = scale
        vignetteLayer.contentsScale = scale
    }
}
