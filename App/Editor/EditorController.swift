import AppKit
import Carbon.HIToolbox
import SnipGoCore
import SwiftUI

/// 原地標註舞台。同時只開一個，開啟時取得焦點，結束後交回原本的 App。
final class EditorController {
    private var panel: StagePanel?
    private var canvas: CanvasView?
    private var layerList: NSView?
    private var model: EditorModel?
    private var session: CaptureSession?
    private var onCommit: () -> Void = {}
    private var previousApp: NSRunningApplication?
    /// 各工具的設定記到 App 結束。
    private var settings = ToolSettings()
    private var isCommitting = false
    /// 按過一次 Esc 時的標註內容；內容沒變再按一次才放棄。
    private var escapeArmed: [AnnotationLayer]?

    var isActive: Bool { panel != nil }

    /// 若已有開著的舞台，其內容放棄。
    func show(_ session: CaptureSession, onCommit: @escaping () -> Void) {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { previousApp = front }
        close()
        guard let (screen, source) = Self.placement(of: session) else { return }

        let model = EditorModel(layers: session.recipe.layers, settings: settings)
        let canvas = CanvasView(image: session.original, unit: session.screenScale, model: model)
        let dock = FirstMouseHostingView(rootView: ToolDock(
            model: model,
            onUndo: { [weak self] in self?.edit { $0.undo() } },
            onRedo: { [weak self] in self?.edit { $0.redo() } },
            onFinishText: { [weak canvas] in canvas?.finishTextEditing() },
            onToggleLayers: { [weak self] in self?.toggleLayers() },
            onDiscard: { [weak self] in self?.discard() },
            onCommit: { [weak self] in self?.commit() }))

        let natural = CGSize(
            width: CGFloat(session.original.width) / session.screenScale,
            height: CGFloat(session.original.height) / session.screenScale)
        let topInset = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
        let layout = Geometry.stageLayout(
            imageSize: natural, source: source, dockSize: dock.fittingSize, screen: screen.frame.size,
            topInset: topInset)

        let stage = StageView(frame: CGRect(origin: .zero, size: screen.frame.size))
        stage.onBackgroundClick = { [weak canvas] in canvas?.finishTextEditing() }
        canvas.frame = layout.image
        // 像素畫需落在整數座標上才不會糊。
        dock.frame = CGRect(
            origin: CGPoint(x: layout.dock.minX.rounded(), y: layout.dock.minY.rounded()), size: layout.dock.size)
        let list = FirstMouseHostingView(rootView: LayerPanel(
            model: model, onFinishText: { [weak canvas] in canvas?.finishTextEditing() }))
        let side = Geometry.sidePanel(
            size: LayerPanel.size, avoiding: [layout.image, dock.frame], screen: screen.frame.size, topInset: topInset)
        list.frame = CGRect(
            origin: CGPoint(x: side.frame.minX.rounded(), y: side.frame.minY.rounded()), size: side.frame.size)
        // 放得下才預設打開，避免一開始就蓋住內容。
        model.showsLayers = side.isClear
        list.isHidden = !side.isClear
        stage.addSubview(canvas)
        stage.addSubview(dock)
        stage.addSubview(list)

        let panel = StagePanel(screen: screen)
        panel.contentView = stage
        panel.onShortcut = { [weak self] in self?.handleShortcut($0) ?? false }
        panel.onKey = { [weak self] in self?.handleKey($0) ?? false }

        self.panel = panel
        self.canvas = canvas
        layerList = list
        self.model = model
        self.session = session
        self.onCommit = onCommit

        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(canvas)
        let start = source.map { CGRect(origin: $0, size: natural) } ?? layout.image
        animateEntrance(stage: stage, canvas: canvas, from: start, dock: dock, list: list)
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

    /// 暗場淡入、筆盒由下浮出；縮放過的影像從原位移到定位。
    private func animateEntrance(stage: StageView, canvas: CanvasView, from start: CGRect, dock: NSView, list: NSView) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let image = canvas.frame, resting = dock.frame
        stage.dim.alphaValue = 0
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
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            stage.dim.animator().alphaValue = 1
            dock.animator().alphaValue = 1
            list.animator().alphaValue = 1
            dock.animator().frame = resting
            canvas.animator().frame = image
        } completionHandler: {
            MainActor.assumeIsolated { canvas.needsDisplay = true }
        }
    }

    private func edit(_ change: (EditorModel) -> Void) {
        canvas?.finishTextEditing()
        guard let model else { return }
        change(model)
    }

    private func toggleLayers() {
        guard let model else { return }
        model.showsLayers.toggle()
        layerList?.isHidden = !model.showsLayers
    }

    /// 寫入剪貼簿後才關閉，切回原 App 就能直接貼上。
    private func commit() {
        guard !isCommitting, let session, let panel else { return }
        canvas?.finishTextEditing()
        guard let layers = model?.history.items else { return }
        isCommitting = true
        let completion = onCommit
        Task {
            defer { isCommitting = false }
            do {
                try await session.apply(layers)
                // 寫入期間舞台可能已被關閉或換成另一張。
                guard self.panel === panel else { return }
                close()
                returnFocus()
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
        returnFocus()
    }

    /// 有未儲存的修改時，第一次 Esc 只提醒。
    private func escape() {
        guard let model, let session else { return }
        let items = model.history.items
        if items == session.recipe.layers || items == escapeArmed {
            discard()
        } else {
            escapeArmed = items
            model.status = "再按一次 Esc 放棄標註"
        }
    }

    private func close() {
        settings = model?.settings ?? settings
        panel?.orderOut(nil)
        panel = nil
        canvas = nil
        layerList = nil
        model = nil
        session = nil
        onCommit = {}
        escapeArmed = nil
    }

    private func returnFocus() {
        guard let app = previousApp, !app.isTerminated else { return }
        NSApp.yieldActivation(to: app)
        app.activate()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: commit()
        case kVK_Escape:
            // 先取消選取，再放棄。
            if model?.selection != nil { model?.selection = nil } else { escape() }
        case kVK_Delete, kVK_ForwardDelete:
            guard model?.selection != nil else { return false }
            model?.removeSelected()
        default: return false
        }
        return true
    }

    private func handleShortcut(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command || flags == [.command, .shift],
              let key = event.charactersIgnoringModifiers?.lowercased()
        else { return false }
        let isShifted = flags.contains(.shift)

        // 文字輸入中，編輯快捷鍵交給輸入欄位。
        if let editor = panel?.firstResponder as? NSTextView {
            let action: Selector? = switch (key, isShifted) {
            case ("c", false): #selector(NSText.copy(_:))
            case ("v", false): #selector(NSText.paste(_:))
            case ("x", false): #selector(NSText.cut(_:))
            case ("a", false): #selector(NSText.selectAll(_:))
            case ("z", false): Selector(("undo:"))
            case ("z", true): Selector(("redo:"))
            default: nil
            }
            if let action { return NSApp.sendAction(action, to: nil, from: editor) }
        }

        switch (key, isShifted) {
        case ("c", false): commit()
        case ("z", false): edit { $0.undo() }
        case ("z", true): edit { $0.redo() }
        case ("w", false): discard()
        default: return false
        }
        return true
    }
}

/// 蓋住整個螢幕（含選單列）。層級低於彈出選單。
private final class StagePanel: NSPanel {
    var onShortcut: (NSEvent) -> Bool = { _ in false }
    var onKey: (NSEvent) -> Bool = { _ in false }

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
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onShortcut(event) || super.performKeyEquivalent(with: event)
    }

    /// Return 與 Esc 不論焦點在畫布或筆盒都有效；文字輸入中交給輸入欄位。
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !(firstResponder is NSTextView),
           event.modifierFlags.intersection([.command, .option, .control]).isEmpty, onKey(event) {
            return
        }
        super.sendEvent(event)
    }
}
