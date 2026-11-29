import AppKit
import Carbon.HIToolbox
import Observation
import SnipGoCore
import SwiftUI

@Observable
final class ShortcutSettingsModel {
    var recording: CaptureAction?
    var message: String?
    var conflicts: Set<CaptureAction> = []
}

/// 截圖快捷鍵設定視窗。點選某列後按下的下一個組合即為新的快捷鍵。
final class ShortcutSettingsController: NSObject, NSWindowDelegate {
    private unowned let coordinator: CaptureCoordinator
    private let model = ShortcutSettingsModel()
    private var window: NSWindow?
    private var monitor: Any?

    init(coordinator: CaptureCoordinator) {
        self.coordinator = coordinator
    }

    func show() {
        AppFocus.take()
        if let window { return window.makeKeyAndOrderFront(nil) }
        let window = NSWindow(
            contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = String(localized: "快捷鍵設定")
        // 沒有 Dock 圖示，被其他視窗蓋住後找不回來。
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.contentView = NSHostingView(rootView: ShortcutSettingsView(
            coordinator: coordinator, model: model,
            onRecord: { [weak self] in self?.record($0) },
            onReset: { [weak self] in self?.reset() }))
        // 先依內容定尺寸再置中，否則以零尺寸置中後往下長。
        window.setContentSize(window.contentView?.fittingSize ?? .zero)
        window.center()
        window.delegate = self
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    /// 從系統設定回來時重新檢查衝突。
    func windowDidBecomeKey(_ notification: Notification) { refreshConflicts() }

    func windowDidResignKey(_ notification: Notification) { stopRecording() }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
        model.message = nil
        window = nil
        AppFocus.giveBack()
    }

    private func record(_ action: CaptureAction) {
        stopRecording()
        model.recording = action
        model.message = nil
        coordinator.pauseHotKeys()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
            return nil
        }
    }

    private func handle(_ event: NSEvent) {
        guard let action = model.recording else { return }
        stopRecording()
        if Int(event.keyCode) == kVK_Escape, Shortcut(event).modifiers.isEmpty { return }
        model.message = coordinator.apply(Shortcut(event), for: action)
        if model.message != nil { NSSound.beep() }
        refreshConflicts()
    }

    private func stopRecording() {
        guard model.recording != nil else { return }
        model.recording = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        coordinator.resumeHotKeys()
    }

    private func reset() {
        stopRecording()
        model.message = nil
        coordinator.resetShortcuts()
        refreshConflicts()
    }

    private func refreshConflicts() {
        model.conflicts = Set(CaptureAction.allCases.filter { coordinator.shortcut($0).conflictsWithSystem })
    }
}

private struct ShortcutSettingsView: View {
    let coordinator: CaptureCoordinator
    let model: ShortcutSettingsModel
    let onRecord: (CaptureAction) -> Void
    let onReset: () -> Void

    var body: some View {
        Form {
            Section {
                ForEach(CaptureAction.allCases, id: \.self) { action in
                    LabeledContent(action.title) {
                        Button(model.recording == action ? String(localized: "請按下新組合…") : coordinator.shortcut(action).symbol) {
                            onRecord(action)
                        }
                        .frame(minWidth: 120)
                    }
                    if model.conflicts.contains(action) {
                        Label("與系統快捷鍵衝突，系統會先攔截", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                if let message = model.message {
                    Label(message, systemImage: "xmark.octagon").foregroundStyle(.red)
                }
            } footer: {
                Text("組合需包含 ⌘ 或 ⌃；錄製中按 Esc 取消。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Text("要改用系統的截圖組合（例如 ⌘⇧3、⌘⇧4），請先到「系統設定 → 鍵盤 → 鍵盤快速鍵 → 截圖」關閉對應項目，再回來錄製。")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("打開鍵盤設定…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    Spacer()
                    Button("還原預設", action: onReset)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}
