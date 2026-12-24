import AppKit
import Carbon.HIToolbox
import SnipGoCore
import SwiftUI

/// 標註舞台。同時只開一個，開啟時取得焦點，結束後交回原本的 App。
final class EditorController {
    private var panel: StagePanel?
    private var stage: StageView?
    private var canvas: CanvasView?
    private var layerList: NSView?
    private var dock: NSView?
    private var screen: NSScreen?
    private var model: EditorModel?
    private var session: CaptureSession?
    private var onCommit: () -> Void = {}
    /// 各工具的設定記到 App 結束。
    private var settings = ToolSettings()
    private var isCommitting = false
    /// 從 Speed Dial 直接點「裁剪」進入：確認裁剪後直接寫入剪貼簿並關閉。
    private var isQuickCrop = false
    /// 按過一次 Esc 時的標註內容；內容沒變再按一次才放棄。
    private var escapeArmed: EditRecipe?
    /// 截圖在螢幕上的原尺寸（point），縮放 100% 的基準。
    private var naturalSize = CGSize.zero
    /// 預設版面的畫布位置，也是縮放下限。
    private var fitFrame = CGRect.zero
    /// 目前可視底圖四角的透明圓角半徑（影像像素）。
    private var canvasPixelCornerRadii = CanvasCornerRadii.zero
    private static let maxZoom: CGFloat = 8
    /// ⌥1…⌥9、⌥0 依序切換筆盒中的工具。
    static let toolKeys = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
        kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0,
    ]
    /// 空白鍵＋拖曳或中鍵拖曳中，上一個舞台座標。
    private var panStart: CGPoint?

    var isActive: Bool { panel != nil }

    /// 若已有開著的舞台，其內容放棄。`stash` 是可貼上的暫存截圖；`startCropping` 為 true 時直接以快速裁剪模式開啟。
    func show(
        _ session: CaptureSession, stash: Backdrop?, startCropping: Bool = false, onCommit: @escaping () -> Void
    ) {
        close()
        guard let (screen, source) = Self.placement(of: session) else { return }

        let model = EditorModel(
            original: Backdrop(image: session.original, unit: session.screenScale), base: session.recipe.base,
            crop: session.recipe.crop, layers: session.recipe.layers, stash: stash, settings: settings)
        if startCropping { model.beginCrop() }
        let canvas = CanvasView(model: model)
        canvas.onConfirmCrop = { [weak self] in self?.confirmCrop() }
        let dock = FirstMouseHostingView(rootView: ToolDock(
            model: model,
            onSelectTool: { [weak self] in self?.selectTool($0) },
            onUndo: { [weak self] in self?.edit { $0.undo() } },
            onRedo: { [weak self] in self?.edit { $0.redo() } },
            onFinishText: { [weak canvas] in canvas?.finishTextEditing() },
            onTextColor: { [weak canvas] in canvas?.recolorText($0) ?? false },
            onToggleCrop: { [weak self] in self?.toggleCrop() },
            onConfirmCrop: { [weak self] in self?.confirmCrop() },
            onCancelCrop: { [weak self] in self?.cancelCropButton() },
            onToggleLayers: { [weak self] in self?.toggleLayers() },
            onPaste: { [weak self] in self?.paste() },
            onSwapBase: { [weak self] in self?.edit { $0.swapBase() } },
            onDiscard: { [weak self] in self?.discard() },
            onCommit: { [weak self] in self?.commit() }))

        let stage = StageView(frame: CGRect(origin: .zero, size: screen.frame.size))
        stage.onBackgroundClick = { [weak canvas] in canvas?.finishTextEditing() }
        stage.hitOverride = { [weak model, weak canvas] point in
            guard let model, let canvas, model.isCropping else { return nil }
            let reach = CanvasView.cropReach
            return canvas.frame.insetBy(dx: -reach, dy: -reach).contains(point) ? canvas : nil
        }
        stage.onMagnify = { [weak self, weak stage] event in
            guard let self, let stage else { return }
            zoom(to: zoomScale * (1 + event.magnification), around: stage.convert(event.locationInWindow, from: nil))
        }
        stage.onScroll = { [weak self] in self?.scroll($0) }
        let list = FirstMouseHostingView(rootView: LayerPanel(
            model: model, onFinishText: { [weak canvas] in canvas?.finishTextEditing() }))
        stage.addSubview(canvas)
        stage.addSubview(dock)
        stage.addSubview(list)

        let panel = StagePanel(screen: screen)
        panel.contentView = stage
        panel.onShortcut = { [weak self] in self?.handleShortcut($0) ?? false }
        panel.onKey = { [weak self] in self?.handleKey($0) ?? false }
        panel.onPointer = { [weak self] in self?.handlePointer($0) ?? false }
        panel.onFlags = { [weak model] in model?.showsShortcuts = $0 == .option }

        self.panel = panel
        self.stage = stage
        self.canvas = canvas
        self.dock = dock
        layerList = list
        self.model = model
        self.session = session
        self.onCommit = onCommit
        self.screen = screen
        isQuickCrop = startCropping

        // 交換過底圖時，畫布與原圖在螢幕上的位置無關。
        let isSourced = session.recipe.base == nil
        let isClear = arrange()
        // 放得下才預設打開，避免一開始就蓋住內容；裁剪模式中暫時隱藏。
        model.showsLayers = isClear
        list.isHidden = !isClear || model.isCropping
        model.onCanvasBoundsChange = { [weak self] in _ = self?.arrange() }

        AppFocus.take()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(canvas)
        let start: CGRect
        if isSourced, let origin = source {
            if !startCropping, let crop = session.recipe.crop {
                start = CGRect(
                    x: origin.x + crop.minX / session.screenScale,
                    y: origin.y + crop.minY / session.screenScale,
                    width: naturalSize.width, height: naturalSize.height)
            } else {
                start = CGRect(origin: origin, size: naturalSize)
            }
        } else {
            start = fitFrame
        }
        animateEntrance(stage: stage, canvas: canvas, from: start, dock: dock, list: list)
    }

    /// 依目前可視底圖排畫布、筆盒與圖層清單；回傳圖層清單是否不會蓋住其他內容。
    private func arrange() -> Bool {
        guard let screen, let canvas, let dock, let list = layerList, let model else { return false }
        let base = model.canvas
        let visible = model.visibleCanvasRect
        let natural = CGSize(width: visible.width / base.unit, height: visible.height / base.unit)
        let topInset = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
        let layout = Geometry.stageLayout(
            imageSize: natural, dockSize: dock.fittingSize, screen: screen.frame.size,
            topInset: topInset)
        canvas.frame = layout.image
        canvas.needsDisplay = true
        canvasPixelCornerRadii = CanvasCornerRadii.detect(in: base.image, visibleRect: visible, unit: base.unit)
        // 像素畫需落在整數座標上才不會糊。
        dock.frame = CGRect(
            origin: CGPoint(x: layout.dock.minX.rounded(), y: layout.dock.minY.rounded()), size: layout.dock.size)
        let side = Geometry.sidePanel(
            size: LayerPanel.size, avoiding: [layout.image, dock.frame], screen: screen.frame.size, topInset: topInset)
        list.frame = CGRect(
            origin: CGPoint(x: side.frame.minX.rounded(), y: side.frame.minY.rounded()), size: side.frame.size)
        list.isHidden = !model.showsLayers || model.isCropping
        if !model.isCropping, panStart == nil { NSCursor.arrow.set() }
        naturalSize = natural
        fitFrame = layout.image
        syncElevation()
        return side.isClear
    }

    private func syncElevation() {
        guard let stage, let canvas, let model else { return }
        let visible = model.visibleCanvasRect
        let scale = visible.width > 0 ? canvas.frame.width / visible.width : 1
        let radii = canvasPixelCornerRadii.scaled(by: scale, clampedTo: canvas.frame.size)
        stage.updateElevation(frame: canvas.frame, cornerRadii: radii, isCropping: model.isCropping)
    }

    /// 截圖所在的螢幕與螢幕內原點；原螢幕已移除時改用游標所在螢幕並置中。
    private static func placement(of session: CaptureSession) -> (NSScreen, CGPoint?)? {
        if let origin = session.sourceOrigin {
            let frame = CGRect(
                x: origin.x, y: origin.y,
                width: CGFloat(session.original.width) / session.screenScale,
                height: CGFloat(session.original.height) / session.screenScale)
            let overlaps = NSScreen.screens.compactMap { screen -> (NSScreen, CGRect, CGFloat)? in
                guard let id = screen.displayID else { return nil }
                let bounds = CGDisplayBounds(id)
                let overlap = bounds.intersection(frame)
                return overlap.isEmpty ? nil : (screen, bounds, overlap.width * overlap.height)
            }
            if let (screen, bounds, _) = overlaps.max(by: { $0.2 < $1.2 }) {
                return (screen, CGPoint(x: origin.x - bounds.minX, y: origin.y - bounds.minY))
            }
        }
        return NSScreen.underMouse.map { ($0, nil) }
    }

    /// 景深暗場淡入、畫布浮起、筆盒由下浮出；縮放過的影像從原位移到定位。
    private func animateEntrance(stage: StageView, canvas: CanvasView, from start: CGRect, dock: NSView, list: NSView) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let image = canvas.frame, resting = dock.frame
        stage.prepareEntrance(from: start, to: image)
        dock.alphaValue = 0
        list.alphaValue = 0
        dock.frame = resting.offsetBy(dx: 0, dy: 28)
        if start != image {
            // 移動期間沿用同一份點陣內容，不逐格重繪大圖。
            canvas.frame = start
            canvas.display()
            canvas.layerContentsRedrawPolicy = .onSetNeedsDisplay
        }
        NSAnimationContext.runAnimationGroup { context in
            let timing = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            context.duration = 0.24
            context.timingFunction = timing
            stage.animateEntrance(duration: 0.24, timingFunction: timing)
            dock.animator().alphaValue = 1
            list.animator().alphaValue = 1
            dock.animator().frame = resting
            canvas.animator().frame = image
        } completionHandler: { [weak stage, weak canvas] in
            MainActor.assumeIsolated {
                stage?.finishEntrance()
                canvas?.needsDisplay = true
            }
        }
    }

    private var zoomScale: CGFloat { (canvas?.frame.width ?? 0) / naturalSize.width }

    /// `scale` 以螢幕上的原尺寸為 1；`anchor` 預設為畫布可見部分的中心。
    private func zoom(to scale: CGFloat, around anchor: CGPoint? = nil) {
        guard let canvas, let stage = canvas.superview else { return }
        let fit = fitFrame.width / naturalSize.width
        let scale = min(max(scale, fit), max(Self.maxZoom, fit))
        let visible = canvas.frame.intersection(stage.bounds)
        let size = CGSize(width: naturalSize.width * scale, height: naturalSize.height * scale)
        // 回到下限時直接用預設版面，不留在縮放途中的位置。
        canvas.frame = scale == fit ? fitFrame : Geometry.clamped(
            Geometry.zoomed(canvas.frame, to: size, around: anchor ?? CGPoint(x: visible.midX, y: visible.midY)),
            in: stage.bounds)
        canvas.needsDisplay = true
        syncElevation()
        // 狀態會蓋住選項列，只短暫顯示。
        let text = String(localized: "縮放 \(Int((scale * 100).rounded()))%")
        model?.status = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak model] in
            if model?.status == text { model?.status = "" }
        }
    }

    /// ⌘＋捲動縮放；放大後捲動平移。
    private func scroll(_ event: NSEvent) {
        guard let canvas, let stage = canvas.superview else { return }
        // 滑鼠滾輪的單位是行，觸控板是 point。
        let isPrecise = event.hasPreciseScrollingDeltas
        if event.modifierFlags.contains(.command) {
            zoom(
                to: zoomScale * exp(event.scrollingDeltaY * (isPrecise ? 0.01 : 0.1)),
                around: stage.convert(event.locationInWindow, from: nil))
        } else {
            let step: CGFloat = isPrecise ? 1 : 40
            pan(dx: event.scrollingDeltaX * step, dy: event.scrollingDeltaY * step)
        }
    }

    /// 只在放大後移動，不露出多餘空白。
    private func pan(dx: CGFloat, dy: CGFloat) {
        guard let canvas, let stage = canvas.superview, canvas.frame.size != fitFrame.size else { return }
        canvas.frame = Geometry.clamped(canvas.frame.offsetBy(dx: dx, dy: dy), in: stage.bounds)
        syncElevation()
    }

    /// 空白鍵＋拖曳、中鍵拖曳移動影像。回傳 true 表示事件已處理。
    private func handlePointer(_ event: NSEvent) -> Bool {
        guard let stage = canvas?.superview else { return false }
        let point = stage.convert(event.locationInWindow, from: nil)
        switch event.type {
        case .keyDown:
            if !event.isARepeat, panStart == nil { NSCursor.openHand.set() }
        case .keyUp:
            if panStart == nil { NSCursor.arrow.set() }
        case .leftMouseDown, .otherMouseDown:
            // 以實際按鍵狀態判斷，漏收 keyUp 也不會卡在平移。
            let isSpaceDown = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Space))
            guard event.type == .otherMouseDown ? event.buttonNumber == 2 : isSpaceDown else { return false }
            canvas?.finishTextEditing()
            panStart = point
            NSCursor.closedHand.set()
        case .leftMouseDragged, .otherMouseDragged:
            guard let start = panStart else { return false }
            pan(dx: point.x - start.x, dy: point.y - start.y)
            panStart = point
        case .leftMouseUp, .otherMouseUp:
            guard panStart != nil else { return false }
            panStart = nil
            let isSpaceDown = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Space))
            (isSpaceDown ? NSCursor.openHand : NSCursor.arrow).set()
        default:
            return false
        }
        return true
    }

    private func edit(_ change: (EditorModel) -> Void) {
        canvas?.finishTextEditing()
        guard let model else { return }
        change(model)
    }

    private func selectTool(_ tool: AnnotationTool) {
        canvas?.finishTextEditing()
        guard let model else { return }
        if model.isCropping {
            model.applyCrop()
            isQuickCrop = false
        }
        model.tool = tool
    }

    private func toggleCrop() {
        canvas?.finishTextEditing()
        guard let model else { return }
        if model.isCropping {
            model.applyCrop()
            isQuickCrop = false
        } else {
            model.beginCrop()
        }
    }

    private func confirmCrop() {
        guard let model, model.isCropping else { return }
        model.applyCrop()
        if isQuickCrop { commit() }
    }

    private func cancelCropButton() {
        guard let model, model.isCropping else { return }
        if isQuickCrop {
            discard()
        } else {
            model.cancelCrop()
        }
    }

    private func paste() {
        guard let model else { return }
        if model.isCropping {
            model.applyCrop()
            isQuickCrop = false
        }
        canvas?.paste()
    }

    private func toggleLayers() {
        guard let model else { return }
        if model.isCropping {
            model.applyCrop()
            isQuickCrop = false
        }
        model.showsLayers.toggle()
        layerList?.isHidden = !model.showsLayers
    }

    /// 寫入剪貼簿後才關閉，切回原 App 就能直接貼上。
    private func commit() {
        guard !isCommitting, let session, let panel else { return }
        canvas?.finishTextEditing()
        if model?.isCropping == true { model?.applyCrop() }
        guard let history = model?.history else { return }
        isCommitting = true
        let completion = onCommit
        Task {
            defer { isCommitting = false }
            do {
                try await session.apply(history.items, base: history.base, crop: history.crop)
                // 寫入期間舞台可能已被關閉或換成另一張。
                guard self.panel === panel else { return }
                close()
                AppFocus.giveBack()
                completion()
            } catch {
                NSSound.beep()
                model?.status = error.localizedDescription
                Log.app.error("annotate failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func discard() {
        close()
        AppFocus.giveBack()
    }

    /// 有未儲存的修改時，第一次 Esc 只提醒。
    private func escape() {
        guard let model, let session else { return }
        let effectiveCrop = model.isCropping
            ? model.cropDraft.flatMap { CropGeometry.normalized($0, in: model.canvas.size) }
            : model.history.crop
        let edits = EditRecipe(layers: model.history.items, base: model.history.base, crop: effectiveCrop)
        let saved = EditRecipe(layers: session.recipe.layers, base: session.recipe.base, crop: session.recipe.crop)
        if edits == saved || edits == escapeArmed {
            discard()
        } else {
            escapeArmed = edits
            model.status = model.isCropping
                ? String(localized: "再按一次 Esc 放棄裁剪")
                : String(localized: "再按一次 Esc 放棄標註")
        }
    }

    private func close() {
        settings = model?.settings ?? settings
        let resetCursor = panStart != nil || model?.isCropping == true
        panel?.orderOut(nil)
        panel = nil
        stage = nil
        canvas = nil
        dock = nil
        screen = nil
        layerList = nil
        model = nil
        session = nil
        onCommit = {}
        escapeArmed = nil
        isQuickCrop = false
        canvasPixelCornerRadii = .zero
        if resetCursor { NSCursor.arrow.set() }
        panStart = nil
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if model?.isCropping == true {
                confirmCrop()
            } else {
                commit()
            }
        case kVK_ANSI_S where event.modifierFlags.contains(.option): commit()
        case kVK_ANSI_C where event.modifierFlags.contains(.option): toggleCrop()
        case let code where event.modifierFlags.contains(.option) && Self.toolKeys.contains(code):
            selectTool(AnnotationTool.pens[Self.toolKeys.firstIndex(of: code)!])
        case kVK_Escape:
            if model?.isCropping == true {
                if isQuickCrop {
                    escape()
                } else {
                    model?.cancelCrop()
                }
            } else if model?.tool != .select || model?.selection != nil || model?.selectedGroup != nil {
                // 先回到選取工具並取消選取，再放棄。
                model?.tool = .select
            } else {
                escape()
            }
        case kVK_Delete, kVK_ForwardDelete:
            guard model?.isCropping != true, model?.selection != nil || model?.selectedGroup != nil else { return false }
            model?.removeSelected()
        default: return false
        }
        return true
    }

    private func handleShortcut(_ event: NSEvent) -> Bool {
        guard let (key, isShifted) = event.commandShortcut else { return false }

        // 文字輸入中，編輯快捷鍵交給輸入欄位。
        if let editor = panel?.firstResponder as? NSTextView,
           let handled = editor.performEditingShortcut(key, isShifted: isShifted) {
            return handled
        }

        switch (key, isShifted) {
        case ("c", false): commit()
        case ("v", false):
            guard model?.stash != nil else { return false }
            paste()
        case ("z", false): edit { $0.undo() }
        case ("z", true): edit { $0.redo() }
        case ("w", false): discard()
        case ("=", _), ("+", _): zoom(to: zoomScale * 1.25)
        case ("-", false): zoom(to: zoomScale / 1.25)
        case ("0", false): zoom(to: 0)
        default: return false
        }
        return true
    }
}

/// 蓋住整個螢幕（含選單列）。層級低於彈出選單。
private final class StagePanel: NSPanel {
    var onShortcut: (NSEvent) -> Bool = { _ in false }
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onPointer: (NSEvent) -> Bool = { _ in false }
    /// 目前按著的修飾鍵；離開焦點時送空集合。
    var onFlags: (NSEvent.ModifierFlags) -> Void = { _ in }

    convenience init(screen: NSScreen) {
        self.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isOpaque = false
        backgroundColor = .clear
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }

    /// 不讓系統把視窗推到選單列下方。
    override func resignKey() {
        super.resignKey()
        onFlags([])
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onShortcut(event) || super.performKeyEquivalent(with: event)
    }

    /// Return 與 Esc 不論焦點在畫布或筆盒都有效；文字輸入中交給輸入欄位。`⌥S` 與縮圖卡片的存檔鍵同位，文字輸入中也送出；⌥ 數字切換工具亦同。
    override func sendEvent(_ event: NSEvent) {
        // 空白鍵與拖曳平移；文字輸入中空白鍵照常打字。
        let isSpace = [.keyDown, .keyUp].contains(event.type) && Int(event.keyCode) == kVK_Space
            && event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        let isPointer = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .otherMouseDown, .otherMouseDragged,
                         .otherMouseUp].contains(event.type)
        if (isPointer || isSpace && !(firstResponder is NSTextView)), onPointer(event) { return }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.type == .flagsChanged { onFlags(modifiers) }
        if event.type == .keyDown, modifiers == .option,
           Int(event.keyCode) == kVK_ANSI_S || Int(event.keyCode) == kVK_ANSI_C
           || EditorController.toolKeys.contains(Int(event.keyCode)), onKey(event) {
            return
        }
        if event.type == .keyDown, !(firstResponder is NSTextView),
           event.modifierFlags.intersection([.command, .option, .control]).isEmpty, onKey(event) {
            return
        }
        super.sendEvent(event)
    }
}
