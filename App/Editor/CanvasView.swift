import AppKit
import SnipGoCore

/// 顯示原圖與標註，滑鼠操作轉成原圖像素座標。
final class CanvasView: NSView, NSTextFieldDelegate {
    /// 命中與握把的容許距離（point）。
    private static let reach: CGFloat = 7
    /// 移動握把在線條上方的距離（point）。
    private static let gripOffset: CGFloat = 22
    /// 移動時對齊其他標註與畫布的距離（point）。
    private static let alignReach: CGFloat = 6

    private enum Drag {
        /// 畫新標註；`hit` 是單擊時要選取的既有標註。
        case create(hit: Int?)
        case move(Annotation, index: Int)
        /// 整個群組一起移動。
        case moveGroup(Int)
        case handle(Annotation, index: Int, handle: Int)
        /// 拖線身：第一次移動時才插入節點。
        case bend(Annotation, index: Int)
        case none
    }

    private let model: EditorModel
    private var drag = Drag.none
    private var dragStart = CGPoint.zero
    private var isDragging = false
    private var strokePoints: [CGPoint] = []
    private var lastPoint = CGPoint.zero
    private var textField: NSTextField?
    private var textOrigin = CGPoint.zero
    /// 正在改內容的既有文字。
    private var editingIndex: Int?
    /// Shift＋按下的標註：放開時沒有拖曳就加入或移出群組。
    private var shiftHit: Int?
    /// 群組已選取時按下的成員：放開時沒有拖曳就單獨選取它。
    private var memberHit: Int?
    /// 移動中對上的對齊線（像素），只畫在畫面上。
    private var guides: [AlignmentGuide] = []

    init(model: EditorModel) {
        self.model = model
        super.init(frame: .zero)
        // 在暗場上浮起。
        wantsLayer = true
        let lift = NSShadow()
        lift.shadowColor = .black.withAlphaComponent(0.6)
        lift.shadowBlurRadius = 18
        lift.shadowOffset = NSSize(width: 0, height: -6)
        shadow = lift
        model.onChange = { [weak self] in
            self?.styleTextField()
            self?.needsDisplay = true
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(String(localized: "標註畫布"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 縮放時輸入中的文字跟著改大小。
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        styleTextField()
    }

    /// 底圖可能在編輯中交換。
    private var image: CGImage { model.canvas.image }
    private var unit: CGFloat { model.canvas.unit }
    private var imageSize: CGSize { CGSize(width: image.width, height: image.height) }
    /// 顯示大小由舞台決定（含縮放），這裡只維持比例。
    private var imageRect: CGRect { Geometry.fitRect(imageSize, in: bounds, maxScale: .infinity) }
    /// 每個 view point 等於幾個影像像素。
    private var pixelsPerPoint: CGFloat { imageSize.width / imageRect.width }

    override func accessibilityFrame() -> NSRect {
        window?.convertToScreen(convert(imageRect, to: nil)) ?? .zero
    }

    // MARK: - 繪製

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = imageRect
        let full = CGRect(origin: .zero, size: imageSize)
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / full.width, y: rect.height / full.height)
        context.clip(to: full)
        context.interpolationQuality = .high
        Renderer.drawImage(image, in: full, context: context)
        var shown = model.items
        if let editingIndex, shown.indices.contains(editingIndex) { shown.remove(at: editingIndex) }
        Renderer.draw(shown, over: image, unit: unit, in: context)
        context.restoreGState()
        if editingIndex == nil, let selected = model.selected {
            drawSelection(selected, isLocked: model.isSelectionLocked, in: context)
        }
        if let box = model.selectedGroup.map({ groupBox($0) }), !box.isNull { drawOutline(viewRect(box), in: context) }
        drawGuides(in: context)
    }

    /// 對齊線：與選取外框相同的深底白色虛線，限制在影像內。
    private func drawGuides(in context: CGContext) {
        guard !guides.isEmpty else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: imageRect)
        let path = CGMutablePath()
        for guide in guides {
            let a: CGPoint, b: CGPoint
            switch guide.axis {
            case .vertical:
                a = CGPoint(x: guide.position, y: guide.span.lowerBound)
                b = CGPoint(x: guide.position, y: guide.span.upperBound)
            case .horizontal:
                a = CGPoint(x: guide.span.lowerBound, y: guide.position)
                b = CGPoint(x: guide.span.upperBound, y: guide.position)
            }
            path.move(to: viewPoint(a))
            path.addLine(to: viewPoint(b))
        }
        context.setLineWidth(1)
        context.addPath(path)
        context.setStrokeColor(gray: 0, alpha: 0.7)
        context.strokePath()
        context.addPath(path)
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.strokePath()
    }

    /// 虛線外框。
    private func drawOutline(_ rect: CGRect, in context: CGContext) {
        let outline = rect.insetBy(dx: -3, dy: -3)
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineWidth(1)
        context.setStrokeColor(gray: 0, alpha: 0.7)
        context.stroke(outline)
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.stroke(outline)
    }

    /// 選取框與握把只畫在畫面上，不進輸出。鎖定的只有外框。
    private func drawSelection(_ annotation: Annotation, isLocked: Bool, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        if isLocked { return drawOutline(viewRect(annotation.bounds(unit: unit)), in: context) }
        if case .line = annotation {} else { drawOutline(viewRect(annotation.bounds(unit: unit)), in: context) }
        for handle in annotation.handles(unit: unit) { drawHandle(viewPoint(handle), in: context) }
        if let grip = grip(of: annotation) {
            drawHandle(grip, size: 14, in: context)
            // 十字箭號表示移動。
            context.setFillColor(gray: 0.1, alpha: 1)
            context.fill(CGRect(x: grip.x - 4, y: grip.y - 1, width: 8, height: 2))
            context.fill(CGRect(x: grip.x - 1, y: grip.y - 4, width: 2, height: 8))
        }
    }

    /// 像素風方形握把。
    private func drawHandle(_ center: CGPoint, size: CGFloat = 9, in context: CGContext) {
        let square = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        context.setFillColor(gray: 0.1, alpha: 1)
        context.fill(square)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(square.insetBy(dx: 1.5, dy: 1.5))
    }

    private func grip(of annotation: Annotation) -> CGPoint? {
        guard case .line = annotation else { return nil }
        let box = viewRect(annotation.bounds(unit: unit))
        let y = box.minY - Self.gripOffset
        // 上方超出畫布時改放下方。
        return CGPoint(x: box.midX, y: y > imageRect.minY ? y : box.maxY + Self.gripOffset)
    }

    private func viewPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: imageRect.minX + point.x / pixelsPerPoint, y: imageRect.minY + point.y / pixelsPerPoint)
    }

    private func viewRect(_ rect: CGRect) -> CGRect {
        CGRect(
            origin: viewPoint(rect.origin),
            size: CGSize(width: rect.width / pixelsPerPoint, height: rect.height / pixelsPerPoint))
    }

    private func imagePoint(_ point: CGPoint) -> CGPoint {
        Geometry.imagePoint(point, in: imageRect, imageSize: imageSize)
    }

    /// 貼上暫存截圖，置於畫面上看得到的範圍中央。
    func paste() {
        finishTextEditing()
        let stage = superview.map { convert($0.bounds, from: $0) } ?? bounds
        let visible = stage.intersection(imageRect)
        model.paste(at: imagePoint(CGPoint(x: visible.midX, y: visible.midY)))
    }

    // MARK: - 滑鼠

    override func mouseDown(with event: NSEvent) {
        finishTextEditing()
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        dragStart = point
        isDragging = false
        drag = .none
        shiftHit = nil
        memberHit = nil

        if event.clickCount == 2, handleDoubleClick(at: point) { return }
        if event.modifierFlags.contains(.command), beginMove(at: point) { return }
        // 移動握把可能落在影像外緣。
        if let index = model.selection, let selected = model.selected, !model.isSelectionLocked {
            if let grip = grip(of: selected), near(point, grip, Self.reach + 3) {
                drag = .move(selected, index: index)
                return
            }
            if let handle = handleIndex(of: selected, at: point) {
                drag = .handle(selected, index: index, handle: handle)
                return
            }
        }
        guard imageRect.contains(point) else {
            model.selection = nil
            return
        }

        let target = imagePoint(point)
        // 鎖定的選取項：選取工具點它維持選取不動；繪圖工具則照常在上面畫。
        if let index = model.selection, let selected = model.selected,
           !(model.isSelectionLocked && model.tool != .select),
           selected.hits(target, tolerance: tolerance, unit: unit, includingInterior: model.tool == .select) {
            if model.isSelectionLocked {
                drag = .none
            } else if case .line = selected {
                drag = .bend(selected, index: index)
            } else {
                drag = .move(selected, index: index)
            }
            return
        }
        if event.modifierFlags.contains(.shift),
           let hit = model.items.topmost(at: target, tolerance: tolerance, unit: unit, includingInterior: true) {
            shiftHit = hit
            // 拖曳時照常畫線（角度吸附）。
            if model.tool != .select {
                drag = .create(hit: nil)
                strokePoints = [target]
            }
            return
        }
        if let group = model.selectedGroup, groupHit(group, at: target) {
            drag = .moveGroup(group)
            memberHit = model.items.topmost(at: target, tolerance: tolerance, unit: unit, includingInterior: true)
                .flatMap { model.items[$0].group == group ? $0 : nil }
            return
        }
        let hit = model.items.topmost(
            at: target, tolerance: tolerance, unit: unit, includingInterior: model.tool == .select)
        if model.tool == .select {
            model.select(hit)
            if let hit { drag = moving(hit) }
        } else {
            drag = .create(hit: hit)
            strokePoints = [target]
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !isDragging {
            guard Geometry.isDrag(from: dragStart, to: point) else { return }
            isDragging = true
            if case .create = drag { model.selection = nil }
            if case .bend(let line, let index) = drag,
               let inserted = line.insertingNode(at: imagePoint(dragStart)) {
                drag = .handle(inserted.annotation, index: index, handle: inserted.index)
            }
        }
        update(to: point, modifiers: event.modifierFlags)
    }

    /// 拖曳中按下或放開 Shift、⌃ 立即生效。
    override func flagsChanged(with event: NSEvent) {
        guard isDragging else { return super.flagsChanged(with: event) }
        update(to: lastPoint, modifiers: event.modifierFlags)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            drag = .none
            isDragging = false
            strokePoints = []
            shiftHit = nil
            memberHit = nil
            guides = []
        }
        let point = convert(event.locationInWindow, from: nil)
        if isDragging {
            let isConstrained = event.modifierFlags.contains(.shift)
            update(to: point, modifiers: event.modifierFlags)
            guard case .create = drag else { return model.commitDraft() }
            // 預覽用的清單丟掉，改由模型正式新增。
            let created = model.draft == nil
                ? nil : annotation(to: constrain(point, isConstrained), constrained: isConstrained)
            model.draft = nil
            // 拖回起點附近視為取消；自由筆畫的螢光筆可以繞回原處。
            let isFreehand = model.tool == .highlight && !isConstrained
            guard let created, isFreehand || Geometry.isDrag(from: dragStart, to: point) else { return }
            // 螢光筆常連續畫好幾筆，不自動選取，避免下一筆變成拖動上一筆。
            model.add(created, selecting: created.tool != .highlight)
        } else if let shiftHit {
            model.toggleInGroup(shiftHit)
        } else if let memberHit {
            model.selection = memberHit
        } else if case .create(let hit) = drag {
            click(at: imagePoint(point), hit: hit)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        finishTextEditing()
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        dragStart = point
        isDragging = false
        drag = .none
        _ = beginMove(at: point)
    }

    override func rightMouseDragged(with event: NSEvent) { mouseDragged(with: event) }
    override func rightMouseUp(with event: NSEvent) { mouseUp(with: event) }

    /// 右鍵或 ⌘＋左鍵按住任何標註直接移動：線身左鍵拖是掰彎，觸控板則不好按右鍵拖。
    private func beginMove(at point: CGPoint) -> Bool {
        guard imageRect.contains(point) else { return false }
        let target = imagePoint(point)
        // 不會畫新標註，框內也算命中；重疊時以已選取的為準。
        if let group = model.selectedGroup, groupHit(group, at: target) {
            drag = .moveGroup(group)
            return true
        }
        let selectedHit = model.selection.flatMap { index in
            model.selected?.hits(target, tolerance: tolerance, unit: unit, includingInterior: true) == true ? index : nil
        }
        if let selectedHit {
            drag = moving(selectedHit, asMember: false)
            return true
        }
        guard let index = model.items.topmost(at: target, tolerance: tolerance, unit: unit, includingInterior: true)
        else { return false }
        model.select(index)
        drag = moving(index)
        return true
    }

    /// 拖動第 `index` 層：群組成員整組移動；鎖定的不動。
    private func moving(_ index: Int, asMember: Bool = true) -> Drag {
        let layer = model.items[index]
        if asMember, let group = layer.group { return .moveGroup(group) }
        return layer.isLocked ? .none : .move(layer.annotation, index: index)
    }

    /// 可見成員的外接矩形（像素），即畫面上的虛線外框；`excludingLocked` 時只算會移動的成員。
    private func groupBox(_ group: Int, in items: [AnnotationLayer]? = nil, excludingLocked: Bool = false) -> CGRect {
        let items = items ?? model.items
        return items.filter { $0.group == group && !$0.isHidden && !(excludingLocked && $0.isLocked) }
            .reduce(CGRect.null) { $0.union($1.annotation.bounds(unit: unit)) }
    }

    /// 虛線外框內都算，不分工具：繪圖工具下框線內部與成員間的空白也能拖。
    private func groupHit(_ group: Int, at target: CGPoint) -> Bool {
        groupBox(group).insetBy(dx: -tolerance, dy: -tolerance).contains(target)
    }

    /// Shift：角度吸附；⌃：移動時暫不對齊。
    private func update(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        lastPoint = point
        let constrained = modifiers.contains(.shift), aligning = !modifiers.contains(.control)
        let target = imagePoint(point)
        var items = model.history.items
        let start = imagePoint(dragStart)
        let offset = CGVector(dx: target.x - start.x, dy: target.y - start.y)
        guides = []
        switch drag {
        case .create:
            if model.tool == .highlight { strokePoints.append(target) }
            guard let new = annotation(to: constrain(point, constrained), constrained: constrained) else { return }
            items.insert(new)
        case .move(let original, let index):
            let moving = original.bounds(unit: unit)
            let others = items.indices.filter { $0 != index }
            let shift = aligning ? aligned(moving, offset: offset, others: others, in: items) : offset
            items[index].annotation = original.moved(by: shift)
        case .moveGroup(let group):
            // 鎖定的成員不動，仍是對齊目標。
            let others = items.indices.filter { items[$0].group != group || items[$0].isLocked }
            let box = groupBox(group, in: items, excludingLocked: true)
            let shift = aligning ? aligned(box, offset: offset, others: others, in: items) : offset
            for index in items.indices where items[index].group == group && !items[index].isLocked {
                items[index].annotation = items[index].annotation.moved(by: shift)
            }
        case .handle(let original, let index, let handle):
            var end = target
            // 以前一個節點為基準；拖起點時以第二個節點為基準。
            if constrained, case .line(let nodes, _, _) = original {
                end = Geometry.snapped(target, around: nodes[handle > 0 ? handle - 1 : 1])
            }
            items[index].annotation = original.movingHandle(handle, to: end, unit: unit)
        case .bend, .none:
            return
        }
        model.draft = items
    }

    /// 位移後對齊其他可見標註與畫布，更新對齊線並回傳修正後的位移。
    private func aligned(
        _ box: CGRect, offset: CGVector, others: [Int], in items: [AnnotationLayer]
    ) -> CGVector {
        guard !box.isNull else { return offset }
        let targets = others.filter { !items[$0].isHidden }.map { items[$0].annotation.bounds(unit: unit) }
            + [CGRect(origin: .zero, size: imageSize)]
        let result = Geometry.alignment(
            of: box.offsetBy(dx: offset.dx, dy: offset.dy), to: targets, threshold: Self.alignReach * pixelsPerPoint)
        guides = result.guides
        return CGVector(dx: offset.dx + result.offset.dx, dy: offset.dy + result.offset.dy)
    }

    /// 畫直線、箭頭與螢光筆時按住 Shift，角度固定在 15° 的倍數。
    private func constrain(_ point: CGPoint, _ constrained: Bool) -> CGPoint {
        let target = imagePoint(point)
        guard constrained, [.line, .arrow, .highlight].contains(model.tool), let start = strokePoints.first
        else { return target }
        return Geometry.snapped(target, around: start)
    }

    /// 沒有拖曳：選取既有標註，或蓋章、輸入文字。
    private func click(at target: CGPoint, hit: Int?) {
        if let hit {
            model.select(hit)
            return
        }
        switch model.tool {
        case .step:
            let style = model.style(of: .step)
            model.add(.step(at: target, color: style.color, size: style.size))
        case .emoji:
            let style = model.style(of: .emoji)
            model.add(.emoji(style.emoji, at: target, size: style.size))
        case .text:
            model.selection = nil
            beginTextEditing(at: target)
        default:
            model.selection = nil
        }
    }

    /// 雙擊節點刪除；雙擊文字改內容。
    private func handleDoubleClick(at point: CGPoint) -> Bool {
        if let index = model.selection, let selected = model.selected, !model.isSelectionLocked,
           let handle = handleIndex(of: selected, at: point), let shorter = selected.removingNode(handle) {
            var items = model.items
            items[index].annotation = shorter
            model.apply(items)
            return true
        }
        let target = imagePoint(point)
        guard let index = model.items.topmost(at: target, tolerance: tolerance, unit: unit, includingInterior: false),
              !model.items[index].isLocked,
              case .text(let string, let origin, _, let colors) = model.items[index].annotation
        else { return false }
        model.selection = index
        beginTextEditing(at: origin, replacing: index, string: string, colors: colors)
        return true
    }

    private var tolerance: CGFloat { Self.reach * pixelsPerPoint }

    private func near(_ a: CGPoint, _ b: CGPoint, _ distance: CGFloat) -> Bool {
        hypot(a.x - b.x, a.y - b.y) <= distance
    }

    private func handleIndex(of annotation: Annotation, at point: CGPoint) -> Int? {
        annotation.handles(unit: unit).firstIndex { near(point, viewPoint($0), Self.reach) }
    }

    private func annotation(to end: CGPoint, constrained: Bool) -> Annotation? {
        guard let start = strokePoints.first else { return nil }
        let rect = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y),
            width: abs(start.x - end.x), height: abs(start.y - end.y))
        let style = model.style(of: model.tool)
        return switch model.tool {
        case .arrow: .line(points: [start, end], style: style.line, hasArrow: true)
        case .line: .line(points: [start, end], style: style.line, hasArrow: false)
        case .rectangle: .rectangle(rect, style: style.line)
        // 按住 Shift 時整筆是直線；放開則回到手繪路徑。
        case .highlight:
            .highlight(
                points: constrained ? [start, end] : strokePoints, color: style.color, width: style.width)
        case .spotlight: .spotlight(rect)
        case .mosaic: .mosaic(rect)
        case .step: .step(at: end, color: style.color, size: style.size)
        case .emoji: .emoji(style.emoji, at: end, size: style.size)
        case .select, .text, .image: nil
        }
    }

    // MARK: - 文字輸入

    /// 把輸入中的文字變成標註。
    func finishTextEditing() {
        guard let field = textField else { return }
        textField = nil
        // 先交回焦點，讓輸入法組字中的內容寫回欄位。
        window?.makeFirstResponder(self)
        // 結尾的空行不保留。
        let content = field.attributedStringValue
        var string = content.string
        while string.last?.isNewline == true { string.removeLast() }
        field.removeFromSuperview()
        let isBlank = string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let index = editingIndex {
            editingIndex = nil
            var items = model.items
            guard items.indices.contains(index), case .text(_, let origin, let style, _) = items[index].annotation
            else { return }
            if isBlank {
                model.removeLayer(at: index)
            } else {
                let colors = Self.colorRuns(in: content, length: string.utf16.count, base: style.color)
                items[index].annotation = .text(string, at: origin, style: style, colors: colors)
                model.apply(items)
            }
        } else if !isBlank {
            let style = model.style(of: .text).text
            let colors = Self.colorRuns(in: content, length: string.utf16.count, base: style.color)
            model.add(.text(string, at: textOrigin, style: style, colors: colors))
        }
        needsDisplay = true
    }

    private func cancelTextEditing() {
        guard let field = textField else { return }
        textField = nil
        editingIndex = nil
        window?.makeFirstResponder(self)
        field.removeFromSuperview()
        needsDisplay = true
    }

    private func beginTextEditing(
        at origin: CGPoint, replacing index: Int? = nil, string: String = "", colors: [TextColorRun] = []
    ) {
        textOrigin = origin
        editingIndex = index
        let style = textFieldStyle
        let font = textFieldFont(style)
        let base = Self.colorAttributes(style.color).merging([.font: font]) { $1 }
        let content = NSMutableAttributedString(string: string, attributes: base)
        for run in colors {
            let range = run.range.clamped(to: 0..<content.length)
            content.addAttributes(Self.colorAttributes(run.color), range: NSRange(range))
        }
        let field = NSTextField(string: "")
        // 可對反白的字個別設色。
        field.allowsEditingTextAttributes = true
        field.font = font
        field.textColor = NSColor(cgColor: style.color.cgColor)
        field.attributedStringValue = content
        field.isBordered = false
        field.drawsBackground = true
        field.focusRingType = .none
        field.usesSingleLineMode = false
        field.maximumNumberOfLines = 0
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = self
        field.setAccessibilityLabel(String(localized: "標註文字"))
        addSubview(field)
        textField = field
        styleTextField()
        window?.makeFirstResponder(field)
        // 空白欄位輸入的字沿用主色。
        (field.currentEditor() as? NSTextView)?.typingAttributes.merge(base) { $1 }
        needsDisplay = true
    }

    private var textFieldStyle: TextStyle {
        editingIndex == nil ? model.style(of: .text).text : model.style.text
    }

    private func textFieldFont(_ style: TextStyle) -> NSFont {
        Renderer.font(style, size: style.size * unit / pixelsPerPoint) as NSFont
    }

    private static let colorKey = NSAttributedString.Key("SnipGoAnnotationColor")

    /// 顯示用的 NSColor 加上對應的 `AnnotationColor`，結束時據此還原各段顏色。
    private static func colorAttributes(_ color: AnnotationColor) -> [NSAttributedString.Key: Any] {
        [.foregroundColor: NSColor(cgColor: color.cgColor) ?? .red, colorKey: color]
    }

    /// 與主色不同的連續範圍；沒有標記的字視為主色。
    private static func colorRuns(in text: NSAttributedString, length: Int, base: AnnotationColor) -> [TextColorRun] {
        var runs: [TextColorRun] = []
        text.enumerateAttribute(colorKey, in: NSRange(location: 0, length: min(length, text.length))) { value, range, _ in
            guard let color = value as? AnnotationColor, color != base else { return }
            let span = range.location..<NSMaxRange(range)
            if let last = runs.last, last.range.upperBound == span.lowerBound, last.color == color {
                runs[runs.count - 1].range = last.range.lowerBound..<span.upperBound
            } else {
                runs.append(TextColorRun(range: span, color: color))
            }
        }
        return runs
    }

    /// 輸入中改色：有反白時只改反白的字並回傳 true；否則整段改色並回傳 false，由呼叫端改主色。
    func recolorText(_ color: AnnotationColor) -> Bool {
        guard let editor = textField?.currentEditor() as? NSTextView, let storage = editor.textStorage
        else { return false }
        let attributes = Self.colorAttributes(color)
        let selected = editor.selectedRange()
        if selected.length > 0 {
            storage.addAttributes(attributes, range: selected)
            return true
        }
        storage.addAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        editor.typingAttributes.merge(attributes) { $1 }
        return false
    }

    /// 輸入框的字型、對齊、位置與大小跟著目前樣式與內容；顏色保留各字自己的。
    private func styleTextField() {
        guard let field = textField else { return }
        let style = textFieldStyle
        let font = textFieldFont(style)
        let alignment: NSTextAlignment = switch style.alignment {
        case .left: .left
        case .center: .center
        case .right: .right
        }
        field.alignment = alignment
        if let editor = field.currentEditor() as? NSTextView, let storage = editor.textStorage {
            storage.addAttribute(.font, value: font, range: NSRange(location: 0, length: storage.length))
            editor.typingAttributes[.font] = font
            editor.alignment = alignment
        }
        field.backgroundColor = style.hasBackground ? .white : .textBackgroundColor.withAlphaComponent(0.6)
        let point = viewPoint(textOrigin)
        // 結尾是換行時補一個字，讓空行也算進高度。
        let text = field.stringValue
        let measured = NSAttributedString(
            string: text.isEmpty || text.last?.isNewline == true ? text + " " : text, attributes: [.font: font]
        ).boundingRect(
            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        // 欄位內有約 2pt 的左右留白。置中與靠右時欄位寬度貼齊文字，對齊位置才與成品一致。
        let height = measured.height.rounded(.up) + 2
        switch style.alignment {
        case .left:
            field.frame = CGRect(
                x: point.x - 2, y: point.y, width: max(80, bounds.maxX - point.x, measured.width + 10), height: height)
        case .center:
            let width = measured.width + 10
            field.frame = CGRect(x: point.x + measured.width / 2 - width / 2, y: point.y, width: width, height: height)
        case .right:
            let width = measured.width + 10
            field.frame = CGRect(x: point.x + measured.width + 2 - width, y: point.y, width: width, height: height)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        styleTextField()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            // Shift+Return 換行，Return 結束。
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertNewlineIgnoringFieldEditor(nil)
            } else {
                finishTextEditing()
            }
        case #selector(NSResponder.cancelOperation(_:)): cancelTextEditing()
        default: return false
        }
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        finishTextEditing()
    }
}
