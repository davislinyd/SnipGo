import CoreGraphics
import CoreText
import Foundation

/// 編輯器預覽與匯出共用。`unit` 是螢幕倍率，線寬、字級與馬賽克格都以它換算成像素。
public enum Renderer {
    static let mosaicBlock: CGFloat = 12
    private static let spotlightDim: CGFloat = 0.55
    private static let highlightAlpha: CGFloat = 0.4

    /// 標註 → 裁剪 → 縮放。
    static func render(_ original: CGImage, recipe: EditRecipe, unit: CGFloat) -> CGImage? {
        let area = recipe.crop.flatMap { CropGeometry.normalized($0, in: CGSize(width: original.width, height: original.height)) }
        let source: CGImage?
        if recipe.layers.isEmpty {
            source = area.map { original.cropping(to: $0) } ?? original
        } else {
            source = annotated(original, recipe.layers, unit: unit, crop: area)
        }
        guard let source else { return nil }

        // JPEG 沒有透明度，先鋪白底（否則視窗圓角會變黑）。
        let isOpaque = recipe.format == .jpeg
        if recipe.scale == .full, !isOpaque { return source }
        return resized(source, by: CGFloat(recipe.scale.rawValue) / 100, isOpaque: isOpaque)
    }

    /// 顯示用縮圖，含標註與裁剪；不放大。
    public static func thumbnail(
        _ image: CGImage, _ layers: [AnnotationLayer], unit: CGFloat, crop: CGRect? = nil, fitting limit: CGSize
    ) -> CGImage? {
        let area = crop.flatMap { CropGeometry.normalized($0, in: CGSize(width: image.width, height: image.height)) }
        let source: CGImage?
        if layers.isEmpty {
            source = area.map { image.cropping(to: $0) } ?? image
        } else {
            source = annotated(image, layers, unit: unit, crop: area)
        }
        guard let source else { return nil }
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

    /// 原始尺寸的標註結果；指定 `crop` 時只輸出該範圍（像素座標，原點左上）。
    public static func annotated(
        _ image: CGImage, _ layers: [AnnotationLayer], unit: CGFloat, crop: CGRect? = nil
    ) -> CGImage? {
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let area = crop.flatMap { CropGeometry.normalized($0, in: full.size) } ?? full
        let width = Int(area.width), height = Int(area.height)
        guard width >= 1, height >= 1,
              let context = bitmap(width: width, height: height, like: image, alpha: .premultipliedFirst)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: -area.minX, y: -area.minY)
        if area == full {
            drawImage(image, in: full, context: context)
        } else if let slice = image.cropping(to: area) {
            drawImage(slice, in: area, context: context)
        } else {
            return nil
        }
        draw(layers, over: image, unit: unit, in: context)
        return context.makeImage()
    }

    /// 只套用可見的馬賽克、貼圖與裁剪，供 OCR 使用。
    public static func redacted(
        _ image: CGImage, _ layers: [AnnotationLayer], unit: CGFloat, crop: CGRect? = nil
    ) -> CGImage? {
        let area = crop.flatMap { CropGeometry.normalized($0, in: CGSize(width: image.width, height: image.height)) }
        let kept = layers.filter {
            switch $0.annotation {
            case .mosaic, .image: !$0.isHidden
            default: false
            }
        }
        if kept.isEmpty {
            return area.map { image.cropping(to: $0) } ?? image
        }
        return annotated(image, kept, unit: unit, crop: area)
    }

    /// 在原點左上的 context 中正向畫出影像。
    public static func drawImage(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    /// `context` 使用原圖像素座標、原點左上。依陣列順序由下到上；
    /// 多個聚光燈共用一層暗場，畫在最上面那個聚光燈的位置。
    public static func draw(_ layers: [AnnotationLayer], over image: CGImage, unit: CGFloat, in context: CGContext) {
        let visible = layers.filter { !$0.isHidden }
        let spotlights = visible.compactMap { if case .spotlight(let rect) = $0.annotation { rect } else { nil } }
        let dimmed = visible.last { if case .spotlight = $0.annotation { true } else { false } }?.id
        let numbers = layers.stepNumbers
        let pictures = visible.compactMap {
            if case .image(let picture, let rect) = $0.annotation { (picture.image, rect) } else { nil }
        }
        let hasMosaic = visible.contains { if case .mosaic = $0.annotation { true } else { false } }
        // 馬賽克取樣原圖加所有貼圖：貼圖在馬賽克之上時本來就蓋住，結果等同取樣下方內容。
        let source = pictures.isEmpty || !hasMosaic ? image : composite(image, pictures) ?? image
        for layer in visible {
            context.saveGState()
            switch layer.annotation {
            case .line(let nodes, let style, let hasArrow):
                drawLine(Spline.polyline(through: nodes), style: style, hasArrow: hasArrow, unit: unit, in: context)
            case .rectangle(let rect, let style):
                apply(style, unit: unit, to: context)
                context.stroke(rect)
            case .highlight(let points, let color, let width):
                drawHighlight(points, color: color.cgColor, width: width * unit, in: context)
            case .step(let center, let color, let size):
                drawStep(
                    numbers[layer.id] ?? 0, at: center, color: color, diameter: size * unit, unit: unit, in: context)
            case .text(let string, let origin, let style, let colors):
                drawText(string, at: origin, style: style, colors: colors, unit: unit, in: context)
            case .emoji(let symbol, let center, let size):
                drawEmoji(symbol, at: center, size: size * unit, in: context)
            case .mosaic(let rect):
                drawMosaic(rect, of: source, block: mosaicBlock * unit, in: context)
            case .image(let picture, let rect):
                context.interpolationQuality = .high
                drawImage(picture.image, in: rect, context: context)
            case .spotlight:
                guard layer.id == dimmed else { break }
                drawSpotlight(
                    spotlights, over: CGRect(x: 0, y: 0, width: image.width, height: image.height), unit: unit,
                    in: context)
            }
            context.restoreGState()
        }
    }

    private static func composite(_ image: CGImage, _ pictures: [(CGImage, CGRect)]) -> CGImage? {
        guard let context = bitmap(width: image.width, height: image.height, like: image, alpha: .premultipliedFirst)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(image.height))
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        drawImage(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height), context: context)
        for (picture, rect) in pictures { drawImage(picture, in: rect, context: context) }
        return context.makeImage()
    }

    /// 指定字型不存在時退回系統粗體。
    public static func font(_ style: TextStyle, size: CGFloat) -> CTFont {
        if let family = style.fontFamily {
            let descriptor = CTFontDescriptorCreateWithAttributes(
                [kCTFontFamilyNameAttribute: family] as CFDictionary)
            let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
            if CTFontCopyFamilyName(font) as String == family { return font }
        }
        return CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)!
    }

    /// 文字佔用的範圍（像素），含底色或框線。
    public static func textRect(_ string: String, at origin: CGPoint, style: TextStyle, unit: CGFloat) -> CGRect {
        let block = textBlock(textLines(string, style: style, colors: [], unit: unit), at: origin)
        return style.hasBackground || style.hasBorder ? textBox(block, style: style, unit: unit) : block
    }

    private static func textBlock(_ lines: [TextLine], at origin: CGPoint) -> CGRect {
        CGRect(
            origin: origin,
            size: CGSize(width: lines.map(\.width).max() ?? 0, height: lines.reduce(0) { $0 + $1.height }))
    }

    /// 底色與框線的外緣：文字區塊四周留字級四分之一的內距。
    private static func textBox(_ block: CGRect, style: TextStyle, unit: CGFloat) -> CGRect {
        let pad = style.size * 0.25 * unit
        return block.insetBy(dx: -pad, dy: -pad)
    }

    private struct TextLine {
        let line: CTLine
        let width: CGFloat
        let ascent: CGFloat
        let height: CGFloat
    }

    /// 以換行分段；空行仍佔一行高度。
    private static func textLines(
        _ string: String, style: TextStyle, colors: [TextColorRun], unit: CGFloat
    ) -> [TextLine] {
        let font = font(style, size: style.size * unit)
        let colorKey = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
        let text = NSMutableAttributedString(string: string, attributes: [
            .init(kCTFontAttributeName as String): font, colorKey: style.color.cgColor,
        ])
        for run in colors {
            let range = run.range.clamped(to: 0..<text.length)
            text.addAttribute(colorKey, value: run.color.cgColor, range: NSRange(range))
        }
        var location = 0
        return (string as NSString).components(separatedBy: "\n").map { part in
            let length = (part as NSString).length
            let line = CTLineCreateWithAttributedString(
                text.attributedSubstring(from: NSRange(location: location, length: length)))
            location += length + 1
            var ascent: CGFloat = 0, descent: CGFloat = 0
            let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            // 中文等替代字型可能比指定字型高。
            ascent = max(ascent, CTFontGetAscent(font))
            descent = max(descent, CTFontGetDescent(font))
            return TextLine(line: line, width: width, ascent: ascent, height: ascent + descent + CTFontGetLeading(font))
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

    private static func apply(_ style: LineStyle, unit: CGFloat, to context: CGContext) {
        let width = style.width * unit
        context.setStrokeColor(style.color.cgColor)
        context.setFillColor(style.color.cgColor)
        context.setLineWidth(width)
        switch style.dash {
        case .solid: break
        case .dashed: context.setLineDash(phase: 0, lengths: [width * 3, width * 2])
        case .dotted:
            // 零長度線段加圓頭即為圓點。
            context.setLineCap(.round)
            context.setLineDash(phase: 0, lengths: [0.01, width * 2])
        }
    }

    private static func drawLine(
        _ path: [CGPoint], style: LineStyle, hasArrow: Bool, unit: CGFloat, in context: CGContext
    ) {
        guard let end = path.last else { return }
        let length = zip(path, path.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        guard length >= 1 else { return }
        var shaft = path
        var head: [CGPoint] = []
        if hasArrow {
            let size = min((10 + style.width * 2) * unit, length)
            // 線身止於箭簇底部，避免從尖端凸出。
            var remaining = size
            while shaft.count > 1 {
                let a = shaft[shaft.count - 2], b = shaft[shaft.count - 1]
                let step = hypot(b.x - a.x, b.y - a.y)
                if step > remaining {
                    let t = remaining / step
                    shaft[shaft.count - 1] = CGPoint(x: b.x + (a.x - b.x) * t, y: b.y + (a.y - b.y) * t)
                    break
                }
                remaining -= step
                shaft.removeLast()
            }
            // 箭簇方向取底部到尖端，彎曲時也貼合線的走向。
            let base = shaft[shaft.count - 1]
            let span = hypot(end.x - base.x, end.y - base.y)
            if span > 0 {
                let dx = (end.x - base.x) / span, dy = (end.y - base.y) / span
                let tail = CGPoint(x: end.x - dx * size, y: end.y - dy * size), half = size * 0.625
                head = [
                    end, CGPoint(x: tail.x - dy * half, y: tail.y + dx * half),
                    CGPoint(x: tail.x + dy * half, y: tail.y - dx * half),
                ]
            }
        }
        context.setLineCap(style.dash == .dashed ? .butt : .round)
        context.setLineJoin(.round)
        apply(style, unit: unit, to: context)
        context.addLines(between: shaft)
        context.strokePath()
        if !head.isEmpty {
            context.addLines(between: head)
            context.fillPath()
        }
    }

    /// 整筆一次描邊，重疊處不會加深。
    private static func drawHighlight(_ points: [CGPoint], color: CGColor, width: CGFloat, in context: CGContext) {
        guard let first = points.first else { return }
        context.setStrokeColor(color.copy(alpha: highlightAlpha) ?? color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addLines(between: points.count > 1 ? points : [first, first])
        context.strokePath()
    }

    private static func drawSpotlight(_ areas: [CGRect], over bounds: CGRect, unit: CGFloat, in context: CGContext) {
        context.saveGState()
        // 只蓋在已有內容上，視窗截圖的透明邊角維持透明。
        context.setBlendMode(.sourceAtop)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setBlendMode(.normal)
        context.setFillColor(gray: 0, alpha: spotlightDim)
        context.fill(bounds)
        context.setBlendMode(.clear)
        for area in areas {
            let radius = min(6 * unit, area.width / 2, area.height / 2)
            context.addPath(CGPath(roundedRect: area, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private static func drawStep(
        _ number: Int, at center: CGPoint, color: AnnotationColor, diameter: CGFloat, unit: CGFloat,
        in context: CGContext
    ) {
        let circle = CGRect(origin: center, size: .zero).insetBy(dx: -diameter / 2, dy: -diameter / 2)
        context.setFillColor(color.cgColor)
        context.fillEllipse(in: circle)
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineWidth(1.5 * unit)
        context.strokeEllipse(in: circle.insetBy(dx: 0.75 * unit, dy: 0.75 * unit))

        // 黃底配白字看不清楚。
        let ink = CGColor(gray: color == .yellow ? 0.1 : 1, alpha: 1)
        let size = diameter * (number < 10 ? 0.58 : 0.46)
        let line = textLine(String(number), color: ink, font: CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)!)
        let glyphs = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: center.x - glyphs.midX, y: center.y + glyphs.midY)
        CTLineDraw(line, context)
    }

    private static func drawEmoji(_ symbol: String, at center: CGPoint, size: CGFloat, in context: CGContext) {
        let font = CTFontCreateWithName("AppleColorEmoji" as CFString, size, nil)
        let line = textLine(symbol, color: CGColor(gray: 0, alpha: 1), font: font)
        // 字形是邊長等於字級的正方形。
        let glyphs = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: center.x - glyphs.midX, y: center.y + glyphs.midY)
        CTLineDraw(line, context)
    }

    private static func textLine(_ string: String, color: CGColor, font: CTFont) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            .init(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
    }

    private static func drawText(
        _ string: String, at origin: CGPoint, style: TextStyle, colors: [TextColorRun], unit: CGFloat,
        in context: CGContext
    ) {
        let lines = textLines(string, style: style, colors: colors, unit: unit)
        let block = textBlock(lines, at: origin)
        if style.hasBackground || style.hasBorder {
            let border = 2 * unit
            // 描邊內縮半寬，整條線落在 `textRect` 內。
            let box = textBox(block, style: style, unit: unit).insetBy(dx: border / 2, dy: border / 2)
            let path = CGPath(roundedRect: box, cornerWidth: 3 * unit, cornerHeight: 3 * unit, transform: nil)
            if style.hasBackground {
                context.setFillColor(gray: 1, alpha: 1)
                context.addPath(path)
                context.fillPath()
            }
            if style.hasBorder {
                context.setStrokeColor(style.color.cgColor)
                context.setLineWidth(border)
                context.addPath(path)
                context.strokePath()
            }
        }
        let shift: CGFloat = switch style.alignment {
        case .left: 0
        case .center: 0.5
        case .right: 1
        }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        var top = origin.y
        for line in lines {
            context.textPosition = CGPoint(x: origin.x + (block.width - line.width) * shift, y: top + line.ascent)
            CTLineDraw(line.line, context)
            top += line.height
        }
    }

    private static func bitmap(width: Int, height: Int, like image: CGImage, alpha: CGImageAlphaInfo) -> CGContext? {
        guard let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }
}
