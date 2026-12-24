import CoreGraphics
import Testing

@testable import SnipGoCore

struct CanvasCornerRadiiTests {
    /// 產生帶透明圓角的模擬視窗影像（原點左上，四角可分別指定半徑）。
    private func makeRoundedImage(
        width: Int, height: Int, radii: CanvasCornerRadii, opaqueFormat: Bool = false
    ) -> CGImage {
        let bitmapInfo: UInt32 = opaqueFormat
            ? CGImageAlphaInfo.noneSkipLast.rawValue
            : CGImageAlphaInfo.premultipliedLast.rawValue
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: bitmapInfo)!
        context.setFillColor(CGColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1))
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if radii.isZero {
            context.fill(rect)
        } else {
            // CGContext 原點在左下，翻轉到左上後再畫 `CanvasCornerRadii.path`。
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.addPath(radii.path(in: rect))
            context.fillPath()
        }
        return context.makeImage()!
    }

    @Test func opaqueImageHasZeroCornerRadii() {
        let opaque = makeRoundedImage(width: 200, height: 120, radii: .zero, opaqueFormat: true)
        let alphaOpaque = makeRoundedImage(width: 200, height: 120, radii: .zero, opaqueFormat: false)
        let full = CGRect(x: 0, y: 0, width: 200, height: 120)
        #expect(CanvasCornerRadii.detect(in: opaque, visibleRect: full, unit: 2) == .zero)
        #expect(CanvasCornerRadii.detect(in: alphaOpaque, visibleRect: full, unit: 2) == .zero)
    }

    @Test(arguments: [12.0, 20.0])
    func detectsUniformRoundedWindowCorners(pointRadius: Double) {
        let unit: CGFloat = 2
        let pixelRadius = CGFloat(pointRadius) * unit
        let image = makeRoundedImage(width: 400, height: 300, radii: CanvasCornerRadii(uniform: pixelRadius))
        let detected = CanvasCornerRadii.detect(
            in: image, visibleRect: CGRect(x: 0, y: 0, width: 400, height: 300), unit: unit)
        #expect(abs(detected.topLeft - pixelRadius) <= 1.5)
        #expect(abs(detected.topRight - pixelRadius) <= 1.5)
        #expect(abs(detected.bottomRight - pixelRadius) <= 1.5)
        #expect(abs(detected.bottomLeft - pixelRadius) <= 1.5)
    }

    @Test func detectsPerCornerRadiiAfterCropping() {
        let image = makeRoundedImage(width: 400, height: 300, radii: CanvasCornerRadii(uniform: 24))

        // 裁進視窗內部：四角皆不透明，應全為 0。
        let interior = CanvasCornerRadii.detect(
            in: image, visibleRect: CGRect(x: 40, y: 40, width: 320, height: 220), unit: 2)
        #expect(interior == .zero)

        // 只保留上半部：僅左上與右上維持圓角。
        let topHalf = CanvasCornerRadii.detect(
            in: image, visibleRect: CGRect(x: 0, y: 0, width: 400, height: 150), unit: 2)
        #expect(abs(topHalf.topLeft - 24) <= 1.5)
        #expect(abs(topHalf.topRight - 24) <= 1.5)
        #expect(topHalf.bottomLeft == 0 && topHalf.bottomRight == 0)

        // 只保留左下角區域：僅左下維持圓角。
        let bottomLeftOnly = CanvasCornerRadii.detect(
            in: image, visibleRect: CGRect(x: 0, y: 120, width: 180, height: 180), unit: 2)
        #expect(bottomLeftOnly.topLeft == 0 && bottomLeftOnly.topRight == 0 && bottomLeftOnly.bottomRight == 0)
        #expect(abs(bottomLeftOnly.bottomLeft - 24) <= 1.5)
    }

    @Test func ignoresTransparentMarginThatIsNotRoundedCorner() {
        // 右半邊整塊透明（非圓角）：不應誤判為圓角。
        let image = makeImage(width: 200, height: 120)
        let detected = CanvasCornerRadii.detect(
            in: image, visibleRect: CGRect(x: 0, y: 0, width: 200, height: 120), unit: 2)
        #expect(detected == .zero)
    }

    @Test func scaledClampsRadiiToHalfShortestSide() {
        let radii = CanvasCornerRadii(topLeft: 40, topRight: 20, bottomRight: 10, bottomLeft: 60)
        let scaled = radii.scaled(by: 0.5, clampedTo: CGSize(width: 30, height: 100))
        #expect(scaled == CanvasCornerRadii(topLeft: 15, topRight: 10, bottomRight: 5, bottomLeft: 15))
    }

    @Test func elevationClampingPreservesOnScreenRectAndZeroesOffScreenCorners() {
        let stage = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let radii = CanvasCornerRadii(uniform: 12)

        // 一般顯示於舞台中央：尺寸與圓角完全保留。
        let normalCanvas = CGRect(x: 300, y: 200, width: 600, height: 400)
        let normal = ElevationGeometry.clamped(canvas: normalCanvas, in: stage, radii: radii)
        #expect(normal == ElevationLayout(rect: normalCanvas, cornerRadii: radii))

        // 800% 放大並往左上靠齊（右、下緣超出安全邊距）：左／上邊緣精確保留，右／下裁到 +120pt 且離屏圓角歸零。
        let zoomedCanvas = CGRect(x: 40, y: 60, width: 11000, height: 7000)
        let zoomed = ElevationGeometry.clamped(canvas: zoomedCanvas, in: stage, radii: radii, margin: 120)
        #expect(zoomed == ElevationLayout(
            rect: CGRect(x: 40, y: 60, width: 1470 + 120 - 40, height: 956 + 120 - 60),
            cornerRadii: CanvasCornerRadii(topLeft: 12, topRight: 0, bottomRight: 0, bottomLeft: 0)))
    }
}
