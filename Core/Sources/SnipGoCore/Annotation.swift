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
    /// `at` 是中心；字串存一個完整字素（可含膚色、ZWJ 組合）。
    case emoji(String, at: CGPoint, size: CGFloat)
    case mosaic(CGRect)
    /// 貼上的另一張截圖（子畫面），縮放時維持比例。
    case image(Backdrop, in: CGRect)
}

extension Annotation {
    /// 表情的大小範圍（point）。Apple Color Emoji 最大點陣 160px，2x 螢幕超過 80pt 是放大點陣，邊緣略軟。
    public static let emojiSizes: ClosedRange<CGFloat> = 16...240
}

/// 一張截圖與它擷取時的螢幕倍率：交換後的底圖或貼上的子畫面。
public struct Backdrop: Equatable, Sendable {
    public var image: CGImage
    public var unit: CGFloat

    public init(image: CGImage, unit: CGFloat) {
        self.image = image
        self.unit = unit
    }

    public var size: CGSize { CGSize(width: image.width, height: image.height) }
}

/// 一個標註即一層。陣列順序就是由下到上的繪製順序。
public struct AnnotationLayer: Equatable, Sendable, Identifiable {
    /// 建立順序。
    public let id: Int
    public var annotation: Annotation
    public var isHidden: Bool
    /// 照常顯示與輸出，可以選取，但不能移動、修改或刪除。
    public var isLocked: Bool
    /// 所屬群組；同群組的圖層在陣列中相鄰。
    public var group: Int?

    public init(id: Int, annotation: Annotation, isHidden: Bool = false, isLocked: Bool = false, group: Int? = nil) {
        self.id = id
        self.annotation = annotation
        self.isHidden = isHidden
        self.isLocked = isLocked
        self.group = group
    }
}

extension [AnnotationLayer] {
    /// 新標註放在同類與更底層種類的上面：馬賽克與貼圖在最底，其次聚光燈，其他在最上。回傳位置。
    /// 貼圖與馬賽克同級，之後畫的馬賽克才能蓋在子畫面上。
    @discardableResult
    public mutating func insert(_ annotation: Annotation) -> Int {
        func rank(_ annotation: Annotation) -> Int {
            switch annotation {
            case .mosaic, .image: 0
            case .spotlight: 1
            default: 2
            }
        }
        var index = lastIndex { rank($0.annotation) <= rank(annotation) }.map { $0 + 1 } ?? 0
        // 不切開群組。
        while index > 0, index < count, let group = self[index].group, self[index - 1].group == group { index += 1 }
        insert(AnnotationLayer(id: (map(\.id).max() ?? 0) + 1, annotation: annotation), at: index)
        return index
    }

    /// `id` 層移到 `target` 層正上方並加入其群組；`target` 不在群組時兩者組成新群組。
    public mutating func join(_ id: Int, onto target: Int) {
        guard id != target, let anchor = first(where: { $0.id == target }) else { return }
        let group = anchor.group ?? (compactMap(\.group).max() ?? 0) + 1
        if let index = firstIndex(where: { $0.id == target }) { self[index].group = group }
        move([id], above: target, group: group)
    }

    /// 把 `ids`（由下到上，保持相對順序）移到 `anchor` 層正上方（nil 為最底層），群組設為 `group`。
    public mutating func move(_ ids: [Int], above anchor: Int?, group: Int?) {
        let moving = Set(ids)
        guard anchor.map({ !moving.contains($0) }) ?? true else { return }
        var picked = filter { moving.contains($0.id) }
        guard !picked.isEmpty else { return }
        removeAll { moving.contains($0.id) }
        for index in picked.indices { picked[index].group = group }
        let index = anchor.flatMap { id in firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
        insert(contentsOf: picked, at: index)
    }

    /// `id` 層加入 `target` 層的群組（`target` 不在群組時兩者組成新群組），貼著群組放在它原本所在的一側，盡量少改疊放順序。
    public mutating func gather(_ id: Int, with target: Int) {
        guard id != target, let from = firstIndex(where: { $0.id == id }),
              let anchor = firstIndex(where: { $0.id == target }) else { return }
        let group = self[anchor].group ?? (compactMap(\.group).max() ?? 0) + 1
        guard self[from].group != group else { return }
        self[anchor].group = group
        var layer = remove(at: from)
        layer.group = group
        let members = indices.filter { self[$0].group == group }
        insert(layer, at: from <= members[0] ? members[0] : members[members.count - 1] + 1)
    }

    /// `id` 層離開群組；位在群組中間時移到群組正上方，維持成員相鄰。
    public mutating func leaveGroup(_ id: Int) {
        guard let index = firstIndex(where: { $0.id == id }), let group = self[index].group else { return }
        var layer = remove(at: index)
        layer.group = nil
        let members = indices.filter { self[$0].group == group }
        let isInside = members.first.map { $0 < index } == true && members.last.map { $0 >= index } == true
        insert(layer, at: isInside ? members[members.count - 1] + 1 : index)
    }

    /// 只剩一個成員的群組解散。
    public mutating func dissolveLoneGroups() {
        let counts = Dictionary(grouping: compactMap(\.group), by: { $0 }).mapValues(\.count)
        for index in indices where self[index].group.map({ counts[$0] == 1 }) == true { self[index].group = nil }
    }

    /// 編號章的號碼：依建立順序，與疊放順序及是否隱藏無關。
    public var stepNumbers: [Int: Int] {
        let steps = filter { if case .step = $0.annotation { true } else { false } }.map(\.id).sorted()
        return Dictionary(uniqueKeysWithValues: steps.enumerated().map { ($0.element, $0.offset + 1) })
    }
}

/// 每次變更保存整份清單、底圖與裁剪範圍，復原涵蓋新增、移動、改樣式、排序、隱藏、鎖定、刪除、交換底圖與裁剪。
public struct AnnotationHistory: Equatable, Sendable {
    private struct Snapshot: Equatable, Sendable {
        var items: [AnnotationLayer]
        var base: Backdrop?
        var crop: CGRect?
    }

    private var current: Snapshot
    private var past: [Snapshot]
    private var future: [Snapshot] = []

    /// 既有的標註可依建立順序逐一復原；底圖與裁剪不在其中。
    public init(items: [AnnotationLayer] = [], base: Backdrop? = nil, crop: CGRect? = nil) {
        current = Snapshot(items: items, base: base, crop: crop)
        let ids = items.map(\.id).sorted()
        past = ids.indices.map { count in
            let kept = Set(ids.prefix(count))
            return Snapshot(items: items.filter { kept.contains($0.id) }, base: base, crop: crop)
        }
    }

    public var items: [AnnotationLayer] { current.items }
    /// nil 代表原圖。
    public var base: Backdrop? { current.base }
    /// nil 代表完整底圖（未裁剪）。
    public var crop: CGRect? { current.crop }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    public mutating func apply(_ changed: [AnnotationLayer]) {
        apply(changed, base: base, crop: crop)
    }

    public mutating func apply(_ changed: [AnnotationLayer], base: Backdrop?) {
        apply(changed, base: base, crop: crop)
    }

    public mutating func apply(_ changed: [AnnotationLayer], base: Backdrop?, crop: CGRect?) {
        let next = Snapshot(items: changed, base: base, crop: crop)
        guard next != current else { return }
        past.append(current)
        current = next
        future = []
    }

    public mutating func apply(crop: CGRect?) {
        apply(items, base: base, crop: crop)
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
        future.append(current)
        current = previous
    }

    public mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(current)
        current = next
    }
}
