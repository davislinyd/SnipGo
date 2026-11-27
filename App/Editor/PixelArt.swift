import AppKit
import SwiftUI

/// 像素畫的基本單位（point）。1x 與 2x 螢幕上都是整數倍裝置像素。
nonisolated let pixelUnit: CGFloat = 3

/// 以字元描述的像素圖；`.` 為透明，其餘依調色盤上色。
struct PixelSprite: View {
    let rows: [String]
    var palette = PixelPalette()
    var unit = pixelUnit

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, _ in
            for (y, row) in rows.enumerated() {
                for (x, key) in row.enumerated() {
                    guard let color = palette[key] else { continue }
                    context.fill(
                        Path(CGRect(x: CGFloat(x) * unit, y: CGFloat(y) * unit, width: unit, height: unit)),
                        with: .color(color))
                }
            }
        }
        .frame(width: CGFloat(rows.first?.count ?? 0) * unit, height: CGFloat(rows.count) * unit)
        .accessibilityHidden(true)
    }
}

/// `a`／`h`／`s` 是隨目前顏色變化的主色、亮面與暗面。
nonisolated struct PixelPalette {
    var accent = Color(red: 0.62, green: 0.65, blue: 0.72)

    subscript(key: Character) -> Color? {
        switch key {
        case "k": Color(hex: 0x1b1226)
        case "w": Color(hex: 0xfdf6e3)
        case "l": Color(hex: 0xc3ccda)
        case "g": Color(hex: 0x808aa2)
        case "d": Color(hex: 0x454d68)
        case "n": Color(hex: 0x2d3a72)
        case "N": Color(hex: 0x171f45)
        case "t": Color(hex: 0xe0a96a)
        case "b": Color(hex: 0xa8653a)
        case "B": Color(hex: 0x633625)
        case "y": Color(hex: 0xffdc66)
        case "Y": Color(hex: 0xc6861f)
        case "a": accent
        case "h": accent.mix(with: .white, by: 0.55)
        case "s": accent.mix(with: .black, by: 0.38)
        default: nil
        }
    }
}

extension Color {
    nonisolated init(hex: Int) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255,
            blue: Double(hex & 0xff) / 255)
    }
}

/// 中文像素字：俐方體11號關閉反鋸齒畫成點陣，再以鄰近取樣放大。
struct PixelText: View {
    let string: String
    var color = Color(hex: 0xfdf6e3)
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        // 2x 螢幕一格佔 3 個裝置像素；1x 螢幕維持 1 倍避免格子大小不一。
        let unit: CGFloat = displayScale >= 2 ? 1.5 : 1
        if let image = Self.raster(string) {
            let size = CGSize(width: CGFloat(image.width) * unit, height: CGFloat(image.height) * unit)
            let glyphs = Image(decorative: image, scale: 1).interpolation(.none).resizable().renderingMode(.template)
            ZStack {
                glyphs.foregroundStyle(Color(hex: 0x1b1226)).offset(x: unit, y: unit)
                glyphs.foregroundStyle(color)
            }
            .frame(width: size.width, height: size.height)
            .accessibilityRepresentation { Text(string) }
        }
    }

    /// 俐方體11號（SIL OFL 1.1）；12 點時字型的一格正好是一個像素。
    private static let font: CTFont = {
        guard let url = Bundle.main.url(forResource: "Cubic_11", withExtension: "ttf"),
              let descriptor = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first
        else {
            Log.app.error("pixel font missing")
            return CTFontCreateUIFontForLanguage(.system, 12, nil)!
        }
        return CTFontCreateWithFontDescriptor(descriptor, 12, nil)
    }()

    private static func raster(_ string: String) -> CGImage? {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
            .init(kCTFontAttributeName as String): font,
            .init(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
        ]))
        let width = Int(CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up))
        let descent = CTFontGetDescent(font).rounded()
        let height = Int(CTFontGetAscent(font).rounded() + descent)
        guard width > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setShouldAntialias(false)
        context.setShouldSmoothFonts(false)
        context.setShouldSubpixelPositionFonts(false)
        context.setShouldSubpixelQuantizeFonts(false)
        // 基線落在整數像素上，字型的格子才對得齊。
        context.textPosition = CGPoint(x: 0, y: descent)
        CTLineDraw(line, context)
        return context.makeImage()
    }
}

/// 以像素格切角的矩形。
nonisolated struct PixelRectShape: Shape {
    /// 切掉的角落格數。
    var notch = 2
    var unit: CGFloat = 3

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // 由外而內逐列加寬，形成階梯狀圓角。
        for step in 0..<notch {
            let inset = CGFloat(notch - step) * unit
            let y = CGFloat(step) * unit
            path.addRect(CGRect(x: rect.minX + inset, y: rect.minY + y, width: rect.width - inset * 2, height: unit))
            path.addRect(CGRect(
                x: rect.minX + inset, y: rect.maxY - y - unit, width: rect.width - inset * 2, height: unit))
        }
        let edge = CGFloat(notch) * unit
        path.addRect(CGRect(x: rect.minX, y: rect.minY + edge, width: rect.width, height: rect.height - edge * 2))
        return path
    }
}

/// RPG 對話視窗：深藍底、白色像素框。
struct PixelWindow: View {
    var fill = [Color(hex: 0x1d2757), Color(hex: 0x080b1c)]

    var body: some View {
        ZStack {
            PixelRectShape().fill(Color(hex: 0x1b1226))
            PixelRectShape().fill(Color(hex: 0xfdf6e3)).padding(pixelUnit)
            PixelRectShape(notch: 1).fill(Color(hex: 0x1b1226)).padding(pixelUnit * 2)
            PixelRectShape(notch: 1)
                .fill(LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom))
                .padding(pixelUnit * 3)
        }
    }
}

/// 筆盒的木板：深色外框、受光上緣、板縫與四角金屬包邊。
struct PixelWood: View {
    /// 後壁較暗，且四角有金屬包邊。
    var isBack = false

    var body: some View {
        Canvas { context, size in
            let u = pixelUnit
            let columns = Int(size.width / u), rows = Int(size.height / u)
            func fill(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ hex: Int) {
                context.fill(
                    Path(CGRect(x: CGFloat(x) * u, y: CGFloat(y) * u, width: CGFloat(width) * u, height: CGFloat(height) * u)),
                    with: .color(Color(hex: hex)))
            }
            fill(1, 0, columns - 2, rows, 0x1b1226)
            fill(0, 1, columns, rows - 2, 0x1b1226)
            fill(1, 1, columns - 2, rows - 2, isBack ? 0x4a2a22 : 0xa8653a)
            fill(2, 1, columns - 4, 1, isBack ? 0x7a4630 : 0xe0a96a)
            // 板縫與木紋。
            for y in stride(from: 5, to: rows - 2, by: 4) {
                fill(1, y, columns - 2, 1, isBack ? 0x2f1a1a : 0x83492f)
                for x in stride(from: 4 + y * 7 % 11, to: columns - 6, by: 17) {
                    fill(x, y - 2, 4, 1, isBack ? 0x3b211e : 0x93552f)
                }
            }
            fill(1, rows - 2, columns - 2, 1, isBack ? 0x2f1a1a : 0x633625)
            // 金屬包角與鉚釘。
            guard isBack else { return }
            for (x, y) in [(1, 1), (columns - 5, 1), (1, rows - 5), (columns - 5, rows - 5)] {
                fill(x, y, 4, 4, 0xc6861f)
                fill(x, y, 3, 3, 0xffdc66)
                fill(x + 1, y + 1, 1, 1, 0x633625)
            }
        }
    }
}
