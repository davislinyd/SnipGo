import CoreGraphics
import Observation
import SnipGoCore

enum AnnotationTool: CaseIterable {
    case select, arrow, line, rectangle, highlight, spotlight, step, text, emoji, mosaic
    /// 只用於選取中的貼圖，不在筆盒中。
    case image

    static let pens = allCases.filter { $0 != .image }

    var title: String {
        switch self {
        case .select: String(localized: "選取")
        case .arrow: String(localized: "箭頭")
        case .line: String(localized: "直線")
        case .rectangle: String(localized: "框線")
        case .highlight: String(localized: "螢光筆")
        case .spotlight: String(localized: "聚光燈")
        case .step: String(localized: "編號章")
        case .text: String(localized: "文字")
        case .emoji: String(localized: "表情")
        case .mosaic: String(localized: "馬賽克")
        case .image: String(localized: "圖片")
        }
    }

    var hasColor: Bool {
        switch self {
        case .arrow, .line, .rectangle, .highlight, .step, .text: true
        case .select, .spotlight, .emoji, .mosaic, .image: false
        }
    }
}

/// 表情工具可選的符號。
let emojiChoices = ["✅", "❌", "⚠️", "❓", "👉", "👀", "💡", "🔥", "⭐️", "👍", "🎉", "❤️"]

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
    var emoji = emojiChoices[0]

    static func initial(_ tool: AnnotationTool) -> ToolStyle {
        switch tool {
        case .highlight: ToolStyle(color: .yellow, width: 16)
        case .step: ToolStyle(size: 28)
        case .emoji: ToolStyle(size: 32)
        default: ToolStyle()
        }
    }
}

typealias ToolSettings = [AnnotationTool: ToolStyle]

@Observable
final class EditorModel {
    var tool = AnnotationTool.rectangle {
        didSet {
            selection = nil
            selectedGroup = nil
        }
    }
    /// 選取中的圖層在 `items` 中的位置。與 `selectedGroup` 互斥。
    var selection: Int? {
        didSet {
            if selection != nil { selectedGroup = nil }
            onChange()
        }
    }
    /// 選取中的整個群組。
    var selectedGroup: Int? {
        didSet {
            if selectedGroup != nil { selection = nil }
            onChange()
        }
    }
    private(set) var history: AnnotationHistory {
        didSet {
            status = ""
            onChange()
            if history.base != oldValue.base || (!isCropping && history.crop != oldValue.crop) {
                onCanvasBoundsChange()
            }
        }
    }
    /// 拖曳中尚未成為一個復原步驟的內容。
    var draft: [AnnotationLayer]? { didSet { onChange() } }
    private(set) var settings: ToolSettings { didSet { onChange() } }
    var status = ""
    var showsLayers = false
    /// 按住 ⌥ 時在筆盒顯示快捷鍵。
    var showsShortcuts = false
    /// 是否處於裁剪模式。
    var isCropping = false {
        didSet {
            guard isCropping != oldValue else { return }
            if isCropping {
                selection = nil
                selectedGroup = nil
                cropDraft = history.crop ?? fullCanvasRect
                cropAspectRatio = .free
            } else {
                cropDraft = nil
            }
            onCanvasBoundsChange()
            onChange()
        }
    }
    /// 裁剪模式中正在調整的範圍（底圖像素座標，原點左上）。
    var cropDraft: CGRect? {
        didSet {
            status = ""
            onChange()
        }
    }
    /// 裁剪模式目前的比例預設。
    var cropAspectRatio = AspectRatio.free

    /// 可貼上的暫存截圖。
    let stash: Backdrop?
    /// 這次截圖的原圖。
    let original: Backdrop

    /// 畫布重繪。
    @ObservationIgnored var onChange: () -> Void = {}
    /// 底圖、裁剪範圍或裁剪模式改變，版面要重排。
    @ObservationIgnored var onCanvasBoundsChange: () -> Void = {}

    init(
        original: Backdrop, base: Backdrop? = nil, crop: CGRect? = nil, layers: [AnnotationLayer],
        stash: Backdrop? = nil, settings: ToolSettings = [:]
    ) {
        self.original = original
        history = AnnotationHistory(items: layers, base: base, crop: crop)
        self.stash = stash
        self.settings = settings
    }

    var items: [AnnotationLayer] { draft ?? history.items }
    /// 目前的底圖。
    var canvas: Backdrop { history.base ?? original }
    /// 完整底圖範圍（像素）。
    var fullCanvasRect: CGRect { CGRect(origin: .zero, size: canvas.size) }
    /// 已套用的裁剪範圍；nil 代表完整底圖。
    var crop: CGRect? { history.crop }
    /// 目前畫布可視的底圖像素區域：裁剪模式顯示完整底圖，一般模式只顯示裁剪範圍。
    var visibleCanvasRect: CGRect { isCropping ? fullCanvasRect : (history.crop ?? fullCanvasRect) }
    /// 裁剪模式中目前顯示的裁剪框。
    var activeCropRect: CGRect { cropDraft ?? history.crop ?? fullCanvasRect }
    /// 裁剪模式中有尚未套用的範圍變更。
    var hasUnsavedCropDraft: Bool {
        guard isCropping, let cropDraft else { return false }
        return CropGeometry.normalized(cropDraft, in: canvas.size) != history.crop
    }

    var selected: Annotation? {
        selection.flatMap { items.indices.contains($0) ? items[$0].annotation : nil }
    }

    /// 選取中的圖層已鎖定：只顯示外框，不能移動或修改。
    var isSelectionLocked: Bool {
        selection.map { items.indices.contains($0) && items[$0].isLocked } ?? false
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
        selectedGroup = nil
        let index = history.add(annotation)
        selection = selecting ? index : nil
    }

    func apply(_ layers: [AnnotationLayer]) {
        draft = nil
        history.apply(layers)
    }

    /// 貼上暫存截圖，中心在 `center`（底圖像素），維持在目前可視範圍內。
    func paste(at center: CGPoint) {
        guard let stash else { return }
        let area = visibleCanvasRect
        let localCenter = CGPoint(x: center.x - area.minX, y: center.y - area.minY)
        let localRect = Geometry.pasteRect(
            stash.size, unit: stash.unit, onto: area.size, unit: canvas.unit, center: localCenter)
        add(.image(stash, in: localRect.offsetBy(dx: area.minX, dy: area.minY)))
    }

    /// 選取中的貼圖變成底圖；原本的底圖連同其他圖層（與裁剪範圍）合成一張，成為新的子畫面，位置依原子畫面的相對位置。
    func swapBase() {
        guard let selection, case .image(let picture, let rect) = selected else { return }
        let old = canvas
        let oldCrop = history.crop
        let oldArea = oldCrop ?? CGRect(origin: .zero, size: old.size)
        var others = items
        others.remove(at: selection)
        guard let flattened = others.isEmpty && oldCrop == nil
            ? old.image
            : Renderer.annotated(old.image, others, unit: old.unit, crop: oldCrop)
        else { return }
        let center = CGPoint(
            x: (rect.midX - oldArea.minX) / oldArea.width * picture.size.width,
            y: (rect.midY - oldArea.minY) / oldArea.height * picture.size.height)
        let inset = Backdrop(image: flattened, unit: old.unit)
        var layers: [AnnotationLayer] = []
        layers.insert(.image(
            inset, in: Geometry.pasteRect(inset.size, unit: inset.unit, onto: picture.size, unit: picture.unit, center: center)))
        self.selection = nil
        draft = nil
        history.apply(layers, base: picture, crop: nil)
        self.selection = 0
    }

    // MARK: - 裁剪

    func beginCrop() {
        isCropping = true
    }

    func setCropAspectRatio(_ ratio: AspectRatio) {
        cropAspectRatio = ratio
        if let value = ratio.value {
            cropDraft = CropGeometry.fitted(activeCropRect, ratio: value, within: fullCanvasRect)
        }
    }

    func resetCropDraft() {
        cropAspectRatio = .free
        cropDraft = fullCanvasRect
    }

    /// 套用目前裁剪草案並結束裁剪模式；有實際變更才加入復原步驟。
    func applyCrop() {
        guard isCropping else { return }
        let normalized = cropDraft.flatMap { CropGeometry.normalized($0, in: canvas.size) }
        history.apply(crop: normalized)
        isCropping = false
    }

    func cancelCrop() {
        isCropping = false
    }

    func removeSelected() {
        if let selectedGroup { return removeGroup(selectedGroup) }
        guard let selection else { return }
        removeLayer(at: selection)
    }

    /// 畫布上點選：群組成員選取整個群組。
    func select(_ index: Int?) {
        if let group = index.flatMap({ items.indices.contains($0) ? items[$0].group : nil }) {
            selectedGroup = group
        } else {
            selection = index
        }
    }

    /// Shift＋點擊：加入選取中的群組或與選取中的圖層組成群組；點已選群組的成員則移出。
    func toggleInGroup(_ index: Int) {
        guard items.indices.contains(index) else { return }
        let id = items[index].id
        if let group = selectedGroup {
            if items[index].group == group {
                let others = members(of: group).map { items[$0].id }.filter { $0 != id }
                changeLayers { $0.leaveGroup(id) }
                // 群組解散時改選剩下那個。
                if selectedGroup == nil, others.count == 1 {
                    selectLayer(at: items.firstIndex { $0.id == others[0] } ?? -1)
                }
            } else if let top = members(of: group).last {
                let target = items[top].id
                changeLayers { $0.gather(id, with: target) }
                selectedGroup = items.first { $0.id == id }?.group
            }
        } else if let selection, selection != index, items.indices.contains(selection) {
            let target = items[selection].id
            changeLayers { $0.gather(id, with: target) }
            selectedGroup = items.first { $0.id == id }?.group
        } else {
            select(index)
        }
    }

    /// 群組成員在 `items` 中的位置。
    func members(of group: Int) -> [Int] {
        items.indices.filter { items[$0].group == group }
    }

    // MARK: - 圖層清單

    func selectLayer(at index: Int) {
        // 看不見的圖層無法在畫面上編輯。
        guard items.indices.contains(index), !items[index].isHidden else { return }
        selection = index
    }

    func selectGroup(_ group: Int) {
        guard members(of: group).contains(where: { !items[$0].isHidden }) else { return }
        selectedGroup = group
    }

    func toggleVisibility(at index: Int) {
        changeLayers { $0[index].isHidden.toggle() }
    }

    /// 有任一成員可見時全部隱藏，否則全部顯示。
    func toggleGroupVisibility(_ group: Int) {
        let indices = members(of: group)
        let hides = indices.contains { !items[$0].isHidden }
        changeLayers { layers in for index in indices { layers[index].isHidden = hides } }
    }

    /// 有任一成員未鎖定時全部鎖定，否則全部解鎖。
    func toggleGroupLock(_ group: Int) {
        let indices = members(of: group)
        let locks = indices.contains { !items[$0].isLocked }
        changeLayers { layers in for index in indices { layers[index].isLocked = locks } }
    }

    func toggleLock(at index: Int) {
        changeLayers { $0[index].isLocked.toggle() }
    }

    func removeLayer(at index: Int) {
        guard !items[index].isLocked else { return }
        changeLayers { $0.remove(at: index) }
    }

    /// 鎖定的成員留下。
    func removeGroup(_ group: Int) {
        changeLayers { $0.removeAll { $0.group == group && !$0.isLocked } }
    }

    /// 改完清單後，選取仍跟著原本那一層或群組；它被刪除、隱藏或解散時取消。
    func changeLayers(_ change: (inout [AnnotationLayer]) -> Void) {
        let selected = selection.flatMap { items.indices.contains($0) ? items[$0].id : nil }
        let group = selectedGroup
        var changed = items
        change(&changed)
        changed.dissolveLoneGroups()
        selection = nil
        selectedGroup = nil
        apply(changed)
        selection = changed.firstIndex { $0.id == selected && !$0.isHidden }
        if let group, changed.contains(where: { $0.group == group && !$0.isHidden }) { selectedGroup = group }
    }

    func undo() {
        if isCropping {
            if hasUnsavedCropDraft {
                cropDraft = history.crop ?? fullCanvasRect
                cropAspectRatio = .free
                return
            }
            guard history.canUndo else { return }
            isCropping = false
        }
        draft = nil
        selection = nil
        selectedGroup = nil
        history.undo()
    }

    func redo() {
        guard history.canRedo else { return }
        if isCropping { isCropping = false }
        draft = nil
        selection = nil
        selectedGroup = nil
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
        case .emoji: .emoji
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
        case .emoji(let symbol, _, let size):
            result.emoji = symbol
            result.size = size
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
        case .emoji(_, let center, _): .emoji(style.emoji, at: center, size: style.size)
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
