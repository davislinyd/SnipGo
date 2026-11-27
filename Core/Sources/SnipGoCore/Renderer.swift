import CoreGraphics
import CoreText
import Foundation

/// 編輯器預覽與匯出共用。`unit` 是螢幕倍率，線寬、字級與馬賽克格都以它換算成像素。
public enum Renderer {
    static let lineWidth: CGFloat = 3
    public static let fontSize: CGFloat = 18
    static let mosaicBlock: CGFloat = 12

    /// 標註 → 縮放。
    static func render(_ original: CGImage, recipe: EditRecipe, unit: CGFloat) -> CGImage? {
        guard let source = recipe.annotations.isEmpty
            ? original : annotated(original, recipe.annotations, unit: unit)
        else { return nil }

        // JPEG 沒有透明度，先鋪白底（否則視窗圓角會變黑）。
        let isOpaque = recipe.format == .jpeg
        if recipe.scale == .full, !isOpaque { return source }
        return resized(source, by: CGFloat(recipe.scale.rawValue) / 100, isOpaque: isOpaque)
    }

    /// 顯示用縮圖，含標註；不放大。
    public static func thumbnail(
        _ image: CGImage, _ annotations: [Annotation], unit: CGFloat, fitting limit: CGSize
    ) -> CGImage? {
        guard let source = annotations.isEmpty ? image : annotated(image, annotations, unit: unit) else { return nil }
        let factor = min(1, limit.width / CGFloat(source.width), limit.height / CGFloat(source.height))
        return factor == 1 ? source : resized(source, by: factor, isOpaque: false)
    }

    private static func resized(_ source: CGImage, by factor: CGFloat, isOpaque: Bool) -> CGImage? {
        let width = max(1, Int((CGFloat(source.width) * factor).rounded()))
        let height = max(1, Int((CGFloat(source.height) * factor).rounded()))
        guard let context = bitmap(
            width: width, height: height, like: source, alpha: isOpaque ? .noneSkipFirst : .premultipliedFirst)
        else { return nil }

        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        if isOpaque {
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(bounds)
        }
        context.interpolationQuality = .high
        context.draw(source, in: bounds)
        return context.makeImage()
    }

    /// 原始尺寸的標註結果。
    public static func annotated(_ image: CGImage, _ annotations: [Annotation], unit: CGFloat) -> CGImage? {
        guard let context = bitmap(width: image.width, height: image.height, like: image, alpha: .premultipliedFirst)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(image.height))
        context.scaleBy(x: 1, y: -1)
        drawImage(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height), context: context)
        draw(annotations, over: image, unit: unit, in: context)
        return context.makeImage()
    }

    /// 只套用馬賽克，供 OCR 使用。
    public static func redacted(_ image: CGImage, _ annotations: [Annotation], unit: CGFloat) -> CGImage? {
        let mosaics = annotations.filter { if case .mosaic = $0 { true } else { false } }
        return mosaics.isEmpty ? image : annotated(image, mosaics, unit: unit)
    }

    /// 在原點左上的 context 中正向畫出影像。
    public static func drawImage(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    /// `context` 使用原圖像素座標、原點左上。馬賽克一律墊在其他標註下面。
    public static func draw(_ annotations: [Annotation], over image: CGImage, unit: CGFloat, in context: CGContext) {
        for case .mosaic(let rect) in annotations {
            drawMosaic(rect, of: image, block: mosaicBlock * unit, in: context)
        }
        for annotation in annotations {
            context.saveGState()
            switch annotation {
            case .arrow(let start, let end, let color):
                drawArrow(from: start, to: end, color: color.cgColor, unit: unit, in: context)
            case .rectangle(let rect, let color):
                context.setStrokeColor(color.cgColor)
                context.stroke(rect, width: lineWidth * unit)
            case .text(let string, let origin, let color):
                drawText(string, at: origin, color: color.cgColor, size: fontSize * unit, in: context)
            case .mosaic:
                break
            }
            context.restoreGState()
        }
    }

    private static func drawMosaic(_ rect: CGRect, of image: CGImage, block: CGFloat, in context: CGContext) {
        let area = rect.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !area.isEmpty, let crop = image.cropping(to: area) else { return }
        // 無條件捨去，格子只會比 `block` 大，不會更小。
        let columns = max(1, Int(area.width / block))
        let rows = max(1, Int(area.height / block))
        guard let averaged = blockMeans(of: crop, columns: columns, rows: rows) else { return }
        context.saveGState()
        // 取代而非疊加，半透明處才不會透出原始像素。
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        drawImage(averaged, in: area, context: context)
        context.restoreGState()
    }

    /// 每格一個像素，值為該格內像素的算術平均。不用縮放濾鏡，因其會跨格取樣。
    /// 用 `while` 與指標是為了讓 Debug 建置在整個螢幕大小時仍夠快。
    private static func blockMeans(of image: CGImage, columns: Int, rows: Int) -> CGImage? {
        let width = image.width, height = image.height
        guard let source = bitmap(width: width, height: height, like: image, alpha: .premultipliedFirst),
              let target = bitmap(width: columns, height: rows, like: image, alpha: .premultipliedFirst)
        else { return nil }
        source.setBlendMode(.copy)
        source.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let input = source.data?.assumingMemoryBound(to: UInt8.self),
              let output = target.data?.assumingMemoryBound(to: UInt8.self)
        else { return nil }
        let inputStride = source.bytesPerRow, outputStride = target.bytesPerRow

        for row in 0..<rows {
            let minY = row * height / rows, maxY = (row + 1) * height / rows
            for column in 0..<columns {
                let minX = column * width / columns, maxX = (column + 1) * width / columns
                var sum0 = 0, sum1 = 0, sum2 = 0, sum3 = 0
                var y = minY
                while y < maxY {
                    var pointer = input + y * inputStride + minX * 4
                    let end = input + y * inputStride + maxX * 4
                    while pointer < end {
                        sum0 &+= Int(pointer[0])
                        sum1 &+= Int(pointer[1])
                        sum2 &+= Int(pointer[2])
                        sum3 &+= Int(pointer[3])
                        pointer += 4
                    }
                    y += 1
                }
                let count = (maxX - minX) * (maxY - minY)
                let result = output + row * outputStride + column * 4
                result[0] = UInt8((sum0 + count / 2) / count)
                result[1] = UInt8((sum1 + count / 2) / count)
                result[2] = UInt8((sum2 + count / 2) / count)
                result[3] = UInt8((sum3 + count / 2) / count)
            }
        }
        return target.makeImage()
    }

    private static func drawArrow(
        from start: CGPoint, to end: CGPoint, color: CGColor, unit: CGFloat, in context: CGContext
    ) {
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length >= 1 else { return }
        let direction = CGVector(dx: (end.x - start.x) / length, dy: (end.y - start.y) / length)
        let head = min(16 * unit, length)
        let halfWidth = head * 0.625
        let base = CGPoint(x: end.x - direction.dx * head, y: end.y - direction.dy * head)

        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(lineWidth * unit)
        context.setLineCap(.round)
        context.strokeLineSegments(between: [start, base])
        context.addLines(between: [
            end,
            CGPoint(x: base.x - direction.dy * halfWidth, y: base.y + direction.dx * halfWidth),
            CGPoint(x: base.x + direction.dy * halfWidth, y: base.y - direction.dx * halfWidth),
        ])
        context.fillPath()
    }

    private static func drawText(
        _ string: String, at origin: CGPoint, color: CGColor, size: CGFloat, in context: CGContext
    ) {
        guard let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil) else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            .init(kCTForegroundColorAttributeName as String): color,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        var ascent: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, nil, nil)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: origin.x, y: origin.y + ascent)
        CTLineDraw(line, context)
    }

    private static func bitmap(width: Int, height: Int, like image: CGImage, alpha: CGImageAlphaInfo) -> CGContext? {
        guard let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }
}
