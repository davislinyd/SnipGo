import CoreGraphics

public enum AnnotationColor: CaseIterable, Sendable {
    case red, yellow, green, blue

    public var cgColor: CGColor {
        switch self {
        case .red: CGColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1)
        case .yellow: CGColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 1)
        case .green: CGColor(srgbRed: 0.2, green: 0.78, blue: 0.35, alpha: 1)
        case .blue: CGColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
        }
    }
}

public enum LineDash: CaseIterable, Sendable {
    case solid, dashed, dotted
}

/// 線條與框線的樣式。`width` 以 point 計。
public struct LineStyle: Equatable, Sendable {
    public var color: AnnotationColor
    public var width: CGFloat
    public var dash: LineDash

    public init(color: AnnotationColor, width: CGFloat = 3, dash: LineDash = .solid) {
        self.color = color
        self.width = width
        self.dash = dash
    }
}

public enum TextAlign: CaseIterable, Sendable {
    case left, center, right
}

public struct TextStyle: Equatable, Sendable {
    public var color: AnnotationColor
    /// nil 代表系統預設字型。
    public var fontFamily: String?
    public var size: CGFloat
    /// 多行時各行在文字區塊內的對齊方式。
    public var alignment: TextAlign
    public var hasBackground: Bool
    /// 框線顏色與 `color` 相同。
    public var hasBorder: Bool

    public init(
        color: AnnotationColor, fontFamily: String? = nil, size: CGFloat = 18, alignment: TextAlign = .left,
        hasBackground: Bool = false, hasBorder: Bool = false
    ) {
        self.color = color
        self.fontFamily = fontFamily
        self.size = size
        self.alignment = alignment
        self.hasBackground = hasBackground
        self.hasBorder = hasBorder
    }
}

/// 一段改用其他顏色的文字。`range` 以 UTF-16 位置計，與 NSString 一致。
public struct TextColorRun: Equatable, Sendable {
    public var range: Range<Int>
    public var color: AnnotationColor

    public init(range: Range<Int>, color: AnnotationColor) {
        self.range = range
        self.color = color
    }
}

/// 座標一律是原圖像素，原點左上；寬度與大小以 point 計。
public enum Annotation: Equatable, Sendable {
    /// 平滑通過所有節點的線，至少兩點。
    case line(points: [CGPoint], style: LineStyle, hasArrow: Bool)
    case rectangle(CGRect, style: LineStyle)
    case highlight(points: [CGPoint], color: AnnotationColor, width: CGFloat)
    /// 範圍內保持明亮，其餘變暗。
    case spotlight(CGRect)
    /// 編號章，`at` 是圓心；號碼依建立順序。
    case step(at: CGPoint, color: AnnotationColor, size: CGFloat)
    /// `at` 是文字左上角；可含換行。`colors` 以外的字用 `style.color`。
    case text(String, at: CGPoint, style: TextStyle, colors: [TextColorRun] = [])
    case mosaic(CGRect)
}

/// 一個標註即一層。陣列順序就是由下到上的繪製順序。
public struct AnnotationLayer: Equatable, Sendable, Identifiable {
    /// 建立順序。
    public let id: Int
    public var annotation: Annotation
    public var isHidden: Bool

    public init(id: Int, annotation: Annotation, isHidden: Bool = false) {
        self.id = id
        self.annotation = annotation
        self.isHidden = isHidden
    }
}

extension [AnnotationLayer] {
    /// 新標註放在同類與更底層種類的上面：馬賽克在最底，其次聚光燈，其他在最上。回傳位置。
    @discardableResult
    public mutating func insert(_ annotation: Annotation) -> Int {
        func rank(_ annotation: Annotation) -> Int {
            switch annotation {
            case .mosaic: 0
            case .spotlight: 1
            default: 2
            }
        }
        let index = lastIndex { rank($0.annotation) <= rank(annotation) }.map { $0 + 1 } ?? 0
        insert(AnnotationLayer(id: (map(\.id).max() ?? 0) + 1, annotation: annotation), at: index)
        return index
    }

    /// 編號章的號碼：依建立順序，與疊放順序及是否隱藏無關。
    public var stepNumbers: [Int: Int] {
        let steps = filter { if case .step = $0.annotation { true } else { false } }.map(\.id).sorted()
        return Dictionary(uniqueKeysWithValues: steps.enumerated().map { ($0.element, $0.offset + 1) })
    }
}

/// 每次變更保存整份清單，復原涵蓋新增、移動、改樣式、排序、隱藏與刪除。
public struct AnnotationHistory: Equatable, Sendable {
    public private(set) var items: [AnnotationLayer]
    private var past: [[AnnotationLayer]]
    private var future: [[AnnotationLayer]] = []

    /// 既有的標註可依建立順序逐一復原。
    public init(items: [AnnotationLayer] = []) {
        self.items = items
        let ids = items.map(\.id).sorted()
        past = ids.indices.map { count in
            let kept = Set(ids.prefix(count))
            return items.filter { kept.contains($0.id) }
        }
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    public mutating func apply(_ changed: [AnnotationLayer]) {
        guard changed != items else { return }
        past.append(items)
        items = changed
        future = []
    }

    @discardableResult
    public mutating func add(_ annotation: Annotation) -> Int {
        var changed = items
        let index = changed.insert(annotation)
        apply(changed)
        return index
    }

    public mutating func undo() {
        guard let previous = past.popLast() else { return }
        future.append(items)
        items = previous
    }

    public mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(items)
        items = next
    }
}
