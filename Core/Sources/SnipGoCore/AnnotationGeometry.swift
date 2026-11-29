import CoreGraphics

/// 通過所有節點的平滑曲線（Catmull-Rom），以折線表示。
public enum Spline {
    private static let samplesPerSegment = 32

    public static func polyline(through nodes: [CGPoint]) -> [CGPoint] {
        guard let first = nodes.first else { return [] }
        return [first] + (0..<max(0, nodes.count - 1)).flatMap { segment($0, of: nodes).dropFirst() }
    }

    /// 第 `index` 與 `index + 1` 個節點之間的取樣，含兩端。
    static func segment(_ index: Int, of nodes: [CGPoint]) -> [CGPoint] {
        let p1 = nodes[index], p2 = nodes[index + 1]
        let p0 = index > 0 ? nodes[index - 1] : p1
        let p3 = index + 2 < nodes.count ? nodes[index + 2] : p2
        let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
        let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
        return (0...samplesPerSegment).map { step in
            if step == samplesPerSegment { return p2 }
            let t = CGFloat(step) / CGFloat(samplesPerSegment), u = 1 - t
            let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
            return CGPoint(
                x: a * p1.x + b * c1.x + c * c2.x + d * p2.x,
                y: a * p1.y + b * c1.y + c * c2.y + d * p2.y)
        }
    }

    /// 點到折線的最短距離。
    static func distance(from point: CGPoint, to path: [CGPoint]) -> CGFloat {
        guard path.count > 1 else {
            return path.first.map { hypot(point.x - $0.x, point.y - $0.y) } ?? .infinity
        }
        return zip(path, path.dropFirst()).map { a, b in
            let dx = b.x - a.x, dy = b.y - a.y
            let length = dx * dx + dy * dy
            let t = length == 0 ? 0 : min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length, 0), 1)
            return hypot(point.x - a.x - dx * t, point.y - a.y - dy * t)
        }.min()!
    }
}

extension Annotation {
    /// `point` 與 `tolerance` 以像素計。`includingInterior`：框線、聚光燈與馬賽克的內部也算命中。
    public func hits(_ point: CGPoint, tolerance: CGFloat, unit: CGFloat, includingInterior: Bool) -> Bool {
        switch self {
        case .line(let nodes, let style, _):
            return Spline.distance(from: point, to: Spline.polyline(through: nodes))
                <= max(tolerance, style.width * unit / 2)
        case .highlight(let points, _, let width):
            return Spline.distance(from: point, to: points) <= width * unit / 2 + tolerance
        case .rectangle(let rect, _), .spotlight(let rect), .mosaic(let rect):
            guard rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { return false }
            let inner = rect.insetBy(dx: tolerance, dy: tolerance)
            return includingInterior || inner.isNull || !inner.contains(point)
        case .step(let center, _, let size):
            return hypot(point.x - center.x, point.y - center.y) <= size * unit / 2 + tolerance
        case .text, .emoji:
            return bounds(unit: unit).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        // 不透明的圖，點內部一律算命中。
        case .image(_, let rect):
            return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    /// 外接矩形（像素）。
    public func bounds(unit: CGFloat) -> CGRect {
        switch self {
        case .line(let nodes, _, _): Self.enclosing(Spline.polyline(through: nodes))
        case .highlight(let points, _, let width):
            Self.enclosing(points).insetBy(dx: -width * unit / 2, dy: -width * unit / 2)
        case .rectangle(let rect, _), .spotlight(let rect), .mosaic(let rect), .image(_, let rect): rect
        case .step(let center, _, let size), .emoji(_, let center, let size):
            CGRect(origin: center, size: .zero).insetBy(dx: -size * unit / 2, dy: -size * unit / 2)
        case .text(let string, let origin, let style, _):
            Renderer.textRect(string, at: origin, style: style, unit: unit)
        }
    }

    /// 可拖曳改形狀的點：線的節點，或矩形與表情的四角（左上、右上、右下、左下）。
    public func handles(unit: CGFloat) -> [CGPoint] {
        func corners(_ rect: CGRect) -> [CGPoint] {
            [
                CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
            ]
        }
        return switch self {
        case .line(let nodes, _, _): nodes
        case .rectangle(let rect, _), .spotlight(let rect), .mosaic(let rect), .image(_, let rect): corners(rect)
        case .emoji: corners(bounds(unit: unit))
        case .highlight, .step, .text: []
        }
    }

    public func moved(by offset: CGVector) -> Annotation {
        func shift(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + offset.dx, y: p.y + offset.dy) }
        func shift(_ r: CGRect) -> CGRect { r.offsetBy(dx: offset.dx, dy: offset.dy) }
        return switch self {
        case .line(let nodes, let style, let hasArrow):
            .line(points: nodes.map(shift), style: style, hasArrow: hasArrow)
        case .rectangle(let rect, let style): .rectangle(shift(rect), style: style)
        case .highlight(let points, let color, let width):
            .highlight(points: points.map(shift), color: color, width: width)
        case .spotlight(let rect): .spotlight(shift(rect))
        case .step(let center, let color, let size): .step(at: shift(center), color: color, size: size)
        case .text(let string, let origin, let style, let colors):
            .text(string, at: shift(origin), style: style, colors: colors)
        case .emoji(let symbol, let center, let size): .emoji(symbol, at: shift(center), size: size)
        case .mosaic(let rect): .mosaic(shift(rect))
        case .image(let picture, let rect): .image(picture, in: shift(rect))
        }
    }

    public func movingHandle(_ index: Int, to point: CGPoint, unit: CGFloat) -> Annotation {
        let handles = handles(unit: unit)
        guard handles.indices.contains(index) else { return self }
        // 矩形以對角固定。
        func resized() -> CGRect {
            let anchor = handles[(index + 2) % 4]
            return CGRect(
                x: min(anchor.x, point.x), y: min(anchor.y, point.y),
                width: abs(anchor.x - point.x), height: abs(anchor.y - point.y))
        }
        switch self {
        case .line(var nodes, let style, let hasArrow):
            nodes[index] = point
            return .line(points: nodes, style: style, hasArrow: hasArrow)
        case .rectangle(_, let style): return .rectangle(resized(), style: style)
        case .spotlight: return .spotlight(resized())
        case .mosaic: return .mosaic(resized())
        case .image(let picture, _):
            // 維持影像比例：取寬、高中拉得較多的一邊，另一邊依比例。
            let anchor = handles[(index + 2) % 4]
            let ratio = picture.size.width / picture.size.height
            let dx = point.x - anchor.x, dy = point.y - anchor.y
            let width = max(abs(dx), abs(dy) * ratio, 1)
            let height = width / ratio
            return .image(picture, in: CGRect(
                x: dx < 0 ? anchor.x - width : anchor.x, y: dy < 0 ? anchor.y - height : anchor.y,
                width: width, height: height))
        case .emoji(let symbol, _, _):
            // 維持正方形：取拉得較多的一邊，大小（point）限制在 `emojiSizes`。
            let anchor = handles[(index + 2) % 4]
            let dx = point.x - anchor.x, dy = point.y - anchor.y
            let range = Self.emojiSizes
            let size = min(max((max(abs(dx), abs(dy)) / unit).rounded(), range.lowerBound), range.upperBound)
            let half = size * unit / 2
            return .emoji(
                symbol, at: CGPoint(x: anchor.x + (dx < 0 ? -half : half), y: anchor.y + (dy < 0 ? -half : half)),
                size: size)
        case .highlight, .step, .text: return self
        }
    }

    /// 在最接近 `point` 的線段插入節點。只適用於線。
    public func insertingNode(at point: CGPoint) -> (annotation: Annotation, index: Int)? {
        guard case .line(var nodes, let style, let hasArrow) = self, nodes.count > 1 else { return nil }
        let segment = (0..<nodes.count - 1).min {
            Spline.distance(from: point, to: Spline.segment($0, of: nodes))
                < Spline.distance(from: point, to: Spline.segment($1, of: nodes))
        }!
        nodes.insert(point, at: segment + 1)
        return (.line(points: nodes, style: style, hasArrow: hasArrow), segment + 1)
    }

    /// 線只剩兩個節點時不可再刪。
    public func removingNode(_ index: Int) -> Annotation? {
        guard case .line(var nodes, let style, let hasArrow) = self, nodes.count > 2, nodes.indices.contains(index)
        else { return nil }
        nodes.remove(at: index)
        return .line(points: nodes, style: style, hasArrow: hasArrow)
    }

    private static func enclosing(_ points: [CGPoint]) -> CGRect {
        points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    }
}

extension [AnnotationLayer] {
    /// 畫面上最上層的命中項目；隱藏的圖層不算。
    public func topmost(at point: CGPoint, tolerance: CGFloat, unit: CGFloat, includingInterior: Bool) -> Int? {
        indices.last {
            !self[$0].isHidden && self[$0].annotation.hits(
                point, tolerance: tolerance, unit: unit, includingInterior: includingInterior)
        }
    }
}
