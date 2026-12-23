import AppKit
import Observation
import SnipGoCore
import SwiftUI

@Observable
final class PermissionGuideModel {
    enum Page { case permission, granted, intro }
    var page = Page.permission
}

/// 權限導引：未授權時說明步驟並輪詢，授權後提示重新啟動；重新啟動後介紹一次快捷鍵。
final class PermissionGuideController: NSObject, NSWindowDelegate {
    /// 走過權限頁後設定，下次已授權的啟動顯示快捷鍵介紹；系統的「結束並重新打開」也接得到。
    private static let pendingIntroKey = "pendingShortcutIntro"
    /// 只供黑箱測試以啟動參數指定：已授權時也打開導引。
    private static let forceKey = "showPermissionGuide"

    private unowned let coordinator: CaptureCoordinator
    private let model = PermissionGuideModel()
    private var window: NSWindow?
    private var timer: Timer?
    private var isProbing = false

    init(coordinator: CaptureCoordinator) {
        self.coordinator = coordinator
    }

    func showAtLaunch() {
        if !PermissionGate.isGranted || UserDefaults.standard.bool(forKey: Self.forceKey) {
            show()
        } else if UserDefaults.standard.bool(forKey: Self.pendingIntroKey) {
            UserDefaults.standard.removeObject(forKey: Self.pendingIntroKey)
            open(.intro)
        }
    }

    func show() {
        UserDefaults.standard.set(true, forKey: Self.pendingIntroKey)
        open(.permission)
        // 系統設定的開關不會通知 App，只能輪詢。
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPermission() }
        }
        checkPermission()
    }

    /// `CGPreflightScreenCaptureAccess` 在同一程序內不會更新，改以 ScreenCaptureKit 實際取一次內容判斷。
    private func checkPermission() {
        guard !isProbing else { return }
        isProbing = true
        Task {
            let granted = await PermissionGate.probe()
            isProbing = false
            guard granted, timer != nil else { return }
            Log.app.notice("permission granted while guide open")
            stopTimer()
            open(.granted)
        }
    }

    private func open(_ page: PermissionGuideModel.Page) {
        model.page = page
        AppFocus.take()
        if let window { return window.makeKeyAndOrderFront(nil) }
        let window = NSWindow(
            contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = String(localized: "Snip Go 導引")
        window.titlebarAppearsTransparent = true
        // 沒有 Dock 圖示，被其他視窗蓋住後找不回來；也讓步驟說明浮在系統設定上方。
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.contentView = NSHostingView(rootView: PermissionGuideView(
            coordinator: coordinator, model: model,
            onOpenSettings: { [weak self] in self?.openSystemSettings() },
            onRelaunch: { Relaunch.now() },
            onShowSettings: { [weak self] in
                self?.window?.close()
                self?.coordinator.showSettings()
            },
            onClose: { [weak self] in self?.window?.close() }))
        window.setContentSize(window.contentView?.fittingSize ?? .zero)
        window.center()
        window.delegate = self
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    /// 移到畫面右上角，避免蓋住置中的系統設定。
    private func openSystemSettings() {
        PermissionGate.openSettings()
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        window.setFrameTopLeftPoint(NSPoint(x: visible.maxX - window.frame.width - 20, y: visible.maxY - 20))
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func windowWillClose(_ notification: Notification) {
        stopTimer()
        window = nil
        AppFocus.giveBack()
    }
}

private struct PermissionGuideView: View {
    let coordinator: CaptureCoordinator
    let model: PermissionGuideModel
    let onOpenSettings: () -> Void
    let onRelaunch: () -> Void
    let onShowSettings: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch model.page {
            case .permission: permission
            case .granted: granted
            case .intro: intro
            }
        }
        .padding(24)
        .padding(.top, 8)
        .buttonStyle(GlassCapsuleStyle())
        .frame(width: 420, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var permission: some View {
        Group {
            header("Snip Go 需要螢幕錄製權限", systemImage: "rectangle.dashed.badge.record", color: .accentColor)
            Text("截圖與錄影都要讀取螢幕畫面，請照下列步驟開啟：")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                step(1, "按下方的「打開系統設定」。")
                step(2, "在「隱私權與安全性 → 螢幕與系統音訊錄製」打開 Snip Go 的開關。")
                step(3, "清單裡沒有 Snip Go 時，按 ＋ 從「應用程式」加入。")
            }
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("等待權限開啟…").font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("稍後", action: onClose)
                Spacer()
                Button("打開系統設定", action: onOpenSettings)
            }
        }
    }

    private var granted: some View {
        Group {
            header("權限已開啟", systemImage: "checkmark.circle.fill", color: .green)
            Text("重新啟動 Snip Go 後才能開始截圖。")
                .foregroundStyle(.secondary)
            HStack {
                Button("稍後", action: onClose)
                Spacer()
                Button("重新啟動 Snip Go", action: onRelaunch)
            }
        }
    }

    private var intro: some View {
        Group {
            header("開始使用 Snip Go", systemImage: "camera.viewfinder", color: .accentColor)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                ForEach(CaptureAction.allCases, id: \.self) { action in
                    row(coordinator.shortcut(action).symbol, action.title)
                }
                row("⌃", String(localized: "框選時按住：改為錄影"))
                row("⌥", String(localized: "框選時按住：像素放大鏡"))
                row(String(localized: "空白鍵"), String(localized: "框選時按住：選取整個螢幕"))
            }
            Label("Snip Go 只出現在選單列，快捷鍵可在選單列的「設定…」修改。", systemImage: "menubar.rectangle")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("打開設定", action: onShowSettings)
                Spacer()
                Button("完成", action: onClose)
            }
        }
    }

    private func header(_ title: LocalizedStringKey, systemImage: String, color: Color) -> some View {
        Label {
            Text(title).font(.title2.bold())
        } icon: {
            Image(systemName: systemImage).foregroundStyle(color)
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "\(number)").font(.callout.monospacedDigit().bold())
                .frame(width: 22, height: 22)
                .background(.tint.opacity(0.2), in: .circle)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ keys: String, _ text: String) -> some View {
        GridRow {
            Text(keys).font(.body.monospaced().bold())
            Text(text)
        }
    }
}
