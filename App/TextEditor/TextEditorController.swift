import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

/// 辨識文字的編輯視窗。同時只開一個，開啟時取得焦點，結束後交回原本的 App；不持有截圖。
final class TextEditorController: NSObject, NSWindowDelegate {
    private static let size = CGSize(width: 480, height: 320)

    private var window: TextEditorWindow?
    private var draft: TextDraft?
    private var isCommitting = false

    /// 若已有開著的視窗，其內容放棄。
    func show(_ text: String, clipboard: ClipboardWriter) {
        close()
        guard let screen = NSScreen.underMouse else { return }

        let draft = TextDraft(text)
        let window = TextEditorWindow(
            contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.titled, .closable, .resizable],
            backing: .buffered, defer: false)
        window.title = String(localized: "編輯辨識文字")
        // 沒有 Dock 圖示，被其他視窗蓋住後找不回來。
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.contentView = NSHostingView(rootView: TextEditorView(
            draft: draft,
            onCancel: { [weak self] in self?.cancel() },
            onCommit: { [weak self] in self?.commit(to: clipboard) }))
        window.setContentSize(Self.size)
        window.setFrameOrigin(CGPoint(
            x: (screen.visibleFrame.midX - window.frame.width / 2).rounded(),
            y: (screen.visibleFrame.midY - window.frame.height / 2).rounded()))
        window.delegate = self
        window.onCancel = { [weak self] in self?.cancel() }
        window.onEscape = { [weak self] in self?.escape() }

        self.window = window
        self.draft = draft

        AppFocus.take()
        window.makeKeyAndOrderFront(nil)
        // SwiftUI 的 @FocusState 在手動建立的視窗中沒有作用，直接指定文字欄位。
        window.contentView?.layoutSubtreeIfNeeded()
        window.makeFirstResponder(window.contentView?.firstTextView)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        cancel()
        return false
    }

    /// 寫入剪貼簿後才關閉，切回原 App 就能直接貼上。
    private func commit(to clipboard: ClipboardWriter) {
        guard !isCommitting, let window, let draft else { return }
        // 先交回焦點，讓輸入法組字中的內容寫回欄位。
        window.makeFirstResponder(nil)
        let text = draft.text
        guard !text.isEmpty else { return }
        isCommitting = true
        Task {
            defer { isCommitting = false }
            do {
                guard try await clipboard.writeText({ text }) != nil else { return }
                // 只記字數，不記內容。
                Log.app.notice("ocr edit: chars=\(text.count { !$0.isWhitespace }, privacy: .public)")
                // 寫入期間視窗可能已被關閉或換成另一份。
                guard self.window === window else { return }
                cancel()
            } catch {
                NSSound.beep()
                draft.error = error.localizedDescription
                Log.app.error("ocr edit failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 有修改時，第一次 Esc 只提醒。
    private func escape() {
        guard let draft else { return }
        if draft.text == draft.original || draft.text == draft.escapeArmed {
            cancel()
        } else {
            draft.escapeArmed = draft.text
        }
    }

    private func cancel() {
        close()
        AppFocus.giveBack()
    }

    private func close() {
        window?.delegate = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        draft = nil
    }
}

private final class TextEditorWindow: NSWindow {
    var onCancel: () -> Void = {}
    var onEscape: () -> Void = {}

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let (key, isShifted) = event.commandShortcut {
            if let editor = firstResponder as? NSTextView,
               let handled = editor.performEditingShortcut(key, isShifted: isShifted) {
                return handled
            }
            if key == "w", !isShifted {
                onCancel()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Esc 不論焦點在哪都有效；輸入法組字中交給輸入法。
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, Int(event.keyCode) == kVK_Escape,
           event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            return onEscape()
        }
        super.sendEvent(event)
    }
}

private extension NSView {
    var firstTextView: NSTextView? {
        self as? NSTextView ?? subviews.lazy.compactMap(\.firstTextView).first
    }
}

@Observable
private final class TextDraft {
    let original: String
    var text: String
    /// 按過一次 Esc 時的內容；內容沒變再按一次才放棄。
    var escapeArmed: String?
    var error: String?

    init(_ text: String) {
        original = text
        self.text = text
    }

    var message: String {
        if text == escapeArmed { return String(localized: "再按一次 Esc 放棄修改") }
        return error ?? ""
    }
}

private struct TextEditorView: View {
    @Bindable var draft: TextDraft
    let onCancel: () -> Void
    let onCommit: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            TextEditor(text: $draft.text)
                .font(.system(size: 13))
                .accessibilityLabel("辨識文字")
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 8))
            HStack(spacing: 8) {
                Text(draft.message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button("取消", action: onCancel)
                Button("複製", action: onCommit)
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.text.isEmpty)
                    .help("複製（⌘Return）")
            }
        }
        .padding(12)
        .frame(minWidth: 360, maxWidth: .infinity, minHeight: 200, maxHeight: .infinity)
    }
}
