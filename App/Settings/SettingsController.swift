import AppKit
import Carbon.HIToolbox
import Observation
import SnipGoCore
import SwiftUI

@Observable
final class SettingsModel {
    var recording: CaptureAction?
    var message: String?
    var conflicts: Set<CaptureAction> = []
    var isPermissionGranted = PermissionGate.isGranted
}

/// 設定視窗。快捷鍵：點選某列後按下的下一個組合即為新的快捷鍵。
final class SettingsController: NSObject, NSWindowDelegate {
    private unowned let coordinator: CaptureCoordinator
    private let model = SettingsModel()
    private var window: NSWindow?
    private var monitor: Any?

    init(coordinator: CaptureCoordinator) {
        self.coordinator = coordinator
    }

    func show() {
        AppFocus.take()
        if let window { return window.makeKeyAndOrderFront(nil) }
        let window = NSWindow(
            contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = String(localized: "設定")
        // 標題列與內容同一片底色。
        window.titlebarAppearsTransparent = true
        // 沒有 Dock 圖示，被其他視窗蓋住後找不回來。
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.contentView = NSHostingView(rootView: SettingsView(
            coordinator: coordinator, model: model,
            onRecord: { [weak self] in self?.record($0) },
            onReset: { [weak self] in self?.reset() },
            onChooseFolder: { [weak self] in
                FileSaver.chooseFolder()
                // 選檔面板關閉後系統不會把焦點交回設定視窗。
                self?.show()
            }))
        // 先依內容定尺寸再置中，否則以零尺寸置中後往下長。
        window.setContentSize(window.contentView?.fittingSize ?? .zero)
        window.center()
        window.delegate = self
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    /// 從系統設定回來時重新檢查衝突與權限。
    func windowDidBecomeKey(_ notification: Notification) {
        refreshConflicts()
        model.isPermissionGranted = PermissionGate.isGranted
    }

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
        // 操作視窗內其他控制項也結束錄製；下拉選單不會讓視窗失焦。
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
            guard event.type == .keyDown else {
                self?.stopRecording()
                return event
            }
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

private struct SettingsView: View {
    let coordinator: CaptureCoordinator
    let model: SettingsModel
    let onRecord: (CaptureAction) -> Void
    let onReset: () -> Void
    let onChooseFolder: () -> Void
    @AppStorage(FileSaver.folderKey) private var savedFolder: String?
    @AppStorage(SpeedDialController.lifetimeKey) private var dialSeconds = SpeedDialController.defaultLifetime
    @State private var language = AppLanguage.current

    var body: some View {
        Form {
            Section {
                ForEach(CaptureAction.allCases, id: \.self) { action in
                    LabeledContent(action.title) {
                        Button(model.recording == action ? String(localized: "請按下新組合…") : coordinator.shortcut(action).symbol) {
                            onRecord(action)
                        }
                        .frame(minWidth: 120, alignment: .trailing)
                    }
                    if model.conflicts.contains(action) {
                        Label("與系統快捷鍵衝突，系統會先攔截", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                if let message = model.message {
                    Label(message, systemImage: "xmark.octagon").foregroundStyle(.red)
                }
            } header: {
                Text("快捷鍵")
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
            Section("截圖") {
                LabeledContent("存檔資料夾") {
                    // 不用 HStack 時，路徑過長會讓按鈕換到下一行。
                    HStack {
                        Text(folderPath).lineLimit(1).truncationMode(.middle).help(folderPath)
                        Button("變更…", action: onChooseFolder)
                    }
                }
                // Form 會覆蓋 Picker 的樣式，改用 Menu 才能套用玻璃。
                LabeledContent("縮圖卡片停留時間") {
                    GlassMenu(Text("\(dialSeconds) 秒")) {
                        Picker("縮圖卡片停留時間", selection: $dialSeconds) {
                            ForEach(SpeedDialController.lifetimeRange, id: \.self) { Text("\($0) 秒") }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                }
            }
            Section("一般") {
                LabeledContent("語言") {
                    GlassMenu(Text(language.title)) {
                        Picker("語言", selection: $language) {
                            ForEach(AppLanguage.allCases, id: \.self) { Text($0.title) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                }
                .onChange(of: language) { AppLanguage.select(language) }
                LabeledContent("螢幕錄製權限") {
                    if model.isPermissionGranted {
                        Text("已允許")
                    } else {
                        Button("允許…") { PermissionGate.showGuide() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .scrollIndicators(.never)
        .buttonStyle(GlassCapsuleStyle())
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 讀取 savedFolder 讓變更資料夾後重新整理；未設定時用 FileSaver 的預設值。
    private var folderPath: String {
        ((savedFolder ?? FileSaver.folder.path(percentEncoded: false)) as NSString).abbreviatingWithTildeInPath
    }
}

/// 不用系統的 `.glass`：視窗非作用中時文字會變灰，看起來像停用。
private struct GlassCapsuleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // LabeledContent 會把內容設成次要色，用 .primary 仍是灰的。
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 12)
            .frame(height: 24)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
    }
}

private struct GlassMenu<Content: View>: View {
    private let title: Text
    private let content: Content

    init(_ title: Text, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Menu {
            content
        } label: {
            HStack(spacing: 6) {
                title
                Image(systemName: "chevron.up.chevron.down").imageScale(.small).accessibilityHidden(true)
            }
            // 不合併時標籤成為子元素，VoiceOver 讀不到展開的選單項目；合併後要另外補上值。
            .accessibilityElement(children: .combine)
        }
        .menuStyle(.button)
        .buttonStyle(GlassCapsuleStyle())
        .menuIndicator(.hidden)
        .accessibilityValue(title)
        .fixedSize()
    }
}
