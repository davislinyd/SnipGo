import CoreGraphics

public enum VideoFormat: String, CaseIterable, Codable, Sendable {
    case mp4, gif

    public var fileExtension: String { rawValue }
    public var frameRates: [Int] { self == .mp4 ? [15, 24, 30, 60] : [5, 8, 10, 12, 15] }
    public var defaultFrameRate: Int { self == .mp4 ? 30 : 12 }
}

public enum AspectRatio: String, CaseIterable, Codable, Sendable {
    case free, wide, standard, square

    /// 寬 ÷ 高；任意比例為 nil。
    public var value: CGFloat? {
        switch self {
        case .free: nil
        case .wide: 16.0 / 9
        case .standard: 4.0 / 3
        case .square: 1
        }
    }
}

/// 文字傾斜方向。
public enum WatermarkDirection: String, CaseIterable, Codable, Sendable {
    case rising, horizontal, falling

    /// 逆時針旋轉角度（弧度），座標原點在左下（Core Image）。
    public var angle: CGFloat {
        switch self {
        case .rising: .pi / 4
        case .horizontal: 0
        case .falling: -.pi / 4
        }
    }
}

public struct Watermark: Codable, Equatable, Sendable {
    public var isEnabled = false
    public var text = ""
    public var direction = WatermarkDirection.rising
    public var opacity = 0.3

    public init() {}

    /// 開啟但沒有文字時不加。
    public var isVisible: Bool { isEnabled && !text.trimmingCharacters(in: .whitespaces).isEmpty }
}

public struct RecordingOptions: Codable, Equatable, Sendable {
    public var format = VideoFormat.mp4
    public var aspectRatio = AspectRatio.free
    public var watermark = Watermark()
    /// 各格式分別記住。
    private var mp4FrameRate = VideoFormat.mp4.defaultFrameRate
    private var gifFrameRate = VideoFormat.gif.defaultFrameRate

    public init() {}

    /// 存檔值可被 `defaults write` 改成任意數字，不在選項內就用預設。
    public var frameRate: Int {
        get {
            let value = format == .mp4 ? mp4FrameRate : gifFrameRate
            return format.frameRates.contains(value) ? value : format.defaultFrameRate
        }
        set {
            if format == .mp4 { mp4FrameRate = newValue } else { gifFrameRate = newValue }
        }
    }
}

public enum RecordingGeometry {
    /// H.264 硬體編碼的長邊上限（像素）。
    public static let videoMaxSide: CGFloat = 4096
    /// GIF 長邊上限（像素），以 1x 輸出。
    public static let gifMaxSide: CGFloat = 960

    /// 依比例調整錄影範圍：中心不變、維持寬度；超出 `bounds` 就等比縮小，再推回 `bounds` 內。
    public static func fitted(_ rect: CGRect, ratio: CGFloat?, within bounds: CGRect) -> CGRect {
        guard let ratio else { return Geometry.clamped(rect, in: bounds) }
        var size = CGSize(width: rect.width, height: rect.width / ratio)
        if size.height > bounds.height { size = CGSize(width: bounds.height * ratio, height: bounds.height) }
        if size.width > bounds.width { size = CGSize(width: bounds.width, height: bounds.width / ratio) }
        let centered = CGRect(
            x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        return Geometry.clamped(centered, in: bounds)
    }

    /// 輸出像素尺寸：長邊不超過 `maxSide`，寬高取偶數（H.264 要求），至少 2。
    public static func outputSize(points: CGSize, scale: CGFloat, maxSide: CGFloat) -> CGSize {
        var width = points.width * scale, height = points.height * scale
        let longest = max(width, height)
        if longest > maxSide {
            width *= maxSide / longest
            height *= maxSide / longest
        }
        func even(_ value: CGFloat) -> CGFloat { max(2, (value / 2).rounded(.down) * 2) }
        return CGSize(width: even(width), height: even(height))
    }

    /// 各格式的輸出像素尺寸：MP4 用螢幕原解析度，GIF 用 1x。
    public static func outputSize(points: CGSize, scale: CGFloat, format: VideoFormat) -> CGSize {
        format == .mp4
            ? outputSize(points: points, scale: scale, maxSide: videoMaxSide)
            : outputSize(points: points, scale: 1, maxSide: gifMaxSide)
    }

    /// GIF 依 fps 等距取樣的時間點（秒），至少一張。
    public static func frameTimes(duration: Double, fps: Int) -> [Double] {
        let count = max(1, Int((duration * Double(fps)).rounded(.down)))
        return (0..<count).map { Double($0) / Double(fps) }
    }

    /// 對齊螢幕像素格、寬高為偶數像素，錄影時不必重新取樣（重新取樣會讓文字變糊）。
    public static func pixelAligned(_ rect: CGRect, scale: CGFloat, within bounds: CGRect) -> CGRect {
        func even(_ value: CGFloat) -> CGFloat { max(2, (value.rounded() / 2).rounded(.down) * 2) }
        let pixels = CGRect(
            x: (rect.minX * scale).rounded(.down), y: (rect.minY * scale).rounded(.down),
            width: even(rect.width * scale), height: even(rect.height * scale))
        let area = CGRect(
            x: (bounds.minX * scale).rounded(), y: (bounds.minY * scale).rounded(),
            width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        let fitted = Geometry.clamped(pixels, in: area)
        return CGRect(
            x: fitted.minX / scale, y: fitted.minY / scale, width: fitted.width / scale, height: fitted.height / scale)
    }

    /// 浮水印鋪滿畫面：以畫面中心為原點、在旋轉後的座標中排列的每段文字左下角。
    /// 列與列錯開半格；範圍是畫面對角線長的正方形，任何角度旋轉後都蓋得住整個畫面。
    public static func watermarkTiles(canvas: CGSize, tile: CGSize, gap: CGSize) -> [CGPoint] {
        let radius = hypot(canvas.width, canvas.height) / 2
        let stepX = tile.width + gap.width, stepY = tile.height + gap.height
        let rows = Int((radius / stepY).rounded(.up)), columns = Int((radius / stepX).rounded(.up)) + 1
        var points: [CGPoint] = []
        for row in -rows...rows {
            let offset = row.isMultiple(of: 2) ? 0 : stepX / 2
            for column in -columns...columns {
                points.append(CGPoint(
                    x: CGFloat(column) * stepX + offset - tile.width / 2, y: CGFloat(row) * stepY - tile.height / 2))
            }
        }
        return points
    }

    /// 浮動面板放在 `anchor` 下方，放不下改放上方，都放不下就疊在範圍底部內側；水平置中，留在 `bounds` 內。原點左上。
    public static func panelOrigin(size: CGSize, around anchor: CGRect, in bounds: CGRect, gap: CGFloat) -> CGPoint {
        let y: CGFloat
        if anchor.maxY + gap + size.height <= bounds.maxY {
            y = anchor.maxY + gap
        } else if anchor.minY - gap - size.height >= bounds.minY {
            y = anchor.minY - gap - size.height
        } else {
            y = max(bounds.minY, min(anchor.maxY, bounds.maxY) - gap - size.height)
        }
        let x = min(max(anchor.midX - size.width / 2, bounds.minX), bounds.maxX - size.width)
        return CGPoint(x: x, y: y)
    }
}
