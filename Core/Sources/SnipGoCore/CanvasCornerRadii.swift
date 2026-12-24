import CoreGraphics

/// 畫布可視區域四角的透明圓角半徑（影像像素或 view point，原點左上）。
public struct CanvasCornerRadii: Equatable, Sendable {
    public var topLeft: CGFloat
    public var topRight: CGFloat
    public var bottomRight: CGFloat
    public var bottomLeft: CGFloat

    public static let zero = CanvasCornerRadii(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0)

    public init(topLeft: CGFloat, topRight: CGFloat, bottomRight: CGFloat, bottomLeft: CGFloat) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    public init(uniform radius: CGFloat) {
        self.init(topLeft: radius, topRight: radius, bottomRight: radius, bottomLeft: radius)
    }

    public var isZero: Bool {
        topLeft == 0 && topRight == 0 && bottomRight == 0 && bottomLeft == 0
    }

    /// 依縮放倍率換算成螢幕 point，並限制不超過矩形短邊一半。
    public func scaled(by factor: CGFloat, clampedTo size: CGSize) -> CanvasCornerRadii {
        let limit = max(0, min(size.width, size.height) / 2)
        return CanvasCornerRadii(
            topLeft: min(max(topLeft * factor, 0), limit),
            topRight: min(max(topRight * factor, 0), limit),
            bottomRight: min(max(bottomRight * factor, 0), limit),
            bottomLeft: min(max(bottomLeft * factor, 0), limit))
    }

    /// 產生支援四角獨立圓角的矩形路徑（原點左上）。`inset < 0` 外擴時僅圓角同步外擴，直角維持銳利。
    public func path(in rect: CGRect, inset: CGFloat = 0) -> CGPath {
        let box = rect.insetBy(dx: inset, dy: inset)
        guard !box.isEmpty, !box.isNull else { return CGPath(rect: .zero, transform: nil) }
        if isZero { return CGPath(rect: box, transform: nil) }
        let limit = min(box.width, box.height) / 2
        func adjusted(_ radius: CGFloat) -> CGFloat {
            radius > 0 ? min(max(radius - inset, 0), limit) : 0
        }
        let tl = adjusted(topLeft), tr = adjusted(topRight)
        let br = adjusted(bottomRight), bl = adjusted(bottomLeft)
        if tl == 0, tr == 0, br == 0, bl == 0 { return CGPath(rect: box, transform: nil) }

        let path = CGMutablePath()
        path.move(to: CGPoint(x: box.midX, y: box.minY))
        path.addArc(
            tangent1End: CGPoint(x: box.maxX, y: box.minY),
            tangent2End: CGPoint(x: box.maxX, y: box.midY), radius: tr)
        path.addArc(
            tangent1End: CGPoint(x: box.maxX, y: box.maxY),
            tangent2End: CGPoint(x: box.midX, y: box.maxY), radius: br)
        path.addArc(
            tangent1End: CGPoint(x: box.minX, y: box.maxY),
            tangent2End: CGPoint(x: box.minX, y: box.midY), radius: bl)
        path.addArc(
            tangent1End: CGPoint(x: box.minX, y: box.minY),
            tangent2End: CGPoint(x: box.midX, y: box.minY), radius: tl)
        path.closeSubpath()
        return path
    }

    /// 偵測 `visibleRect`（影像像素，原點左上）四角的透明圓角半徑（單位：影像像素）。
    /// 只抽樣四個角落的小區塊，不複製整張影像。
    public static func detect(in image: CGImage, visibleRect: CGRect, unit: CGFloat) -> CanvasCornerRadii {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return .zero
        default:
            break
        }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let area = visibleRect.integral.intersection(bounds)
        let minSide = Int(min(area.width, area.height))
        guard minSide >= 8 else { return .zero }

        // macOS 視窗圓角一般不超過 48pt；只讀每個角落最多 (maxRadius + 4) 像素見方。
        let maxRadius = min(Int((48 * max(unit, 1)).rounded(.up)), minSide / 2)
        let patch = min(maxRadius + 4, minSide)

        return CanvasCornerRadii(
            topLeft: cornerRadius(
                in: image, origin: CGPoint(x: area.minX, y: area.minY),
                size: patch, flipX: false, flipY: false, maxRadius: maxRadius),
            topRight: cornerRadius(
                in: image, origin: CGPoint(x: area.maxX - CGFloat(patch), y: area.minY),
                size: patch, flipX: true, flipY: false, maxRadius: maxRadius),
            bottomRight: cornerRadius(
                in: image, origin: CGPoint(x: area.maxX - CGFloat(patch), y: area.maxY - CGFloat(patch)),
                size: patch, flipX: true, flipY: true, maxRadius: maxRadius),
            bottomLeft: cornerRadius(
                in: image, origin: CGPoint(x: area.minX, y: area.maxY - CGFloat(patch)),
                size: patch, flipX: false, flipY: true, maxRadius: maxRadius))
    }

    /// 沿 45° 對角線量測單一角落透明至不透明的交界點，推算圓角半徑並驗證兩側邊線確實不透明。
    private static func cornerRadius(
        in image: CGImage, origin: CGPoint, size: Int, flipX: Bool, flipY: Bool, maxRadius: Int
    ) -> CGFloat {
        guard let cropped = image.cropping(to: CGRect(x: origin.x, y: origin.y, width: CGFloat(size), height: CGFloat(size)))
        else { return 0 }
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: base, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard drawn else { return 0 }

        func alpha(_ dx: Int, _ dy: Int) -> UInt8 {
            let x = flipX ? size - 1 - dx : dx
            let y = flipY ? size - 1 - dy : dy
            return bytes[(y * size + x) * 4 + 3]
        }

        // 角點本身必須透明。
        guard alpha(0, 0) < 16 else { return 0 }

        // 沿 45° 對角線 (k, k) 找第一個不透明像素；圓弧與對角線正交，交界精確。
        let diagonalFactor: CGFloat = 1 - 1 / CGFloat(2).squareRoot()
        let maxStep = min(size - 1, Int((CGFloat(maxRadius) * diagonalFactor).rounded(.up)) + 2)
        var hit: Int?
        for k in 1...maxStep where alpha(k, k) >= 128 {
            hit = k
            break
        }
        guard let k = hit else { return 0 }

        let a0 = CGFloat(alpha(k - 1, k - 1))
        let a1 = CGFloat(alpha(k, k))
        let fraction = a1 > a0 ? min(max((127.5 - a0) / (a1 - a0), 0), 1) : 0.5
        let crossing = CGFloat(k) - 0.5 + fraction
        let radius = crossing / diagonalFactor
        guard radius >= 2, radius <= CGFloat(maxRadius) + 1 else { return 0 }

        // 確認超過圓角半徑後的兩側邊緣確實是不透明影像，避免將透明留白誤判為圓角。
        let probe = min(Int(radius.rounded(.up)) + 2, size - 1)
        guard alpha(probe, 1) >= 128, alpha(1, probe) >= 128 else { return 0 }
        return min(radius, CGFloat(maxRadius))
    }
}

/// 浮起圖層在舞台內的安全顯示範圍（避免 800% 縮放時配置超大 GPU 圖層）。
public struct ElevationLayout: Equatable, Sendable {
    public let rect: CGRect
    public let cornerRadii: CanvasCornerRadii

    public init(rect: CGRect, cornerRadii: CanvasCornerRadii) {
        self.rect = rect
        self.cornerRadii = cornerRadii
    }
}

public enum ElevationGeometry {
    /// 容納所有高空陰影與光暈的外擴安全邊距（point）。
    public static let defaultMargin: CGFloat = 120

    /// 將畫布矩形夾在 `stageBounds` 外擴 `margin` 的範圍內；被裁到螢幕外的那一側圓角歸零。
    public static func clamped(
        canvas: CGRect, in stageBounds: CGRect, radii: CanvasCornerRadii, margin: CGFloat = defaultMargin
    ) -> ElevationLayout? {
        guard !canvas.isEmpty, !canvas.isNull, !stageBounds.isEmpty else { return nil }
        let clip = stageBounds.insetBy(dx: -margin, dy: -margin)
        let clamped = canvas.intersection(clip)
        guard !clamped.isNull, !clamped.isEmpty else { return nil }

        let cutLeft = canvas.minX < clip.minX
        let cutRight = canvas.maxX > clip.maxX
        let cutTop = canvas.minY < clip.minY
        let cutBottom = canvas.maxY > clip.maxY

        let adjusted = CanvasCornerRadii(
            topLeft: (cutLeft || cutTop) ? 0 : radii.topLeft,
            topRight: (cutRight || cutTop) ? 0 : radii.topRight,
            bottomRight: (cutRight || cutBottom) ? 0 : radii.bottomRight,
            bottomLeft: (cutLeft || cutBottom) ? 0 : radii.bottomLeft)
        return ElevationLayout(rect: clamped, cornerRadii: adjusted)
    }
}
