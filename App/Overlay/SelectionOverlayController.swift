import AppKit
import SnipGoCore

enum SelectionResult {
    case region(DisplaySnapshot, pixelRect: CGRect)
    case window(DisplaySnapshot, WindowInfo)
    /// `rect` 為螢幕內座標（point，原點左上）。
    case record(DisplaySnapshot, rect: CGRect, options: RecordingOptions)
    case cancelled
}

/// 每個螢幕一個面板，顯示定格影像。不啟用 App，但可成為 key 以接收 Esc。
final class SelectionOverlayController {
    private var panels: [OverlayPanel] = []
    private var completion: ((SelectionResult) -> Void)?

    func show(
        _ snapshots: [DisplaySnapshot], windows: [WindowInfo], fullScreen: Bool,
        completion: @escaping (SelectionResult) -> Void
    ) {
        self.completion = completion
        for snapshot in snapshots {
            let panel = OverlayPanel(screen: snapshot.screen)
            let background = SnapshotView(image: snapshot.image)
            let selection = SelectionView(snapshot: snapshot, windows: windows, fullScreen: fullScreen) { [weak self] in self?.finish($0) }
            background.frame = NSRect(origin: .zero, size: snapshot.screen.frame.size)
            selection.frame = background.bounds
            background.addSubview(selection)
            panel.contentView = background
            panel.orderFrontRegardless()
            panels.append(panel)
            if snapshot.screen == NSScreen.underMouse {
                panel.makeKey()
                panel.makeFirstResponder(selection)
                selection.syncCursor()
            }
        }
    }

    private func finish(_ result: SelectionResult) {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        let completion = completion
        self.completion = nil
        completion?(result)
    }
}

final class OverlayPanel: NSPanel {
    convenience init(screen: NSScreen) {
        self.init(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }

    /// 錄影設定的浮水印輸入框：App 沒有編輯選單，由視窗轉送 ⌘C、⌘V 等編輯快捷鍵。
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let (key, isShifted) = event.commandShortcut, let editor = firstResponder as? NSTextView,
           let handled = editor.performEditingShortcut(key, isShifted: isShifted) {
            return handled
        }
        return super.performKeyEquivalent(with: event)
    }

    /// 不讓系統把視窗推到選單列下方。
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class SnapshotView: NSView {
    private let image: CGImage

    init(image: CGImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.contents = image
    }
}
