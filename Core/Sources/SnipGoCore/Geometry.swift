import CoreGraphics

/// 原地標註畫面的版面，螢幕內座標（原點左上）。
public struct StageLayout: Equatable, Sendable {
    public let image: CGRect
    public let dock: CGRect
}

/// 移動標註時的對齊線（像素）。`vertical` 是 x 固定的直線；`span` 是沿另一軸的範圍。
public struct AlignmentGuide: Equatable, Sendable {
    public enum Axis: Sendable { case vertical, horizontal }
    public let axis: Axis
    public let position: CGFloat
    public let span: ClosedRange<CGFloat>
}

public enum Geometry {
    /// 小於此距離（point）視為單擊。
    static let dragThreshold: CGFloat = 4

    public static func isDrag(from start: CGPoint, to end: CGPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) >= dragThreshold
    }

    public static func selectionRect(from start: CGPoint, to end: CGPoint, within bounds: CGRect) -> CGRect {
        CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y),
            width: abs(end.x - start.x), height: abs(end.y - start.y)
        ).intersection(bounds)
    }

    /// 將 view 座標（point，原點左上）轉為影像像素座標。四邊各自取整，避免寬高累積誤差。
    public static func pixelRect(for selection: CGRect, viewSize: CGSize, imageSize: CGSize) -> CGRect {
        let sx = imageSize.width / viewSize.width
        let sy = imageSize.height / viewSize.height
        let minX = (selection.minX * sx).rounded()
        let minY = (selection.minY * sy).rounded()
        let maxX = (selection.maxX * sx).rounded()
        let maxY = (selection.maxY * sy).rounded()
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            .intersection(CGRect(origin: .zero, size: imageSize))
    }

    /// view 座標轉為像素邊界，取整方式與 `pixelRect` 相同，夾在影像範圍內。
    public static func pixelPoint(_ point: CGPoint, viewSize: CGSize, imageSize: CGSize) -> CGPoint {
        CGPoint(
            x: min(max((point.x * imageSize.width / viewSize.width).rounded(), 0), imageSize.width),
            y: min(max((point.y * imageSize.height / viewSize.height).rounded(), 0), imageSize.height))
    }

    /// 游標旁的浮動資訊（原點左上）：預設在右下，超出 `bounds` 的方向翻到另一側。
    public static func calloutOrigin(size: CGSize, near cursor: CGPoint, offset: CGFloat, in bounds: CGRect) -> CGPoint {
        var origin = CGPoint(x: cursor.x + offset, y: cursor.y + offset)
        if origin.x + size.width > bounds.maxX { origin.x = cursor.x - size.width - offset }
        if origin.y + size.height > bounds.maxY { origin.y = cursor.y - size.height - offset }
        return origin
    }

    /// 影像置中放進 `bounds`；`maxScale` 為每個像素最多佔幾個 point。
    public static func fitRect(_ imageSize: CGSize, in bounds: CGRect, maxScale: CGFloat) -> CGRect {
        let scale = min(maxScale, bounds.width / imageSize.width, bounds.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(origin: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), size: size)
    }

    /// 貼圖的預設範圍（底圖像素）：維持螢幕上的原尺寸，最大為底圖寬高各一半；中心在 `center`，整張留在底圖內。
    public static func pasteRect(
        _ size: CGSize, unit: CGFloat, onto base: CGSize, unit baseUnit: CGFloat, center: CGPoint
    ) -> CGRect {
        let natural = CGSize(width: size.width * baseUnit / unit, height: size.height * baseUnit / unit)
        let fitted = fitRect(natural, in: CGRect(x: 0, y: 0, width: base.width / 2, height: base.height / 2), maxScale: 1)
        let rect = CGRect(
            x: center.x - fitted.width / 2, y: center.y - fitted.height / 2, width: fitted.width, height: fitted.height)
        return clamped(rect, in: CGRect(origin: .zero, size: base))
    }

    /// 以 `anchor` 為中心改成 `size`：錨點下的影像位置不動。
    public static func zoomed(_ frame: CGRect, to size: CGSize, around anchor: CGPoint) -> CGRect {
        let fx = (anchor.x - frame.minX) / frame.width, fy = (anchor.y - frame.minY) / frame.height
        return CGRect(origin: CGPoint(x: anchor.x - fx * size.width, y: anchor.y - fy * size.height), size: size)
    }

    /// 每一軸：比 `area` 大時不露出空白，比 `area` 小時整段留在裡面。
    public static func clamped(_ frame: CGRect, in area: CGRect) -> CGRect {
        func axis(_ origin: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            length <= high - low ? min(max(origin, low), high - length) : min(max(origin, high - length), low)
        }
        return CGRect(
            x: axis(frame.minX, frame.width, area.minX, area.maxX),
            y: axis(frame.minY, frame.height, area.minY, area.maxY), width: frame.width, height: frame.height)
    }

    /// 顯示範圍內的點（原點左上）轉為影像像素座標，超出時夾在邊緣。
    public static func imagePoint(_ point: CGPoint, in displayed: CGRect, imageSize: CGSize) -> CGPoint {
        CGPoint(
            x: min(max((point.x - displayed.minX) * imageSize.width / displayed.width, 0), imageSize.width),
            y: min(max((point.y - displayed.minY) * imageSize.height / displayed.height, 0), imageSize.height))
    }

    /// AppKit 座標（原點左下）：靠 `visibleFrame` 右下角，放不下時仍留在螢幕內。
    public static func cornerOrigin(size: CGSize, in visibleFrame: CGRect, margin: CGFloat) -> CGPoint {
        CGPoint(
            x: max(visibleFrame.maxX - size.width - margin, visibleFrame.minX),
            y: max(min(visibleFrame.minY + margin, visibleFrame.maxY - size.height), visibleFrame.minY))
    }

    /// 以 `anchor` 為圓心，把方向吸附到 `degrees` 的倍數，長度不變。
    public static func snapped(_ point: CGPoint, around anchor: CGPoint, degrees: CGFloat = 15) -> CGPoint {
        let dx = point.x - anchor.x, dy = point.y - anchor.y
        let step = degrees * .pi / 180
        let angle = (atan2(dy, dx) / step).rounded() * step
        let length = hypot(dx, dy)
        return CGPoint(x: anchor.x + cos(angle) * length, y: anchor.y + sin(angle) * length)
    }

    /// `moving` 的左中右／上中下各軸獨立對齊 `targets` 中最近、距離在 `threshold` 內的同向線。
    /// 回傳修正量，與修正後對上的輔助線；`span` 涵蓋移動框與對上的目標框。
    public static func alignment(
        of moving: CGRect, to targets: [CGRect], threshold: CGFloat
    ) -> (offset: CGVector, guides: [AlignmentGuide]) {
        func lines(_ rect: CGRect, _ axis: AlignmentGuide.Axis) -> [CGFloat] {
            axis == .vertical ? [rect.minX, rect.midX, rect.maxX] : [rect.minY, rect.midY, rect.maxY]
        }
        func span(_ rect: CGRect, _ axis: AlignmentGuide.Axis) -> ClosedRange<CGFloat> {
            axis == .vertical ? rect.minY...rect.maxY : rect.minX...rect.maxX
        }
        func shift(_ axis: AlignmentGuide.Axis) -> CGFloat {
            let own = lines(moving, axis)
            return targets.flatMap { lines($0, axis) }.flatMap { line in own.map { line - $0 } }
                .filter { abs($0) <= threshold }.min { abs($0) < abs($1) } ?? 0
        }
        let offset = CGVector(dx: shift(.vertical), dy: shift(.horizontal))
        let moved = moving.offsetBy(dx: offset.dx, dy: offset.dy)
        func guides(_ axis: AlignmentGuide.Axis) -> [AlignmentGuide] {
            let own = lines(moved, axis)
            var spans: [CGFloat: ClosedRange<CGFloat>] = [:]
            for target in targets {
                for line in lines(target, axis) where own.contains(where: { abs($0 - line) < 0.5 }) {
                    let both = span(target, axis), current = spans[line] ?? span(moved, axis)
                    spans[line] = min(both.lowerBound, current.lowerBound)...max(both.upperBound, current.upperBound)
                }
            }
            return spans.keys.sorted().map { AlignmentGuide(axis: axis, position: $0, span: spans[$0]!) }
        }
        return (offset, guides(.vertical) + guides(.horizontal))
    }

    /// 側邊面板放右上角，其次左上角；兩邊都蓋到內容時回傳右上角且 `isClear` 為 false。
    public static func sidePanel(
        size: CGSize, avoiding obstacles: [CGRect], screen: CGSize, topInset: CGFloat
    ) -> (frame: CGRect, isClear: Bool) {
        let y = topInset + stageMargin
        let candidates = [screen.width - stageMargin - size.width, stageMargin].map {
            CGRect(origin: CGPoint(x: $0, y: y), size: size)
        }
        let clear = candidates.first { candidate in !obstacles.contains { $0.intersects(candidate) } }
        return (clear ?? candidates[0], clear != nil)
    }

    private static let stageMargin: CGFloat = 16
    private static let stageGap: CGFloat = 12

    /// 影像盡量停在擷取時的原位原尺寸；筆盒放下方，其次上方，都不行才上移影像。
    /// 放不下筆盒的大圖縮小置中。`topInset` 是選單列高度，筆盒與縮小後的影像避開它。
    public static func stageLayout(
        imageSize: CGSize, source: CGPoint?, dockSize: CGSize, screen: CGSize, topInset: CGFloat
    ) -> StageLayout {
        let margin = stageMargin, gap = stageGap
        func dock(for image: CGRect, y: CGFloat) -> CGRect {
            let x = min(max(image.midX - dockSize.width / 2, margin), screen.width - margin - dockSize.width)
            return CGRect(origin: CGPoint(x: x, y: y), size: dockSize)
        }
        let lowestDockY = screen.height - margin - dockSize.height

        if imageSize.width > screen.width || imageSize.height > lowestDockY - gap {
            let top = topInset + margin
            let image = fitRect(
                imageSize,
                in: CGRect(x: margin, y: top, width: screen.width - margin * 2, height: lowestDockY - gap - top),
                maxScale: 1)
            return StageLayout(image: image, dock: dock(for: image, y: image.maxY + gap))
        }

        let wanted = source ?? CGPoint(
            x: (screen.width - imageSize.width) / 2, y: (screen.height - imageSize.height) / 2)
        var image = CGRect(
            origin: CGPoint(
                x: min(max(wanted.x, 0), screen.width - imageSize.width),
                y: min(max(wanted.y, 0), screen.height - imageSize.height)),
            size: imageSize)
        if image.maxY + gap <= lowestDockY {
            return StageLayout(image: image, dock: dock(for: image, y: image.maxY + gap))
        }
        let above = image.minY - gap - dockSize.height
        if above >= topInset + margin {
            return StageLayout(image: image, dock: dock(for: image, y: above))
        }
        image.origin.y = lowestDockY - gap - image.height
        return StageLayout(image: image, dock: dock(for: image, y: lowestDockY))
    }
}
