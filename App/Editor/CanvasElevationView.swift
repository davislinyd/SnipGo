import AppKit
import QuartzCore
import SnipGoCore

/// 畫布正後方的非互動浮起視覺層：提供多層 Z 軸高空陰影、極微弱背後托底光暈、
/// 以及畫在畫布像素外側的頂光立體亮邊與深色收邊線。完全不遮蓋原圖任何像素。
final class CanvasElevationView: NSView {
    private enum Style {
        // 背後微光托底：確保純黑截圖壓在純黑背景上時仍有柔和層次。
        static let haloColor = CGColor(srgbRed: 0.72, green: 0.78, blue: 0.90, alpha: 1)
        static let haloOpacity: Float = 0.16
        static let haloRadius: CGFloat = 26
        static let haloOffset = CGSize(width: 0, height: -2)
        static let haloMaskExpand: CGFloat = 100

        // 深層高空投射陰影：拉開 Z 軸懸浮高度感。
        static let deepShadowOpacity: Float = 0.85
        static let deepShadowRadius: CGFloat = 44
        static let deepShadowOffset = CGSize(width: 0, height: 24)
        static let deepShadowInsetX: CGFloat = 4
        static let entranceShadowRadius: CGFloat = 12
        static let entranceShadowOffset = CGSize(width: 0, height: 4)

        // 近距離接觸陰影：錨定邊緣，避免在淺／中色背景發虛。
        static let contactShadowOpacity: Float = 0.62
        static let contactShadowRadius: CGFloat = 10
        static let contactShadowOffset = CGSize(width: 0, height: 5)

        // 外側深色收邊線（畫布外 +1.0…+2.0pt）：淺色背景清晰收邊。
        static let outerKeylineColor = CGColor(gray: 0, alpha: 0.68)
        static let outerKeylineInset: CGFloat = -1.5

        // 外側頂光亮邊（畫布外 0.0…+1.0pt）：模擬頂光打在立體圖板邊緣。
        static let rimInset: CGFloat = -0.5
        static let rimPad: CGFloat = 2
        static let rimLocations: [NSNumber] = [0, 0.16, 0.55, 1]
        static let annotateRimColors: [CGColor] = [
            CGColor(gray: 1, alpha: 0.62),
            CGColor(gray: 1, alpha: 0.36),
            CGColor(gray: 1, alpha: 0.28),
            CGColor(gray: 1, alpha: 0.20),
        ]
        static let cropRimColors: [CGColor] = [
            CGColor(gray: 1, alpha: 0.44),
            CGColor(gray: 1, alpha: 0.26),
            CGColor(gray: 1, alpha: 0.20),
            CGColor(gray: 1, alpha: 0.16),
        ]
    }

    private let cardLayer = CALayer()
    private let backHaloContainer = CALayer()
    private let backHaloMask = CAShapeLayer()
    private let backHaloLayer = CALayer()
    private let deepShadowLayer = CALayer()
    private let contactShadowLayer = CALayer()
    private let outerDarkKeylineLayer = CAShapeLayer()
    private let specularRimLayer = CAGradientLayer()
    private let specularRimMask = CAShapeLayer()

    private var lastCanvasFrame = CGRect.zero
    private var lastCornerRadii = CanvasCornerRadii.zero
    private var lastIsCropping = false
    private var isAnimatingEntrance = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        setupLayers()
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
        if !lastCanvasFrame.isEmpty {
            applyLayout()
        }
    }

    private func setupLayers() {
        guard let root = layer else { return }

        cardLayer.isGeometryFlipped = true
        cardLayer.masksToBounds = false
        root.addSublayer(cardLayer)

        // 1. 背後微光托底（內框以 evenOdd 挖空，不透出半透明視窗截圖）。
        backHaloContainer.isGeometryFlipped = true
        backHaloContainer.masksToBounds = false
        backHaloMask.isGeometryFlipped = true
        backHaloMask.fillRule = .evenOdd
        backHaloMask.fillColor = CGColor(gray: 1, alpha: 1)
        backHaloContainer.mask = backHaloMask

        backHaloLayer.isGeometryFlipped = true
        backHaloLayer.shadowColor = Style.haloColor
        backHaloLayer.shadowOpacity = Style.haloOpacity
        backHaloLayer.shadowRadius = Style.haloRadius
        backHaloLayer.shadowOffset = Style.haloOffset
        backHaloContainer.addSublayer(backHaloLayer)
        cardLayer.addSublayer(backHaloContainer)

        // 2. 深層高空投射陰影。
        deepShadowLayer.isGeometryFlipped = true
        deepShadowLayer.shadowColor = CGColor(gray: 0, alpha: 1)
        deepShadowLayer.shadowOpacity = Style.deepShadowOpacity
        deepShadowLayer.shadowRadius = Style.deepShadowRadius
        deepShadowLayer.shadowOffset = Style.deepShadowOffset
        cardLayer.addSublayer(deepShadowLayer)

        // 3. 近距離接觸陰影。
        contactShadowLayer.isGeometryFlipped = true
        contactShadowLayer.shadowColor = CGColor(gray: 0, alpha: 1)
        contactShadowLayer.shadowOpacity = Style.contactShadowOpacity
        contactShadowLayer.shadowRadius = Style.contactShadowRadius
        contactShadowLayer.shadowOffset = Style.contactShadowOffset
        cardLayer.addSublayer(contactShadowLayer)

        // 4. 最外側 1pt 深色收邊線。
        outerDarkKeylineLayer.isGeometryFlipped = true
        outerDarkKeylineLayer.fillColor = nil
        outerDarkKeylineLayer.strokeColor = Style.outerKeylineColor
        outerDarkKeylineLayer.lineWidth = 1
        outerDarkKeylineLayer.lineJoin = .miter
        cardLayer.addSublayer(outerDarkKeylineLayer)

        // 5. 外側 1pt 頂光立體亮邊（垂直漸層＋外框遮罩）。
        specularRimLayer.isGeometryFlipped = true
        specularRimLayer.startPoint = CGPoint(x: 0.5, y: 0)
        specularRimLayer.endPoint = CGPoint(x: 0.5, y: 1)
        specularRimLayer.locations = Style.rimLocations
        specularRimLayer.colors = Style.annotateRimColors

        specularRimMask.isGeometryFlipped = true
        specularRimMask.fillColor = nil
        specularRimMask.strokeColor = CGColor(gray: 1, alpha: 1)
        specularRimMask.lineWidth = 1
        specularRimMask.lineJoin = .miter
        specularRimLayer.mask = specularRimMask
        cardLayer.addSublayer(specularRimLayer)

        updateBackingScale()
    }

    private func updateBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        for target in [
            layer, cardLayer, backHaloContainer, backHaloMask, backHaloLayer,
            deepShadowLayer, contactShadowLayer, outerDarkKeylineLayer, specularRimLayer, specularRimMask,
        ] {
            target?.contentsScale = scale
        }
    }

    /// 同步畫布座標、圓角與模式；縮放與平移時透過裁切限制最大 GPU 圖層尺寸。
    func update(canvasFrame: CGRect, cornerRadii: CanvasCornerRadii, isCropping: Bool) {
        if isAnimatingEntrance {
            finishEntrance()
        }
        lastCanvasFrame = canvasFrame
        lastCornerRadii = cornerRadii
        lastIsCropping = isCropping
        applyLayout()
    }

    private func applyLayout() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        guard let layout = ElevationGeometry.clamped(
            canvas: lastCanvasFrame, in: bounds, radii: lastCornerRadii
        ) else {
            cardLayer.isHidden = true
            return
        }
        cardLayer.isHidden = false

        let localBounds = CGRect(origin: .zero, size: layout.rect.size)
        cardLayer.bounds = localBounds
        cardLayer.position = CGPoint(x: layout.rect.midX, y: layout.rect.midY)

        let cardPath = layout.cornerRadii.path(in: localBounds)

        // 背後微光與挖空遮罩：容器與 mask 需涵蓋外擴區域，否則 Core Animation 會以 mask.bounds 裁掉外部光暈。
        let expand = Style.haloMaskExpand
        let haloFrame = localBounds.insetBy(dx: -expand, dy: -expand)
        let innerInHalo = CGRect(origin: CGPoint(x: expand, y: expand), size: localBounds.size)
        backHaloContainer.frame = haloFrame
        backHaloLayer.frame = innerInHalo
        backHaloLayer.shadowPath = cardPath
        let maskBounds = CGRect(origin: .zero, size: haloFrame.size)
        let maskPath = CGMutablePath()
        maskPath.addRect(maskBounds)
        maskPath.addPath(layout.cornerRadii.path(in: innerInHalo))
        backHaloMask.frame = maskBounds
        backHaloMask.path = maskPath

        // 高空投射陰影：略微水平內縮，強化頂光懸浮層次。
        deepShadowLayer.frame = localBounds
        let dx = min(Style.deepShadowInsetX, localBounds.width / 6)
        deepShadowLayer.shadowPath = layout.cornerRadii.path(
            in: localBounds.insetBy(dx: dx, dy: 0))

        // 近距離接觸陰影。
        contactShadowLayer.frame = localBounds
        contactShadowLayer.shadowPath = cardPath

        // 外側深色收邊線（+1.0…+2.0pt）。
        outerDarkKeylineLayer.frame = localBounds
        outerDarkKeylineLayer.path = layout.cornerRadii.path(in: localBounds, inset: Style.outerKeylineInset)

        // 外側頂光立體亮邊（0.0…+1.0pt）。
        let pad = Style.rimPad
        let rimFrame = localBounds.insetBy(dx: -pad, dy: -pad)
        specularRimLayer.frame = rimFrame
        specularRimLayer.colors = lastIsCropping ? Style.cropRimColors : Style.annotateRimColors
        let innerInRim = CGRect(origin: CGPoint(x: pad, y: pad), size: localBounds.size)
        specularRimMask.frame = CGRect(origin: .zero, size: rimFrame.size)
        specularRimMask.path = layout.cornerRadii.path(in: innerInRim, inset: Style.rimInset)
    }

    /// 準備進場浮起狀態：先對齊截圖原本的螢幕位置並壓低陰影。
    func prepareEntrance(from start: CGRect, to target: CGRect) {
        guard target.width > 0, target.height > 0 else { return }
        isAnimatingEntrance = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let sx = start.width / target.width
        let sy = start.height / target.height
        let tx = start.midX - target.midX
        let ty = start.midY - target.midY
        var transform = CATransform3DMakeTranslation(tx, ty, 0)
        transform = CATransform3DScale(transform, sx, sy, 1)
        cardLayer.transform = transform
        cardLayer.opacity = 0
        deepShadowLayer.shadowRadius = Style.entranceShadowRadius
        deepShadowLayer.shadowOffset = Style.entranceShadowOffset
        CATransaction.commit()
    }

    /// 同步執行動畫：畫布離地浮起，陰影向深處展開、亮邊浮現。
    func animateEntrance(duration: CFTimeInterval, timingFunction: CAMediaTimingFunction?) {
        guard isAnimatingEntrance else { return }

        let fromTransform = cardLayer.transform
        let fromOpacity = cardLayer.opacity
        let fromRadius = deepShadowLayer.shadowRadius
        let fromOffset = deepShadowLayer.shadowOffset

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardLayer.transform = CATransform3DIdentity
        cardLayer.opacity = 1
        deepShadowLayer.shadowRadius = Style.deepShadowRadius
        deepShadowLayer.shadowOffset = Style.deepShadowOffset
        CATransaction.commit()

        func add(_ keyPath: String, from: Any, to: Any, on layer: CALayer) {
            let anim = CABasicAnimation(keyPath: keyPath)
            anim.fromValue = from
            anim.toValue = to
            anim.duration = duration
            anim.timingFunction = timingFunction
            layer.add(anim, forKey: "entrance.\(keyPath)")
        }
        add("transform", from: fromTransform, to: CATransform3DIdentity, on: cardLayer)
        add("opacity", from: fromOpacity, to: Float(1), on: cardLayer)
        add("shadowRadius", from: fromRadius, to: Style.deepShadowRadius, on: deepShadowLayer)
        add("shadowOffset", from: fromOffset, to: Style.deepShadowOffset, on: deepShadowLayer)
    }

    func finishEntrance() {
        isAnimatingEntrance = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardLayer.removeAllAnimations()
        deepShadowLayer.removeAllAnimations()
        cardLayer.transform = CATransform3DIdentity
        cardLayer.opacity = 1
        deepShadowLayer.shadowRadius = Style.deepShadowRadius
        deepShadowLayer.shadowOffset = Style.deepShadowOffset
        CATransaction.commit()
    }
}
