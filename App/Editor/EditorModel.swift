import CoreGraphics
import Observation
import SnipGoCore

enum AnnotationTool: CaseIterable {
    case select, arrow, line, rectangle, highlight, spotlight, step, text, mosaic
    /// 只用於選取中的貼圖，不在筆盒中。
    case image

    static let pens = allCases.filter { $0 != .image }

    var title: String {
        switch self {
        case .select: "選取"
        case .arrow: "箭頭"
        case .line: "直線"
        case .rectangle: "框線"
        case .highlight: "螢光筆"
        case .spotlight: "聚光燈"
        case .step: "編號章"
        case .text: "文字"
        case .mosaic: "馬賽克"
        case .image: "圖片"
        }
    }

    var hasColor: Bool {
        switch self {
        case .arrow, .line, .rectangle, .highlight, .step, .text: true
        case .select, .spotlight, .mosaic, .image: false
        }
    }
}

/// 一個工具的設定；各工具只用到其中幾項。寬度與大小以 point 計。
struct ToolStyle: Equatable {
    var color = AnnotationColor.red
    var width: CGFloat = 3
    var dash = LineDash.solid
    var size: CGFloat = 18
    var fontFamily: String?
    var alignment = TextAlign.left
    var hasBackground = false
    var hasBorder = false

    static func initial(_ tool: AnnotationTool) -> ToolStyle {
        switch tool {
        case .highlight: ToolStyle(color: .yellow, width: 16)
        case .step: ToolStyle(size: 28)
        default: ToolStyle()
        }
    }
}

typealias ToolSettings = [AnnotationTool: ToolStyle]

@Observable
final class EditorModel {
    var tool = AnnotationTool.arrow { didSet { selection = nil } }
    /// 選取中的圖層在 `items` 中的位置。
    var selection: Int? { didSet { onChange() } }
    private(set) var history: AnnotationHistory {
        didSet {
            status = ""
            onChange()
            if history.base != oldValue.base { onBaseChange() }
        }
    }
    /// 拖曳中尚未成為一個復原步驟的內容。
    var draft: [AnnotationLayer]? { didSet { onChange() } }
    private(set) var settings: ToolSettings { didSet { onChange() } }
    var status = ""
    var showsLayers = false

    /// 可貼上的暫存截圖。
    let stash: Backdrop?
    /// 這次截圖的原圖。
    let original: Backdrop

    /// 畫布重繪。
    @ObservationIgnored var onChange: () -> Void = {}
    /// 底圖換了，版面要重排。
    @ObservationIgnored var onBaseChange: () -> Void = {}

    init(
        original: Backdrop, base: Backdrop? = nil, layers: [AnnotationLayer], stash: Backdrop? = nil,
        settings: ToolSettings = [:]
    ) {
        self.original = original
        history = AnnotationHistory(items: layers, base: base)
        self.stash = stash
        self.settings = settings
    }

    var items: [AnnotationLayer] { draft ?? history.items }
    /// 目前的底圖。
    var canvas: Backdrop { history.base ?? original }

    var selected: Annotation? {
        selection.flatMap { items.indices.contains($0) ? items[$0].annotation : nil }
    }

    /// 選項列作用的對象：選取中的標註，否則目前工具。
    var activeKind: AnnotationTool { selected?.tool ?? tool }

    func style(of tool: AnnotationTool) -> ToolStyle {
        settings[tool] ?? .initial(tool)
    }

    var style: ToolStyle {
        selected.map { $0.style(over: style(of: $0.tool)) } ?? style(of: tool)
    }

    /// 改樣式：套用到選取中的標註，同時成為該工具下次的預設。
    /// `isFinal` 為 false 代表滑桿拖曳中。
    func restyle(isFinal: Bool = true, _ change: (inout ToolStyle) -> Void) {
        var new = style
        change(&new)
        settings[activeKind] = new
        if let selection, let selected {
            var changed = items
            changed[selection].annotation = selected.applying(new)
            draft = changed
        }
        if isFinal { commitDraft() }
    }

    func commitDraft() {
        guard let draft else { return }
        self.draft = nil
        history.apply(draft)
    }

    /// 新增並成為一個復原步驟。
    func add(_ annotation: Annotation, selecting: Bool = true) {
        selection = nil
        let index = history.add(annotation)
        selection = selecting ? index : nil
    }

    func apply(_ layers: [AnnotationLayer]) {
        draft = nil
        history.apply(layers)
    }

    /// 貼上暫存截圖，中心在 `center`（底圖像素）。
    func paste(at center: CGPoint) {
        guard let stash else { return }
        let rect = Geometry.pasteRect(stash.size, unit: stash.unit, onto: canvas.size, unit: canvas.unit, center: center)
        add(.image(stash, in: rect))
    }

    /// 選取中的貼圖變成底圖；原本的底圖連同其他圖層合成一張，成為新的子畫面，位置依原子畫面的相對位置。
    func swapBase() {
        guard let selection, case .image(let picture, let rect) = selected else { return }
        let old = canvas
        var others = items
        others.remove(at: selection)
        guard let flattened = others.isEmpty ? old.image : Renderer.annotated(old.image, others, unit: old.unit)
        else { return }
        let center = CGPoint(
            x: rect.midX / old.size.width * picture.size.width, y: rect.midY / old.size.height * picture.size.height)
        let inset = Backdrop(image: flattened, unit: old.unit)
        var layers: [AnnotationLayer] = []
        layers.insert(.image(
            inset, in: Geometry.pasteRect(inset.size, unit: inset.unit, onto: picture.size, unit: picture.unit, center: center)))
        self.selection = nil
        draft = nil
        history.apply(layers, base: picture)
        self.selection = 0
    }

    func removeSelected() {
        guard let selection else { return }
        removeLayer(at: selection)
    }

    // MARK: - 圖層清單

    func selectLayer(at index: Int) {
        // 看不見的圖層無法在畫面上編輯。
        guard items.indices.contains(index), !items[index].isHidden else { return }
        selection = index
    }

    func toggleVisibility(at index: Int) {
        changeLayers { $0[index].isHidden.toggle() }
    }

    func moveLayer(from source: Int, to target: Int) {
        changeLayers { $0.insert($0.remove(at: source), at: target) }
    }

    func removeLayer(at index: Int) {
        changeLayers { $0.remove(at: index) }
    }

    /// 改完清單後，選取仍跟著原本那一層；它被刪除或隱藏時取消。
    private func changeLayers(_ change: (inout [AnnotationLayer]) -> Void) {
        let selected = selection.flatMap { items.indices.contains($0) ? items[$0].id : nil }
        var changed = items
        change(&changed)
        selection = nil
        apply(changed)
        selection = changed.firstIndex { $0.id == selected && !$0.isHidden }
    }

    func undo() {
        draft = nil
        selection = nil
        history.undo()
    }

    func redo() {
        draft = nil
        selection = nil
        history.redo()
    }
}

extension Annotation {
    var tool: AnnotationTool {
        switch self {
        case .line(_, _, let hasArrow): hasArrow ? .arrow : .line
        case .rectangle: .rectangle
        case .highlight: .highlight
        case .spotlight: .spotlight
        case .step: .step
        case .text: .text
        case .mosaic: .mosaic
        case .image: .image
        }
    }

    func style(over base: ToolStyle) -> ToolStyle {
        var result = base
        switch self {
        case .line(_, let style, _), .rectangle(_, let style):
            result.color = style.color
            result.width = style.width
            result.dash = style.dash
        case .highlight(_, let color, let width):
            result.color = color
            result.width = width
        case .step(_, let color, let size):
            result.color = color
            result.size = size
        case .text(_, _, let style, _):
            result.color = style.color
            result.size = style.size
            result.fontFamily = style.fontFamily
            result.alignment = style.alignment
            result.hasBackground = style.hasBackground
            result.hasBorder = style.hasBorder
        case .spotlight, .mosaic, .image:
            break
        }
        return result
    }

    func applying(_ style: ToolStyle) -> Annotation {
        switch self {
        case .line(let points, _, let hasArrow):
            .line(points: points, style: style.line, hasArrow: hasArrow)
        case .rectangle(let rect, _): .rectangle(rect, style: style.line)
        case .highlight(let points, _, _): .highlight(points: points, color: style.color, width: style.width)
        case .step(let center, _, _): .step(at: center, color: style.color, size: style.size)
        // 整段改色時局部顏色一併清除。
        case .text(let string, let origin, let old, let colors):
            .text(string, at: origin, style: style.text, colors: old.color == style.color ? colors : [])
        case .spotlight, .mosaic, .image: self
        }
    }
}

extension ToolStyle {
    var line: LineStyle { LineStyle(color: color, width: width, dash: dash) }
    var text: TextStyle {
        TextStyle(
            color: color, fontFamily: fontFamily, size: size, alignment: alignment, hasBackground: hasBackground,
            hasBorder: hasBorder)
    }
}
