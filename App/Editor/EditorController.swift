import AppKit
import SnipGoCore
import SwiftUI

/// 標註視窗。同時只開一個，開啟時取得焦點，結束後交回原本的 App。
final class EditorController: NSObject, NSWindowDelegate {
    private static let toolbarHeight: CGFloat = 48
    private static let padding: CGFloat = 12
    private static let minimumWidth: CGFloat = 600

    private var window: EditorWindow?
    private var canvas: CanvasView?
    private var model: EditorModel?
    private var session: CaptureSession?
    private var onCommit: () -> Void = {}
    private var previousApp: NSRunningApplication?
    private var isCommitting = false

    /// 若已有開著的標註視窗，其內容放棄。
    func show(_ session: CaptureSession, onCommit: @escaping () -> Void) {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { previousApp = front }
        close()

        let model = EditorModel(annotations: session.recipe.annotations)
        let canvas = CanvasView(image: session.original, unit: session.screenScale, model: model)
        canvas.onReturn = { [weak self] in self?.commit() }
        let toolbar = NSHostingView(rootView: EditorToolbar(
            model: model,
            onUndo: { [weak self] in self?.edit { $0.undo() } },
            onRedo: { [weak self] in self?.edit { $0.redo() } },
            onCommit: { [weak self] in self?.commit() }))
        toolbar.sizingOptions = []

        let visible = NSScreen.underMouse?.visibleFrame ?? .zero
        let limit = CGSize(width: visible.width * 0.9, height: visible.height * 0.85 - Self.toolbarHeight)
        let shown = Geometry.fitRect(
            CGSize(width: session.original.width, height: session.original.height),
            in: CGRect(origin: .zero, size: limit), maxScale: 1 / session.screenScale).size
        let size = CGSize(
            width: max(Self.minimumWidth, shown.width.rounded(.up) + Self.padding * 2),
            height: shown.height.rounded(.up) + Self.padding * 2 + Self.toolbarHeight)

        let content = NSView(frame: CGRect(origin: .zero, size: size))
        canvas.frame = CGRect(x: 0, y: 0, width: size.width, height: size.height - Self.toolbarHeight)
            .insetBy(dx: Self.padding, dy: Self.padding)
        toolbar.frame = CGRect(
            x: 0, y: size.height - Self.toolbarHeight, width: size.width, height: Self.toolbarHeight)
        content.addSubview(canvas)
        content.addSubview(toolbar)

        let window = EditorWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.title = "SnipGo 標註"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.contentView = content
        window.delegate = self
        window.onShortcut = { [weak self] in self?.handleShortcut($0) ?? false }
        window.initialFirstResponder = canvas
        window.setFrameOrigin(CGPoint(
            x: visible.midX - window.frame.width / 2, y: visible.midY - window.frame.height / 2))

        self.window = window
        self.canvas = canvas
        self.model = model
        self.session = session
        self.onCommit = onCommit

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
    }

    /// 按關閉鈕＝放棄標註。
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        discard()
        return false
    }

    private func edit(_ change: (inout AnnotationHistory) -> Void) {
        canvas?.finishTextEditing()
        guard let model else { return }
        change(&model.history)
    }

    /// 寫入剪貼簿後才關窗，切回原 App 就能直接貼上。
    private func commit() {
        guard !isCommitting, let session, let window else { return }
        canvas?.finishTextEditing()
        guard let annotations = model?.history.items else { return }
        isCommitting = true
        let completion = onCommit
        Task {
            defer { isCommitting = false }
            do {
                try await session.apply(annotations)
                // 寫入期間視窗可能已被關閉或換成另一張。
                guard self.window === window else { return }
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

    private func close() {
        window?.orderOut(nil)
        window = nil
        canvas = nil
        model = nil
        session = nil
        onCommit = {}
    }

    private func returnFocus() {
        guard let app = previousApp, !app.isTerminated else { return }
        NSApp.yieldActivation(to: app)
        app.activate()
    }

    private func handleShortcut(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command || flags == [.command, .shift],
              let key = event.charactersIgnoringModifiers?.lowercased()
        else { return false }
        let isShifted = flags.contains(.shift)

        // 文字輸入中，編輯快捷鍵交給輸入欄位。
        if let editor = window?.firstResponder as? NSTextView {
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

private final class EditorWindow: NSWindow {
    var onShortcut: (NSEvent) -> Bool = { _ in false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onShortcut(event) || super.performKeyEquivalent(with: event)
    }
}
