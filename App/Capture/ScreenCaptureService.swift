import AppKit
@preconcurrency import ScreenCaptureKit
import SnipGoCore

struct DisplaySnapshot {
    let screen: NSScreen
    /// 顯示器在 CG 全域座標中的範圍（原點左上）。
    let bounds: CGRect
    let image: CGImage
    let scale: CGFloat

    /// `rect` 為 CG 全域座標。
    func crop(_ rect: CGRect) -> CGImage? {
        let local = rect.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
        let pixels = Geometry.pixelRect(
            for: local, viewSize: bounds.size,
            imageSize: CGSize(width: image.width, height: image.height))
        return image.cropping(to: pixels)
    }
}

enum CaptureError: LocalizedError {
    case displayNotFound, windowNotFound, noImage, encoding, clipboard, clipboardChanged

    var errorDescription: String? {
        switch self {
        case .displayNotFound: String(localized: "找不到螢幕")
        case .windowNotFound: String(localized: "找不到視窗")
        case .noImage: String(localized: "沒有取得影像")
        case .encoding: String(localized: "無法編碼影像")
        case .clipboard: String(localized: "無法寫入剪貼簿")
        case .clipboardChanged: String(localized: "剪貼簿已有新內容，未覆寫")
        }
    }
}

enum ScreenCaptureService {
    static func shareableContent() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }

    /// 目前畫面上可點選的視窗，由前到後。
    static func selectableWindows() -> [WindowInfo] {
        let entries = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = entries.compactMap { entry -> WindowInfo? in
            guard let id = entry[kCGWindowNumber as String] as? UInt32,
                  let boundsValue = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: boundsValue),
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  let pid = entry[kCGWindowOwnerPID as String] as? Int32
            else { return nil }
            let alpha = entry[kCGWindowAlpha as String] as? Double ?? 1
            return WindowInfo(id: id, frame: frame, layer: layer, ownerPID: pid, alpha: alpha)
        }
        return WindowHitTest.selectable(windows, excludingPID: ProcessInfo.processInfo.processIdentifier)
    }

    static func captureDisplays(
        _ screens: [NSScreen], content: SCShareableContent, excluding windowIDs: Set<CGWindowID>
    ) async throws -> [DisplaySnapshot] {
        let tasks = screens.map { screen in
            Task { try await captureDisplay(screen, content: content, excluding: windowIDs) }
        }
        var snapshots: [DisplaySnapshot] = []
        for task in tasks { snapshots.append(try await task.value) }
        return snapshots
    }

    static func captureDisplay(
        _ screen: NSScreen, content: SCShareableContent, excluding windowIDs: Set<CGWindowID>
    ) async throws -> DisplaySnapshot {
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID })
        else { throw CaptureError.displayNotFound }
        let excluded = content.windows.filter { windowIDs.contains($0.windowID) }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)
        let image = try await capture(filter)
        return DisplaySnapshot(
            screen: screen, bounds: CGDisplayBounds(display.displayID), image: image,
            scale: CGFloat(filter.pointPixelScale))
    }

    static func captureWindow(id: CGWindowID, content: SCShareableContent) async throws -> (CGImage, CGFloat) {
        guard let window = content.windows.first(where: { $0.windowID == id })
        else { throw CaptureError.windowNotFound }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return (try await capture(filter), CGFloat(filter.pointPixelScale))
    }

    private static func capture(_ filter: SCContentFilter) async throws -> CGImage {
        let scale = CGFloat(filter.pointPixelScale)
        let configuration = SCScreenshotConfiguration()
        configuration.width = Int((filter.contentRect.width * scale).rounded())
        configuration.height = Int((filter.contentRect.height * scale).rounded())
        configuration.showsCursor = false
        configuration.ignoreShadows = true
        configuration.dynamicRange = .sdr
        let output = try await SCScreenshotManager.captureScreenshot(
            contentFilter: filter, configuration: configuration)
        guard let image = output.sdrImage else { throw CaptureError.noImage }
        return image
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    static var underMouse: NSScreen? {
        screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main
    }
}
