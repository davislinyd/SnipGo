// SnipGo 黑箱回歸測試：以自建色塊視窗蓋住桌面 → 模擬快捷鍵與滑鼠 → 比對剪貼簿像素與檔案。
// 由 run.sh 執行；參數為輸出資料夾。
import AppKit
import ApplicationServices
import AVFoundation
import ImageIO

let outDir = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
let saveDir = outDir.appending(path: "saved 資料夾", directoryHint: .isDirectory)

guard CGPreflightPostEventAccess(), AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
    print("終端機缺少輔助使用或螢幕錄製權限"); exit(2)
}
guard let snip = NSRunningApplication.runningApplications(withBundleIdentifier: "local.snipgo.app").first else {
    print("SnipGo 未執行"); exit(2)
}
let snipPID = snip.processIdentifier
let myPID = getpid()
let screen = NSScreen.screens[0]
let W = screen.frame.width
let H = screen.frame.height
guard W >= 1470, H >= 956 else { print("主螢幕至少需要 1470×956，目前 \(Int(W))×\(Int(H))"); exit(2) }
let S = screen.backingScaleFactor

// MARK: - 測試視窗（座標一律用 CG：原點左上）

func appKit(_ r: CGRect) -> NSRect { NSRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height) }
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
let gray = color(0.5, 0.5, 0.5), red = color(1, 0, 0), green = color(0, 1, 0), blue = color(0, 0, 1)
let yellow = color(1, 1, 0), magenta = color(1, 0, 1), cyan = color(0, 1, 1), white = color(1, 1, 1)

final class PatternView: NSView {
    var blocks: [(CGRect, NSColor)] = []
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { for (r, c) in blocks { c.setFill(); r.fill() } }
}
final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }

let app = NSApplication.shared
app.setActivationPolicy(.regular)

func window(_ frame: CGRect, style: NSWindow.StyleMask, blocks: [(CGRect, NSColor)]) -> NSWindow {
    let w = KeyWindow(contentRect: appKit(frame), styleMask: style, backing: .buffered, defer: false)
    let v = PatternView(frame: NSRect(origin: .zero, size: frame.size))
    v.blocks = blocks
    w.contentView = v
    w.isReleasedWhenClosed = false
    return w
}
let visible = screen.visibleFrame
let backdrop = window(
    CGRect(x: visible.minX, y: H - visible.maxY, width: visible.width, height: visible.height),
    style: [.borderless], blocks: [(CGRect(origin: .zero, size: visible.size), gray)])
let winA = window(CGRect(x: 200, y: 200, width: 600, height: 400), style: [.borderless], blocks: [
    (CGRect(x: 0, y: 0, width: 300, height: 200), red), (CGRect(x: 300, y: 0, width: 300, height: 200), green),
    (CGRect(x: 0, y: 200, width: 300, height: 200), blue), (CGRect(x: 300, y: 200, width: 300, height: 200), yellow),
])
let winB = window(
    CGRect(x: 650, y: 450, width: 300, height: 250), style: [.borderless],
    blocks: [(CGRect(x: 0, y: 0, width: 300, height: 250), magenta)])
let titled = window(
    CGRect(x: 300, y: 700, width: 500, height: 220), style: [.titled, .resizable],
    blocks: [(CGRect(x: 0, y: 0, width: 4000, height: 3000), cyan)])
titled.collectionBehavior = [.fullScreenPrimary]
let typing = NSWindow(
    contentRect: appKit(CGRect(x: 820, y: 700, width: 340, height: 200)),
    styleMask: [.titled], backing: .buffered, defer: false)
typing.title = "SnipGo 打字測試"
typing.isReleasedWhenClosed = false
let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
typing.contentView = textView

var keyCount = 0
NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
    if e.keyCode == 124 { keyCount += 1 }
    return e
}

// MARK: - 剪貼簿保存／還原

let pb = NSPasteboard.general
let saved: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
    var d: [NSPasteboard.PasteboardType: Data] = [:]
    for t in item.types { if let v = item.data(forType: t) { d[t] = v } }
    return d
}
func restoreClipboard() {
    pb.clearContents()
    let items = saved.map { d -> NSPasteboardItem in
        let i = NSPasteboardItem()
        for (t, v) in d { i.setData(v, forType: t) }
        return i
    }
    if !items.isEmpty { pb.writeObjects(items) }
}

// MARK: - 事件與查詢

func onMain<T>(_ f: () -> T) -> T { DispatchQueue.main.sync(execute: f) }
func mainResponds() -> Bool {
    let s = DispatchSemaphore(value: 0)
    DispatchQueue.main.async { s.signal() }
    return s.wait(timeout: .now() + 1) == .success
}
func pause(_ ms: Int) { usleep(useconds_t(ms * 1000)) }
let source = CGEventSource(stateID: .hidSystemState)
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)!
        e.flags = flags
        e.post(tap: .cghidEventTap)
        pause(12)
    }
}
let cmdShift: CGEventFlags = [.maskCommand, .maskShift]
func selectionKey() { key(19, cmdShift) }
func fullScreenKey() { key(18, cmdShift) }
func escape() { key(53) }
/// 只送空白鍵的按下或放開。
func spaceKey(_ down: Bool) {
    let e = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: down)!
    e.post(tap: .cghidEventTap)
    pause(12)
}
func mouse(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton = .left, flags: CGEventFlags = []) {
    let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button)!
    e.flags = flags
    e.post(tap: .cghidEventTap)
}
func dragPointer(_ from: CGPoint, _ to: CGPoint, flags: CGEventFlags = [], button: CGMouseButton = .left) {
    let right = button == .right
    mouse(.mouseMoved, from); pause(60); mouse(right ? .rightMouseDown : .leftMouseDown, from, button, flags: flags); pause(60)
    for i in 1...8 {
        let t = CGFloat(i) / 8
        mouse(right ? .rightMouseDragged : .leftMouseDragged,
              CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t), button, flags: flags)
        pause(16)
    }
    mouse(right ? .rightMouseUp : .leftMouseUp, to, button, flags: flags); pause(150)
}
/// 模擬 trackpad 兩指往右滑 `distance` pt（帶 phase 的連續捲動）。
/// 合成事件沒有「自然捲動」反向旗標，等同傳統捲動方向：手指往右時 deltaX 為負。
func swipe(_ distance: Int) {
    let steps = 8
    for (phase, dx) in [(1, 0)] + Array(repeating: (2, distance / steps), count: steps) + [(4, 0)] {
        let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: 0,
                        wheel2: Int32(-dx), wheel3: 0)!
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase))
        e.post(tap: .cghidEventTap)
        pause(16)
    }
}
let parking = CGPoint(x: 80, y: H - 80)
func park() { mouse(.mouseMoved, parking); pause(80) }
func windowRects(pid: pid_t, layer: Int) -> [CGRect] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { e in
        guard e[kCGWindowOwnerPID as String] as? pid_t == pid, e[kCGWindowLayer as String] as? Int == layer,
              let b = e[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: b)
    }
}
var overlayUp: Bool { !windowRects(pid: snipPID, layer: 1000).isEmpty }
var dialRect: CGRect? { windowRects(pid: snipPID, layer: 3).first }
func waitFor(_ timeout: Int, _ condition: () -> Bool) -> Int? {
    let start = DispatchTime.now().uptimeNanoseconds
    while true {
        let ms = Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        if condition() { return ms }
        if ms > timeout { return nil }
        usleep(2000)
    }
}
func frontmostIsMe() -> Bool { onMain { NSWorkspace.shared.frontmostApplication?.processIdentifier == myPID } }
func openOverlay() -> Int? { selectionKey(); return waitFor(3000) { overlayUp } }
func closeOverlay() { if overlayUp { escape(); _ = waitFor(2000) { !overlayUp } } }
func drag(_ a: CGPoint, _ b: CGPoint) {
    guard overlayUp else { return }
    mouse(.mouseMoved, a); pause(60); mouse(.leftMouseDown, a); pause(40)
    for i in 1...10 {
        let t = CGFloat(i) / 10
        mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)); pause(12)
    }
    mouse(.leftMouseUp, b)
}
func click(_ p: CGPoint) { mouse(.mouseMoved, p); pause(60); mouse(.leftMouseDown, p); pause(40); mouse(.leftMouseUp, p) }
/// ⌘⇧1 後在游標處單擊，擷取游標所在螢幕。
func captureFullScreen() {
    fullScreenKey()
    guard waitFor(3000, { overlayUp }) != nil else { return }
    pause(250)
    click(onMain { CGEvent(source: nil)!.location })
}

// MARK: - 影像

struct Clip { let image: CGImage; let data: Data; let dpi: Double; let ms: Int }
func changeCount() -> Int { onMain { pb.changeCount } }
func clipboard(after count: Int, type: String = "public.png") -> Clip? {
    let t = NSPasteboard.PasteboardType(type)
    guard let ms = waitFor(3000, { onMain { pb.changeCount != count && pb.data(forType: t) != nil } }),
          let data = onMain({ pb.data(forType: t) }),
          let src = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
    return Clip(image: image, data: data, dpi: props?[kCGImagePropertyDPIWidth] as? Double ?? 0, ms: ms)
}
func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> [Int] {
    var buf = [UInt8](repeating: 0, count: 4)
    buf.withUnsafeMutableBytes { raw in
        let ctx = CGContext(
            data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if let c = img.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) {
            ctx.draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }
    return buf.map(Int.init)
}
func matches(_ p: [Int], _ c: NSColor, tolerance: Int = 12) -> Bool {
    let e = [c.redComponent, c.greenComponent, c.blueComponent].map { Int($0 * 255) }
    return zip(p, e).allSatisfy { abs($0 - $1) <= tolerance } && p[3] == 255
}
/// 區域截圖 (400,300)-(600,420) 的四象限取樣。
func quadrantsMatch(_ image: CGImage) -> (Bool, String) {
    let points = [(0.25, 0.4), (0.75, 0.4), (0.25, 0.93), (0.75, 0.93)]
    let samples = points.map { pixel(image, Int($0.0 * Double(image.width)), Int($0.1 * Double(image.height))) }
    return (zip(samples, [red, green, blue, yellow]).allSatisfy { matches($0, $1, tolerance: 16) }, "\(samples)")
}
func isBackdrop(_ p: [Int]) -> Bool {
    abs(p[0] - p[1]) <= 6 && abs(p[1] - p[2]) <= 6 && (90...135).contains(p[0])
}
func save(_ img: CGImage, _ name: String) {
    let url = outDir.appending(path: name)
    if let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
        CGImageDestinationAddImage(d, img, nil)
        CGImageDestinationFinalize(d)
    }
}

// MARK: - Speed Dial（輔助使用 API）

func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    AXUIElementCopyAttributeValue(e, name as CFString, &v)
    return v
}
func find(_ e: AXUIElement, depth: Int = 0, _ predicate: (AXUIElement) -> Bool) -> AXUIElement? {
    if predicate(e) { return e }
    guard depth < 10 else { return nil }
    for child in attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        if let found = find(child, depth: depth + 1, predicate) { return found }
    }
    return nil
}
func button(_ title: String) -> AXUIElement? {
    find(AXUIElementCreateApplication(snipPID)) { e in
        attribute(e, kAXRoleAttribute) as? String == kAXButtonRole
            && [kAXTitleAttribute, kAXDescriptionAttribute].contains { attribute(e, $0) as? String == title }
    }
}
func hasText(_ fragment: String) -> Bool {
    find(AXUIElementCreateApplication(snipPID)) { e in
        attribute(e, kAXRoleAttribute) as? String == kAXStaticTextRole
            && (attribute(e, kAXValueAttribute) as? String)?.contains(fragment) == true
    } != nil
}
func center(_ e: AXUIElement) -> CGPoint? {
    guard let p = attribute(e, kAXPositionAttribute), let s = attribute(e, kAXSizeAttribute) else { return nil }
    var point = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &point)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    return CGPoint(x: point.x + size.width / 2, y: point.y + size.height / 2)
}
/// 只點落在面板範圍內的按鈕。
@discardableResult
func press(_ title: String) -> Bool {
    guard let rect = dialRect, let b = button(title), let p = center(b), rect.contains(p) else {
        check("找到面板按鈕 \(title)", false)
        return false
    }
    click(p)
    return true
}

func elementValue(_ description: String) -> String? {
    guard let e = find(AXUIElementCreateApplication(snipPID), { attribute($0, kAXDescriptionAttribute) as? String == description })
    else { return nil }
    let values = [kAXValueDescriptionAttribute, kAXValueAttribute].compactMap { attribute(e, $0) as? String }
    return values.first { !$0.isEmpty }
}

func elementFrame(_ description: String) -> CGRect? {
    guard let e = find(AXUIElementCreateApplication(snipPID), { attribute($0, kAXDescriptionAttribute) as? String == description }),
          let p = attribute(e, kAXPositionAttribute), let s = attribute(e, kAXSizeAttribute) else { return nil }
    var point = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &point)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    return CGRect(origin: point, size: size)
}
/// 螢幕指定範圍存成 PNG。呼叫端須確認範圍內只有測試內容。
@discardableResult
func screenshot(_ area: CGRect, _ name: String) -> CGImage? {
    guard !area.isEmpty, CGRect(x: 0, y: 0, width: W, height: H).contains(area) else { return nil }
    let url = outDir.appending(path: name)
    let shot = Process()
    shot.executableURL = URL(filePath: "/usr/sbin/screencapture")
    shot.arguments = ["-x", "-R\(Int(area.minX)),\(Int(area.minY)),\(Int(area.width)),\(Int(area.height))", url.path(percentEncoded: false)]
    try? shot.run()
    shot.waitUntilExit()
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}
/// 兩張圖縮成同樣大小後，每個色版的平均差異（0–255）。
func meanDifference(_ a: CGImage, _ b: CGImage) -> Double {
    func bytes(_ image: CGImage) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: 64 * 32 * 4)
        buffer.withUnsafeMutableBytes { raw in
            let context = CGContext(
                data: raw.baseAddress, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 64 * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 32))
        }
        return buffer
    }
    return Double(zip(bytes(a), bytes(b)).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(64 * 32 * 4)
}
/// 面板應固定在可見範圍右下角、邊距 16。
func isAtBottomRight(_ r: CGRect) -> Bool {
    abs(r.maxX - (visible.maxX - 16)) <= 1 && abs(r.maxY - (H - visible.minY - 16)) <= 1
}

// MARK: - 結果

var passes = 0, failures = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    if ok { passes += 1 } else { failures += 1 }
    print("\(ok ? "PASS" : "FAIL") | \(name) | \(detail)")
}
func finish() -> Never {
    closeOverlay()
    restoreRecordingOptions()
    if editorRect != nil || textEditorRect != nil, frontmostIsSnip() { key(13, .maskCommand) }
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: saveDir.path(percentEncoded: false))
    onMain { restoreClipboard() }
    print("pass=\(passes) fail=\(failures)")
    exit(failures == 0 ? 0 : 1)
}
func bringToFront() -> Bool {
    onMain {
        for w in [backdrop, winA, winB, titled, typing] { w.orderFrontRegardless() }
        app.activate(ignoringOtherApps: true)
        typing.makeKeyAndOrderFront(nil)
        typing.makeFirstResponder(textView)
    }
    pause(500)
    if !frontmostIsMe() { click(CGPoint(x: 990, y: 800)); pause(500) }
    return frontmostIsMe()
}
/// 前景不是測試程式時中止，避免把事件送到使用者的 App。
func requireFront() {
    if !frontmostIsMe(), !bringToFront() {
        check("測試視窗取得焦點", false, "中止")
        finish()
    }
}
func rss() -> String {
    let p = Process()
    p.executableURL = URL(filePath: "/bin/ps")
    p.arguments = ["-o", "rss=", "-p", "\(snipPID)"]
    let pipe = Pipe()
    p.standardOutput = pipe
    try? p.run()
    p.waitUntilExit()
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let kb = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    return String(format: "%.1fMB", kb / 1024)
}

/// 框選 (a,b) 並等待剪貼簿與面板。
func captureRegion(_ a: CGPoint, _ b: CGPoint) -> Clip? {
    closeOverlay()
    let count = changeCount()
    guard openOverlay() != nil else { return nil }
    pause(250)
    drag(a, b)
    let clip = clipboard(after: count)
    _ = waitFor(1500) { dialRect != nil }
    pause(350)
    return clip
}
let regionStart = CGPoint(x: 400, y: 300), regionEnd = CGPoint(x: 600, y: 420)

// MARK: - 擷取

func testOverlay() {
    requireFront()
    let count = changeCount()
    let ms = openOverlay()
    check("⌘⇧2 出現 overlay", ms != nil, "\(ms ?? -1)ms")
    guard ms != nil else { finish() }
    let frames = windowRects(pid: snipPID, layer: 1000)
    check("每個螢幕都有 overlay 且主螢幕完整覆蓋", frames.count == NSScreen.screens.count && frames.contains(CGRect(origin: .zero, size: screen.frame.size)), "\(frames)")
    pause(300)
    check("overlay 顯示時前景 App 不變", frontmostIsMe())
    // 只擷取測試視窗範圍供目視檢查。
    let scene = CGRect(x: 200, y: 200, width: 600, height: 400)
    mouse(.mouseMoved, CGPoint(x: 250, y: 250)); pause(500)
    check("hover 視窗顯示尺寸", hasText("\(Int(600 * S)) × \(Int(400 * S))"))
    screenshot(scene, "overlay-hover.png")
    mouse(.mouseMoved, regionStart); pause(60); mouse(.leftMouseDown, regionStart); pause(40)
    for i in 1...10 {
        let t = CGFloat(i) / 10
        mouse(.leftMouseDragged, CGPoint(x: regionStart.x + 200 * t, y: regionStart.y + 120 * t)); pause(12)
    }
    pause(400)
    check("拖曳顯示尺寸", hasText("\(Int(200 * S)) × \(Int(120 * S))"))
    screenshot(scene, "overlay-drag.png")
    // 取消後才放開滑鼠，避免截圖。
    escape(); _ = waitFor(2000) { !overlayUp }
    mouse(.leftMouseUp, regionEnd); pause(200)
    guard openOverlay() != nil else { check("重新開啟 overlay", false); return }
    pause(300)
    selectionKey(); pause(500)
    fullScreenKey(); pause(700)
    check("框選中重按快捷鍵忽略", windowRects(pid: snipPID, layer: 1000).count == NSScreen.screens.count && changeCount() == count)
    escape()
    check("Esc 取消", waitFor(1500) { !overlayUp } != nil)
    pause(300)
    check("取消不覆蓋剪貼簿", changeCount() == count)
    if openOverlay() != nil {
        pause(200)
        let p = CGPoint(x: 1000, y: 150)
        mouse(.mouseMoved, p); mouse(.rightMouseDown, p, .right); pause(40); mouse(.rightMouseUp, p, .right)
        check("右鍵取消", waitFor(1500) { !overlayUp } != nil && changeCount() == count)
    } else { check("右鍵取消", false, "overlay 未出現") }
}

/// 只送 ⌥ 的按下或放開（系統會轉成 flagsChanged）。
func optionKey(_ down: Bool) {
    let e = CGEvent(keyboardEventSource: source, virtualKey: 58, keyDown: down)!
    e.flags = down ? .maskAlternate : []
    e.post(tap: .cghidEventTap)
    pause(12)
}
func loupeValue() -> String? {
    guard let e = find(AXUIElementCreateApplication(snipPID), { attribute($0, kAXDescriptionAttribute) as? String == "放大鏡" })
    else { return nil }
    return attribute(e, kAXValueAttribute) as? String
}

func testLoupe() {
    requireFront()
    closeOverlay()
    guard openOverlay() != nil else { check("放大鏡 overlay", false); return }
    defer { optionKey(false); closeOverlay() }
    pause(250)
    // winA 四色交點：左上紅、右上綠、左下藍、右下黃。
    let corner = CGPoint(x: 500, y: 400)
    mouse(.mouseMoved, corner); pause(300)
    check("未按 ⌥ 時沒有放大鏡", elementFrame("放大鏡") == nil)
    optionKey(true); pause(300)
    guard let frame = elementFrame("放大鏡") else { check("按住 ⌥ 顯示放大鏡", false); return }
    check("按住 ⌥ 顯示放大鏡", true, "\(frame)")
    check("放大鏡在游標右下", frame.minX == corner.x + 14 && frame.minY == corner.y + 14, "\(frame)")
    let expected = "\(Int((corner.x * S).rounded())), \(Int((corner.y * S).rounded()))"
    check("放大鏡顯示像素座標", loupeValue() == expected, "\(loupeValue() ?? "nil") 預期 \(expected)")
    if let shot = screenshot(frame, "loupe.png") {
        // 15×15 格、每格 10pt，中心格索引 7。
        func cell(_ i: Int, _ j: Int) -> [Int] { pixel(shot, Int((CGFloat(i) + 0.5) * 10 * S), Int((CGFloat(j) + 0.5) * 10 * S)) }
        let samples = [cell(6, 6), cell(7, 6), cell(6, 7), cell(7, 7), cell(0, 0), cell(14, 14)]
        let colors = [red, green, blue, yellow, red, yellow]
        check("放大鏡逐像素放大", zip(samples, colors).allSatisfy { matches($0, $1, tolerance: 16) }, "\(samples)")
    } else { check("放大鏡截圖", false) }

    let edge = CGPoint(x: W - 20, y: H - 20)
    mouse(.mouseMoved, edge, flags: .maskAlternate); pause(300)
    let flipped = elementFrame("放大鏡")
    check("靠近螢幕邊緣時翻到左上", flipped.map { $0.maxX <= edge.x - 14 && $0.maxY <= edge.y - 14 } == true, "\(flipped.map { "\($0)" } ?? "nil")")

    let count = changeCount()
    let end = regionEnd
    mouse(.mouseMoved, regionStart, flags: .maskAlternate); pause(60)
    mouse(.leftMouseDown, regionStart, flags: .maskAlternate); pause(40)
    for i in 1...10 {
        let t = CGFloat(i) / 10
        mouse(.leftMouseDragged, CGPoint(x: regionStart.x + (end.x - regionStart.x) * t, y: regionStart.y + (end.y - regionStart.y) * t), flags: .maskAlternate)
        pause(12)
    }
    pause(300)
    let dragExpected = "\(Int((end.x * S).rounded())), \(Int((end.y * S).rounded()))"
    check("拖曳中放大鏡跟著游標", loupeValue() == dragExpected, "\(loupeValue() ?? "nil") 預期 \(dragExpected)")
    check("拖曳中仍顯示尺寸", hasText("\(Int(200 * S)) × \(Int(120 * S))"))
    if let f = elementFrame("放大鏡") { screenshot(f, "loupe-drag.png") }
    optionKey(false); pause(300)
    check("放開 ⌥ 隱藏放大鏡", elementFrame("放大鏡") == nil)
    optionKey(true); pause(200)
    mouse(.leftMouseUp, end, flags: .maskAlternate)
    let clip = clipboard(after: count)
    check("⌥＋拖曳仍擷取正確範圍", clip.map { $0.image.width == Int(200 * S) && $0.image.height == Int(120 * S) } == true,
          clip.map { "\($0.image.width)x\($0.image.height)" } ?? "剪貼簿無影像")
    optionKey(false)
    _ = waitFor(1500) { dialRect != nil }
    pause(350)
}

func testRegionAndWindow() {
    for (label, a, b) in [("正向", regionStart, regionEnd), ("反向", regionEnd, regionStart)] {
        requireFront()
        guard let c = captureRegion(a, b) else { check("區域\(label)", false, "剪貼簿無影像"); continue }
        check("區域\(label) 像素尺寸", c.image.width == Int(200 * S) && c.image.height == Int(120 * S), "\(c.image.width)x\(c.image.height) 放開→可貼上 \(c.ms)ms")
        let (ok, detail) = quadrantsMatch(c.image)
        check("區域\(label) 顏色（座標與方向）", ok, detail)
        check("區域\(label) DPI", abs(c.dpi - 72 * Double(S)) < 0.5, "\(c.dpi)")
    }
    requireFront()
    var count = changeCount()
    if openOverlay() != nil {
        pause(250)
        click(CGPoint(x: 250, y: 250))
        if let c = clipboard(after: count) {
            check("被遮擋視窗 尺寸", c.image.width == Int(600 * S) && c.image.height == Int(400 * S), "\(c.image.width)x\(c.image.height)")
            check("被遮擋視窗 內容完整", matches(pixel(c.image, Int(550 * S), Int(350 * S)), yellow))
        } else { check("視窗截圖", false, "剪貼簿無影像") }
    }
    var corners: [[Int]] = []
    for _ in 1...6 {
        requireFront(); closeOverlay(); pause(300)
        count = changeCount()
        guard openOverlay() != nil else { break }
        pause(250); click(CGPoint(x: 250, y: 250))
        guard let c = clipboard(after: count) else { break }
        corners.append(pixel(c.image, 2, 2))
    }
    let clean = corners.filter { matches($0, red) }.count
    check("視窗截圖不含陰影或透明邊（連續 6 次）", clean == 6, "\(clean)/\(corners.count)")
    closeOverlay(); pause(300)
    count = changeCount()
    if openOverlay() != nil {
        pause(250); click(CGPoint(x: 700, y: 500))
        if let c = clipboard(after: count) {
            check("重疊處點選最上層視窗", c.image.width == Int(300 * S) && matches(pixel(c.image, 20, 20), magenta))
        } else { check("重疊視窗", false, "剪貼簿無影像") }
    }
    closeOverlay()
}

func testFullScreenKey() {
    requireFront()
    // 面板落在灰底上，⌘⇧1 後該處應仍是灰底（面板不入鏡）。
    guard captureRegion(CGPoint(x: 950, y: 150), CGPoint(x: 1050, y: 200)) != nil, let old = dialRect else {
        check("面板出現", false); return
    }
    park()
    let count = changeCount()
    fullScreenKey()
    check("⌘⇧1 出現 overlay 且不立即擷取", waitFor(3000) { overlayUp } != nil && changeCount() == count)
    pause(300)
    let full = "\(Int(screen.frame.width * S)) × \(Int(H * S))"
    mouse(.mouseMoved, CGPoint(x: 250, y: 250)); pause(300)
    check("⌘⇧1 hover 視窗仍顯示整面尺寸", hasText(full))
    screenshot(CGRect(x: 200, y: 200, width: 600, height: 400), "overlay-fullscreen.png")
    // 拖曳也是擷取整個螢幕。
    drag(CGPoint(x: 250, y: 250), CGPoint(x: 400, y: 350))
    guard let c = clipboard(after: count) else { check("⌘⇧1", false, "剪貼簿無影像"); return }
    check("⌘⇧1 整個螢幕像素尺寸", c.image.width == Int(screen.frame.width * S) && c.image.height == Int(H * S), "\(c.image.width)x\(c.image.height) \(c.ms)ms")
    check("⌘⇧1 內容位置正確", matches(pixel(c.image, Int(210 * S), Int(210 * S)), red))
    let samples = [0.1, 0.5, 0.9].map { pixel(c.image, Int((old.minX + old.width * $0) * S), Int(old.midY * S)) }
    check("面板不入鏡", samples.allSatisfy { matches($0, gray) }, "\(samples)")

    guard captureRegion(CGPoint(x: 950, y: 150), CGPoint(x: 1050, y: 200)) != nil, let current = dialRect else {
        check("面板出現", false); return
    }
    press("關閉")
    let next = changeCount()
    captureFullScreen()
    guard let d = clipboard(after: next) else { check("淡出中截圖", false); return }
    let faded = [0.1, 0.5, 0.9].map { pixel(d.image, Int((current.minX + current.width * $0) * S), Int(current.midY * S)) }
    check("面板淡出途中截圖不入鏡", faded.allSatisfy { matches($0, gray) }, "\(faded)")

    closeDial()
    let last = changeCount()
    fullScreenKey()
    _ = waitFor(3000) { overlayUp }
    pause(300)
    escape()
    check("⌘⇧1 Esc 取消不覆蓋剪貼簿", waitFor(1500) { !overlayUp } != nil && changeCount() == last)
}

// MARK: - Speed Dial

func testDialOutputs() {
    requireFront()
    guard let base = captureRegion(regionStart, regionEnd), let rect = dialRect else {
        check("面板出現", false); return
    }
    check("面板固定在右下角", isAtBottomRight(rect), "\(rect)")
    let titles = ["100%", "75%", "50%", "PNG", "JPG", "存檔", "裁剪", "標註", "OCR", "關閉"]
    let missing = titles.filter { button($0) == nil }
    check("面板按鈕齊全", missing.isEmpty && button("焦點測試") == nil, "缺少 \(missing)")
    check("面板顯示格式與尺寸", hasText("已複製 PNG 400 × 240"))
    func heights(_ names: [String]) -> [CGFloat] {
        names.compactMap { title in
            guard let b = button(title), let value = attribute(b, kAXSizeAttribute) else { return nil }
            var size = CGSize.zero
            AXValueGetValue(value as! AXValue, .cgSize, &size)
            return size.height
        }
    }
    let segments = heights(["100%", "75%", "50%", "PNG", "JPG"]), actions = heights(["存檔", "裁剪", "標註", "OCR"])
    check("按鈕文字未換行（同組等高）", segments.count == 5 && Set(segments).count == 1 && actions.count == 4 && Set(actions).count == 1,
          "\(segments) \(actions)")
    if let frame = elementFrame("截圖縮圖"), rect.contains(frame), let shown = screenshot(frame, "thumbnail.png") {
        let difference = meanDifference(shown, base.image)
        check("縮圖顯示本次截圖", abs(frame.width - 200) <= 1 && abs(frame.height - 120) <= 1 && difference < 10,
              "\(frame.size) 平均差異 \(String(format: "%.1f", difference))")
    } else { check("縮圖顯示本次截圖", false, "找不到縮圖") }

    func apply(_ title: String, type: String, width: Int, height: Int) -> Clip? {
        let count = changeCount()
        guard press(title) else { return nil }
        guard let c = clipboard(after: count, type: type) else {
            check("按 \(title) 更新剪貼簿", false); return nil
        }
        let (colors, detail) = quadrantsMatch(c.image)
        check("按 \(title) → \(type) \(width)x\(height)", c.image.width == width && c.image.height == height && colors && frontmostIsMe(), "\(c.image.width)x\(c.image.height) \(c.data.count)B \(c.ms)ms \(colors ? "" : detail)")
        return c
    }
    _ = apply("50%", type: "public.png", width: 200, height: 120)
    _ = apply("75%", type: "public.png", width: 300, height: 180)
    let full = apply("100%", type: "public.png", width: 400, height: 240)
    check("切回 100% 與原始輸出位元組相同", full?.data == base.data)

    _ = apply("JPG", type: "public.jpeg", width: 400, height: 240)
    check("切換格式後面板顯示新格式", waitFor(1000) { hasText("已複製 JPG 400 × 240") } != nil)
    check("JPG 時剪貼簿不含 PNG", onMain { pb.data(forType: .png) == nil }, "types=\(onMain { pb.types?.map(\.rawValue) ?? [] })")
    check("AppKit 可讀取 JPEG 剪貼簿", onMain { NSImage(pasteboard: pb) != nil })
    let pasted = onMain { () -> Bool in
        let target = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        target.isRichText = true
        target.importsGraphics = true
        target.paste(nil)
        guard let storage = target.textStorage else { return false }
        return storage.containsAttachments(in: NSRange(location: 0, length: storage.length))
    }
    check("JPEG 可貼進原生 rich text view", pasted)
    let firstHalf = apply("50%", type: "public.jpeg", width: 200, height: 120)
    _ = apply("PNG", type: "public.png", width: 200, height: 120)
    _ = apply("75%", type: "public.png", width: 300, height: 180)
    _ = apply("JPG", type: "public.jpeg", width: 300, height: 180)
    let secondHalf = apply("50%", type: "public.jpeg", width: 200, height: 120)
    check("反覆切換後位元組相同", firstHalf != nil && firstHalf?.data == secondHalf?.data)

    let before = onMain { keyCount }
    key(124); pause(200)
    check("操作面板後打字仍進原視窗", onMain { keyCount } == before + 1 && frontmostIsMe())

    // 視覺檢查：面板下方是測試視窗。
    if let r = dialRect, frontmostIsMe() { screenshot(r.insetBy(dx: -24, dy: -24).intersection(screen.frame), "dial.png") }
}

func savedFiles() -> [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: saveDir.path(percentEncoded: false)))?.sorted() ?? []
}
func testSave() {
    requireFront()
    guard captureRegion(regionStart, regionEnd) != nil, dialRect != nil else { check("面板出現", false); return }

    func saveOnce(_ label: String, ext: String) {
        let type = ext == "jpg" ? "public.jpeg" : "public.png"
        let expected = onMain { pb.data(forType: .init(type)) }
        let before = Set(savedFiles())
        guard press("存檔") else { return }
        _ = waitFor(2000) { Set(savedFiles()) != before }
        pause(100)
        let added = Set(savedFiles()).subtracting(before)
        let name = added.first ?? ""
        let pattern = "^SnipGo_\\d{4}-\\d{2}-\\d{2}_\\d{2}-\\d{2}-\\d{2}(_\\d+)?\\.\(ext)$"
        check("存檔 \(label) 檔名", added.count == 1 && name.range(of: pattern, options: .regularExpression) != nil, name)
        check("存檔 \(label) 內容與剪貼簿相同", !name.isEmpty && (try? Data(contentsOf: saveDir.appending(path: name))) == expected)
        check("存檔 \(label) 面板顯示檔名", hasText("已存檔 \(name)"))
    }
    var count = changeCount(); press("50%"); _ = clipboard(after: count)
    saveOnce("PNG 50%", ext: "png")
    count = changeCount(); press("JPG"); _ = clipboard(after: count, type: "public.jpeg")
    saveOnce("JPG 50%", ext: "jpg")

    let before = Set(savedFiles())
    press("存檔"); press("存檔")
    _ = waitFor(2000) { Set(savedFiles()).subtracting(before).count == 2 }
    let added = Set(savedFiles()).subtracting(before).sorted()
    check("連按兩次存檔不覆蓋", added.count == 2, "\(added)")

    let path = saveDir.path(percentEncoded: false)
    try? FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)
    let files = savedFiles()
    count = changeCount()
    press("存檔")
    check("存檔失敗顯示錯誤", waitFor(2000) { hasText("存檔失敗") } != nil)
    check("存檔失敗不寫檔、不動剪貼簿", savedFiles() == files && changeCount() == count)
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
}

/// 全螢幕隨機雜訊：PNG 編碼約 350ms（M5），JPG 約 50ms。機器更快時「編碼超過門檻」一項可能不成立。
func testEncodingProgress() {
    requireFront()
    let pw = Int(W * S), ph = Int(H * S)
    let noise = onMain { () -> NSWindow in
        let c = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let words = c.data!.bindMemory(to: UInt64.self, capacity: pw * ph / 2)
        var seed: UInt64 = 0x9E3779B97F4A7C15
        for i in 0..<(pw * ph / 2) { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; words[i] = seed }
        let w = KeyWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let v = NSImageView(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.imageScaling = .scaleAxesIndependently
        v.image = NSImage(cgImage: c.makeImage()!, size: screen.frame.size)
        w.contentView = v
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.orderFrontRegardless()
        return w
    }
    defer { onMain { noise.orderOut(nil) } }
    pause(300)
    park()
    let count = changeCount()
    captureFullScreen()
    guard clipboard(after: count) != nil, waitFor(1500, { dialRect != nil }) != nil else {
        check("雜訊全螢幕截圖後出現面板", false); return
    }
    func watch(_ title: String, _ done: String) -> (shown: Bool, ms: Int?) {
        guard press(title) else { return (false, nil) }
        var shown = false
        let ms = waitFor(3000) {
            if hasText("編碼中…") { shown = true }
            return hasText(done)
        }
        return (shown, ms)
    }
    let jpg = watch("JPG", "已複製 JPG")
    check("短編碼不顯示「編碼中…」", jpg.ms != nil && !jpg.shown, "\(jpg.ms ?? -1)ms")
    let png = watch("PNG", "已複製 PNG")
    check("編碼超過門檻", (png.ms ?? 0) > 250, "\(png.ms ?? -1)ms")
    check("長編碼顯示「編碼中…」，完成後換成結果", png.ms != nil && png.shown && !hasText("編碼中…"))
}

func testDialLifetime() {
    requireFront()
    // run.sh 以 DIAL_SECONDS 指定停留秒數，App 應限制在 2–10。
    let seconds = min(max(ProcessInfo.processInfo.environment["DIAL_SECONDS"].flatMap { Int($0) } ?? 6, 2), 10)
    let limit = seconds * 1000 + 900
    guard captureRegion(regionStart, regionEnd) != nil, let rect = dialRect else { check("面板出現", false); return }
    mouse(.mouseMoved, CGPoint(x: rect.midX, y: rect.maxY - 8))
    pause(limit + 1100)
    check("游標停在面板上超過 \(seconds) 秒不消失", dialRect != nil)
    park()
    let left = waitFor(limit + 2100) { dialRect == nil }
    check("移開後繼續倒數並消失", left.map { $0 > 1000 && $0 < limit } ?? false, "\(left ?? -1)ms")

    park()
    let count = changeCount()
    captureFullScreen()
    _ = clipboard(after: count)
    check("全螢幕截圖後出現面板", waitFor(1500) { dialRect != nil } != nil)
    let gone = waitFor(limit + 2100) { dialRect == nil }
    check("未操作約 \(seconds) 秒消失", gone.map { $0 > seconds * 1000 - 600 && $0 < limit } ?? false, "\(gone ?? -1)ms")

    if captureRegion(regionStart, regionEnd) != nil, dialRect != nil {
        press("關閉")
        check("關閉鈕", waitFor(1000) { dialRect == nil } != nil)
    }
    if captureRegion(regionStart, regionEnd) != nil, let r = dialRect {
        let from = CGPoint(x: r.midX, y: r.midY)
        dragPointer(from, CGPoint(x: from.x + 20, y: from.y), button: .right)
        pause(300)
        check("右鍵小幅右拖：面板彈回", dialRect.map(isAtBottomRight) ?? false, "\(dialRect.map { "\($0)" } ?? "nil")")
        dragPointer(from, CGPoint(x: from.x + 120, y: from.y), button: .right)
        check("右鍵往右拖關閉", waitFor(1000) { dialRect == nil } != nil)
        park()
    } else { check("右鍵拖曳截圖", false) }
    for (label, distance, closes) in [("兩指小幅右滑：面板彈回", 20, false), ("兩指往右滑關閉", 120, true)] {
        if captureRegion(regionStart, regionEnd) != nil, let r = dialRect {
            mouse(.mouseMoved, CGPoint(x: r.midX, y: r.midY)); pause(100)
            swipe(distance)
            if closes { check(label, waitFor(1000) { dialRect == nil } != nil) } else {
                pause(300)
                check(label, dialRect.map(isAtBottomRight) ?? false, "\(dialRect.map { "\($0)" } ?? "nil")")
                press("關閉")
                _ = waitFor(1000) { dialRect == nil }
            }
            park()
        } else { check("\(label)截圖", false) }
    }
    if captureRegion(regionStart, regionEnd) != nil, dialRect != nil {
        check("開始新截圖時面板關閉", openOverlay() != nil && waitFor(500) { dialRect == nil } != nil)
        closeOverlay()
    }
    for (label, from, to) in [("左上", CGPoint(x: 60, y: 80), CGPoint(x: 160, y: 140)),
                              ("右下", CGPoint(x: W - 110, y: H - 60), CGPoint(x: W - 15, y: H - 5))] {
        if captureRegion(from, to) != nil, let r = dialRect {
            check("框選\(label)時面板仍在右下角", isAtBottomRight(r), "\(r)")
            press("關閉")
            _ = waitFor(1000) { dialRect == nil }
        } else { check("\(label)截圖", false) }
    }
}

/// 面板顯示期間的 ⌥ 快捷鍵；面板關閉後失效。
func testDialKeys() {
    requireFront()
    guard captureRegion(regionStart, regionEnd) != nil, dialRect != nil else { check("面板出現", false); return }
    let option: CGEventFlags = .maskAlternate
    func apply(_ name: String, _ code: CGKeyCode, type: String, width: Int, height: Int) {
        let count = changeCount()
        key(code, option)
        let c = clipboard(after: count, type: type)
        check("\(name) → \(type) \(width)x\(height)", c.map { $0.image.width == width && $0.image.height == height } ?? false && frontmostIsMe(),
              c.map { "\($0.image.width)x\($0.image.height)" } ?? "剪貼簿未更新")
    }
    apply("⌥3", 20, type: "public.png", width: 200, height: 120)
    apply("⌥2", 19, type: "public.png", width: 300, height: 180)
    apply("⌥J", 38, type: "public.jpeg", width: 300, height: 180)
    apply("⌥P", 35, type: "public.png", width: 300, height: 180)
    apply("⌥1", 18, type: "public.png", width: 400, height: 240)

    let before = Set(savedFiles())
    key(1, option)
    check("⌥S 存檔", waitFor(2000) { Set(savedFiles()).count == before.count + 1 } != nil && frontmostIsMe())

    key(13, option)
    check("⌥W 關閉面板", waitFor(1000) { dialRect == nil } != nil)
    func inert(_ label: String) {
        let count = changeCount(), files = savedFiles()
        key(20, option); key(1, option); key(0, option); pause(600)
        check("\(label)後快捷鍵失效", changeCount() == count && savedFiles() == files && dialRect == nil && editorRect == nil && frontmostIsMe())
    }
    inert("⌥W 關閉")

    if captureRegion(regionStart, regionEnd) != nil, dialRect != nil {
        press("關閉")
        _ = waitFor(1000) { dialRect == nil }
        inert("關閉鈕")
    } else { check("關閉鈕截圖", false) }

    if captureRegion(regionStart, regionEnd) != nil, dialRect != nil {
        key(0, option)
        let opened = waitFor(3000) { editorRect != nil && frontmostIsSnip() } != nil
        check("⌥A 開啟標註", opened && dialRect == nil)
        if opened {
            pause(400)
            shortcut(13, .maskCommand)
            _ = waitFor(2000) { editorRect == nil && frontmostIsMe() }
            pause(400)
            inert("放棄標註")
        }
    } else { check("⌥A 截圖", false) }
}

// MARK: - OCR

final class TextView: NSView {
    var lines: [(String, CGPoint)] = []
    var fontSize: CGFloat = 16
    var isDark = false
    /// 1pt 黑白直條紋，供馬賽克檢查。
    var stripes: CGRect?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        (isDark ? NSColor(white: 0.12, alpha: 1) : .white).setFill()
        bounds.fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: isDark ? NSColor.white : .black,
        ]
        for (text, origin) in lines { text.draw(at: origin, withAttributes: attributes) }
        if let stripes {
            NSColor.black.setFill()
            for x in stride(from: stripes.minX, to: stripes.maxX, by: 2) {
                CGRect(x: x, y: stripes.minY, width: 1, height: stripes.height).fill()
            }
        }
    }
}
let textFrame = CGRect(x: 680, y: 120, width: 780, height: 560)
let textWindow = KeyWindow(contentRect: appKit(textFrame), styleMask: [.borderless], backing: .buffered, defer: false)
let ocrView = TextView(frame: NSRect(origin: .zero, size: textFrame.size))
textWindow.contentView = ocrView
textWindow.isReleasedWhenClosed = false

func show(_ lines: [(String, CGPoint)], size: CGFloat, dark: Bool = false, stripes: CGRect? = nil) {
    onMain {
        ocrView.stripes = stripes
        ocrView.lines = lines
        ocrView.fontSize = size
        ocrView.isDark = dark
        ocrView.needsDisplay = true
        textWindow.orderFrontRegardless()
        textWindow.display()
    }
    pause(400)
}
func stacked(_ texts: [String], spacing: CGFloat) -> [(String, CGPoint)] {
    texts.enumerated().map { ($0.element, CGPoint(x: 30, y: 30 + CGFloat($0.offset) * spacing)) }
}
func pasteboardText() -> String? { onMain { pb.string(forType: .string) } }
func normalized(_ text: String) -> [Character] {
    Array(text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace })
}
func editDistance(_ a: [Character], _ b: [Character]) -> Int {
    var row = Array(0...b.count)
    for (i, x) in a.enumerated() {
        var diagonal = row[0]
        row[0] = i + 1
        for (j, y) in b.enumerated() {
            let next = min(row[j + 1] + 1, row[j] + 1, diagonal + (x == y ? 0 : 1))
            diagonal = row[j + 1]
            row[j + 1] = next
        }
    }
    return row.last!
}
let textStart = CGPoint(x: 690, y: 130), textEnd = CGPoint(x: 1450, y: 400)

/// 按 OCR 並等待剪貼簿出現文字。
func recognize() -> (text: String, ms: Int)? {
    let count = changeCount()
    guard press("OCR") else { return nil }
    guard let ms = waitFor(40000, { changeCount() != count && pasteboardText() != nil }),
          let text = pasteboardText() else { return nil }
    pause(200)
    return (text, ms)
}

func testOCRAccuracy() {
    let cases: [(name: String, lines: [(String, CGPoint)], expected: [String], size: CGFloat, dark: Bool, half: Bool)] = [
        ("繁中", stacked(["繁體中文辨識測試：螢幕截圖工具", "按下快捷鍵就直接截圖，不需要再按任何按鈕"], spacing: 50),
         ["繁體中文辨識測試：螢幕截圖工具", "按下快捷鍵就直接截圖，不需要再按任何按鈕"], 18, false, false),
        ("英文", stacked(["The quick brown fox jumps over the lazy dog", "Invoice number 4821, total $1,250.00"], spacing: 40),
         ["The quick brown fox jumps over the lazy dog", "Invoice number 4821, total $1,250.00"], 15, false, false),
        ("混排", stacked(["SnipGo 版本 0.1.0 支援 OCR 與 Speed Dial", "會議時間：2026-11-27 下午 3:30（A 會議室）"], spacing: 40),
         ["SnipGo 版本 0.1.0 支援 OCR 與 Speed Dial", "會議時間：2026-11-27 下午 3:30（A 會議室）"], 15, false, false),
        ("雙欄", [("訂單編號", CGPoint(x: 30, y: 30)), ("A-2026-1127", CGPoint(x: 430, y: 30)),
                  ("付款狀態", CGPoint(x: 30, y: 80)), ("已完成", CGPoint(x: 430, y: 80))],
         ["訂單編號 A-2026-1127", "付款狀態 已完成"], 18, false, false),
        ("深色小字（先選 50%）", stacked(["深色模式下的小字 Dark mode 12pt", "設定已儲存，請重新啟動應用程式"], spacing: 30),
         ["深色模式下的小字 Dark mode 12pt", "設定已儲存，請重新啟動應用程式"], 12, true, true),
    ]
    for item in cases {
        requireFront()
        show(item.lines, size: item.size, dark: item.dark)
        guard captureRegion(textStart, textEnd) != nil, dialRect != nil else { check("OCR \(item.name)", false, "沒有截圖或面板"); continue }
        if item.half { let c = changeCount(); press("50%"); _ = clipboard(after: c) }
        guard let result = recognize() else { check("OCR \(item.name)", false, "逾時，剪貼簿沒有文字"); continue }
        let got = result.text.components(separatedBy: "\n")
        let errors = zip(got, item.expected).map { editDistance(normalized($0), normalized($1)) }.reduce(0, +)
        let total = item.expected.map { normalized($0).count }.reduce(0, +)
        check("OCR \(item.name)：列數、順序與正確率", got.count == item.expected.count && Double(errors) / Double(total) <= 0.05,
              "錯 \(errors)/\(total) 字 \(result.ms)ms")
        print("INFO | 辨識結果 | \(got)")
        let count = result.text.filter { !$0.isWhitespace }.count
        check("OCR \(item.name)：面板顯示字數、焦點不變", hasText("已複製 \(count) 字") && frontmostIsMe())
        press("關閉")
    }
    onMain { textWindow.orderOut(nil) }
}

func testOCRBehaviour() {
    requireFront()
    // 空白區域
    if captureRegion(CGPoint(x: 950, y: 210), CGPoint(x: 1150, y: 320)) != nil, dialRect != nil {
        let count = changeCount()
        press("OCR")
        check("空白影像顯示「找不到文字」", waitFor(20000) { hasText("找不到文字") } != nil)
        check("找不到文字時不覆寫剪貼簿", changeCount() == count && pasteboardText() == nil)
        press("關閉")
    } else { check("空白影像", false) }

    let many = (1...20).map { "第 \($0) 行：螢幕截圖文字辨識壓力測試 line \($0) of twenty, SnipGo" }
    let large = CGPoint(x: 1450, y: 670)

    // 辨識中改按其他按鈕：舊結果丟棄。
    show(stacked(many, spacing: 26), size: 15)
    if captureRegion(textStart, large) != nil, dialRect != nil {
        let count = changeCount()
        let started = DispatchTime.now().uptimeNanoseconds
        press("OCR"); press("50%")
        let gap = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
        pause(4000)
        check("辨識中按 50%：影像不被辨識結果覆蓋", changeCount() == count + 1 && pasteboardText() == nil,
              "寫入次數=\(changeCount() - count)，兩次點擊間隔 \(gap)ms")
    } else { check("辨識中切換", false) }

    // 辨識中使用者複製了別的東西：不覆寫。
    if captureRegion(textStart, large) != nil, dialRect != nil {
        press("OCR")
        pause(80) // 等 App 處理完點擊、開始辨識
        onMain { pb.clearContents(); pb.setString("使用者另外複製的內容", forType: .string) }
        check("辨識中剪貼簿被更新時顯示提示", waitFor(20000) { hasText("未覆寫") } != nil)
        check("辨識中剪貼簿被更新時不覆寫", pasteboardText() == "使用者另外複製的內容")
        press("關閉")
    } else { check("辨識中複製", false) }

    // 辨識完成後面板仍照常消失。
    show(stacked(["自動消失測試"], spacing: 30), size: 18)
    if captureRegion(textStart, textEnd) != nil, dialRect != nil, recognize() != nil {
        park()
        check("辨識後面板仍會消失", waitFor(9000) { dialRect == nil } != nil)
    } else { check("辨識後消失", false) }
    onMain { textWindow.orderOut(nil) }
}

/// 文字編輯視窗與面板同為 floating 層級，以寬度區分。
var textEditorRect: CGRect? { windowRects(pid: snipPID, layer: 3).first { $0.width > 340 } }
var editorValue: String? {
    find(AXUIElementCreateApplication(snipPID)) { attribute($0, kAXRoleAttribute) as? String == kAXTextAreaRole }
        .flatMap { attribute($0, kAXValueAttribute) as? String }
}
/// 只在編輯視窗在前景時送事件。
func textKey(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    if textEditorRect == nil || !frontmostIsSnip() { check("文字編輯視窗在前景", false, "中止"); finish() }
    key(code, flags); pause(250)
}
func clickInEditor(_ title: String) -> Bool {
    guard let rect = textEditorRect, let b = button(title), let p = center(b), rect.contains(p) else {
        check("找到編輯視窗按鈕 \(title)", false); return false
    }
    click(p); pause(250)
    return true
}
func closed() -> Bool { waitFor(2000) { textEditorRect == nil && frontmostIsMe() } != nil }

func testTextEditing() {
    requireFront()
    // 沒有文字就不提供編輯。
    if captureRegion(CGPoint(x: 950, y: 210), CGPoint(x: 1150, y: 320)) != nil, dialRect != nil {
        check("OCR 前沒有編輯文字鈕", button("編輯文字") == nil)
        press("OCR")
        check("找不到文字時沒有編輯文字鈕", waitFor(20000) { hasText("找不到文字") } != nil && button("編輯文字") == nil)
        press("關閉")
    } else { check("空白影像", false) }

    show(stacked(["訂單編號 A-2026-1127", "付款狀態 已完成"], spacing: 40), size: 18)
    /// 截圖 → OCR → 按「編輯文字」；回傳辨識結果。
    func open() -> String? {
        requireFront()
        guard captureRegion(textStart, textEnd) != nil, dialRect != nil, let result = recognize(),
              waitFor(1000, { button("編輯文字") != nil }) != nil else { return nil }
        guard press("編輯文字"),
              waitFor(3000, { textEditorRect != nil && frontmostIsSnip() && editorValue != nil }) != nil else { return nil }
        pause(400)
        return result.text
    }

    guard captureRegion(textStart, textEnd) != nil, dialRect != nil, let first = recognize() else { check("編輯：OCR", false); return }
    check("辨識成功出現編輯文字鈕", waitFor(1000) { button("編輯文字") != nil } != nil && dialRect?.width == 280)
    if let r = dialRect { park(); pause(200); screenshot(r.insetBy(dx: -24, dy: -24).intersection(screen.frame), "dial-edit.png") }
    var count = changeCount(); press("50%"); _ = clipboard(after: count)
    check("改縮放後仍可編輯", button("編輯文字") != nil)
    count = changeCount()
    press("編輯文字")
    guard waitFor(3000, { textEditorRect != nil && frontmostIsSnip() && editorValue != nil }) != nil else { check("開啟文字編輯視窗", false); return }
    pause(400)
    check("開啟編輯視窗時面板關閉", windowRects(pid: snipPID, layer: 3).count == 1)
    check("編輯視窗帶入辨識結果、不動剪貼簿", editorValue == first.text && changeCount() == count, editorValue?.replacingOccurrences(of: "\n", with: " / ") ?? "nil")
    if let r = textEditorRect { screenshot(r, "text-editor.png") }

    // 開啟後焦點就在文字欄位：直接 ⌘A、⌘C。
    textKey(0, .maskCommand); textKey(8, .maskCommand)
    check("⌘A、⌘C 複製欄位文字", pasteboardText() == first.text && textEditorRect != nil)
    onMain { pb.clearContents(); pb.setString("修正後的文字\n第二行", forType: .string) }
    textKey(9, .maskCommand)
    check("⌘V 取代選取文字", editorValue == "修正後的文字\n第二行", editorValue ?? "nil")
    textKey(6, .maskCommand)
    check("⌘Z 復原", editorValue == first.text, editorValue ?? "nil")
    textKey(6, [.maskCommand, .maskShift])
    check("⌘⇧Z 重做", editorValue == "修正後的文字\n第二行", editorValue ?? "nil")
    textKey(0, .maskCommand); textKey(7, .maskCommand)
    check("⌘X 剪下", editorValue == "" && pasteboardText() == "修正後的文字\n第二行", editorValue ?? "nil")
    count = changeCount()
    textKey(36, .maskCommand)
    check("文字為空時不能複製", textEditorRect != nil && changeCount() == count)
    textKey(9, .maskCommand)
    textKey(36) // 一般 Return 只換行
    check("Return 換行、不關窗", editorValue == "修正後的文字\n第二行\n" && textEditorRect != nil, editorValue ?? "nil")
    onMain { pb.clearContents(); pb.setString("其他內容", forType: .string) }
    count = changeCount()
    textKey(36, .maskCommand)
    check("⌘Return 寫入修改後文字", waitFor(2000) { changeCount() != count && pasteboardText() == "修正後的文字\n第二行\n" } != nil, pasteboardText() ?? "nil")
    check("複製後關窗、焦點交回、無面板", closed() && waitFor(500) { dialRect == nil } != nil)
    pause(200)
    let typed = onMain { keyCount }
    key(124); pause(200)
    check("完成後打字進原視窗", onMain { keyCount } == typed + 1)

    if open() != nil {
        textKey(7) // x：未選取時插入字元
        count = changeCount()
        if clickInEditor("複製") {
            check("複製鈕寫入剪貼簿", waitFor(2000) { changeCount() != count && pasteboardText()?.contains("x") == true } != nil && closed())
        }
    } else { check("開啟編輯（複製鈕）", false) }

    for label in ["Esc（無修改）", "Esc（有修改）", "⌘W", "取消鈕", "紅色關閉鈕"] {
        guard let text = open() else { check("開啟編輯（\(label)）", false); continue }
        if label != "Esc（無修改）" { textKey(7) }
        count = changeCount()
        switch label {
        case "Esc（無修改）": textKey(53)
        case "Esc（有修改）":
            textKey(53)
            check("有修改時第一次 Esc 只提醒", textEditorRect != nil && hasText("再按一次 Esc"))
            textKey(7)
            check("再修改後提示消失", !hasText("再按一次 Esc") && editorValue != text)
            textKey(53)
            check("修改後 Esc 重新提醒", textEditorRect != nil && hasText("再按一次 Esc"))
            textKey(53)
        case "⌘W": textKey(13, .maskCommand)
        case "取消鈕": _ = clickInEditor("取消")
        default:
            let close = find(AXUIElementCreateApplication(snipPID)) { attribute($0, kAXSubroleAttribute) as? String == kAXCloseButtonSubrole }
            if let p = close.flatMap(center), textEditorRect?.contains(p) == true { click(p) } else { check("找到關閉鈕", false) }
        }
        check("\(label) 放棄：關窗、還焦點、不寫剪貼簿", closed() && changeCount() == count && pasteboardText() == text)
    }

    // 編輯中截圖：視窗保留，新面板照常出現；從編輯中開標註後焦點仍交回原 App。
    if open() != nil {
        textKey(7)
        let edited = editorValue
        count = changeCount()
        captureFullScreen()
        check("編輯中可截圖且視窗保留", clipboard(after: count) != nil && waitFor(1500) { windowRects(pid: snipPID, layer: 3).count == 2 } != nil && editorValue == edited)
        pause(400)
        if let card = windowRects(pid: snipPID, layer: 3).first(where: { $0.width == 280 }), let b = button("標註"), let p = center(b), card.contains(p) {
            click(p)
            if waitFor(3000, { editorRect != nil && frontmostIsSnip() }) != nil {
                pause(400)
                shortcut(13, .maskCommand)
                check("編輯中開標註再放棄：焦點交回原 App", waitFor(2000) { editorRect == nil && frontmostIsMe() } != nil)
            } else { check("編輯中開標註", false) }
        } else { check("編輯中找到新面板", false) }
        if let r = textEditorRect {
            click(CGPoint(x: r.midX, y: r.midY)); pause(300)
            textKey(13, .maskCommand)
            check("返回後仍可關閉編輯視窗", closed())
        } else { check("編輯視窗仍在", false) }
    } else { check("開啟編輯（截圖）", false) }

    // 套用標註後舊文字失效，避免取得遮蔽前內容。
    requireFront()
    if captureRegion(textStart, textEnd) != nil, dialRect != nil, recognize() != nil,
       let canvas = openEditor(CGSize(width: 1520, height: 540)) {
        tap("馬賽克"); canvas.stroke((20, 20), (900, 200))
        count = changeCount()
        shortcut(36)
        _ = clipboard(after: count)
        check("套用標註後編輯文字鈕消失", waitFor(2000) { editorRect == nil && dialRect != nil } != nil && button("編輯文字") == nil)
        pause(300); press("關閉")
    } else { check("標註後清除辨識文字", false) }
    onMain { textWindow.orderOut(nil) }
}

// MARK: - 標註

/// 原地標註舞台（status bar 層級；以寬度排除選單列圖示）。
var editorRect: CGRect? { windowRects(pid: snipPID, layer: 25).first { $0.width > 600 } }
func frontmostIsSnip() -> Bool { onMain { NSWorkspace.shared.frontmostApplication?.processIdentifier == snipPID } }
/// 只在標註視窗在前景時送事件。
func requireEditor() {
    if editorRect == nil || !frontmostIsSnip() {
        check("標註畫面在前景", false, "中止"); finish()
    }
}
func canvasFrame() -> CGRect? { elementFrame("標註畫布") }
func tap(_ title: String) {
    requireEditor()
    guard let rect = editorRect, let b = button(title), let p = center(b), rect.contains(p) else {
        check("找到標註工具 \(title)", false); return
    }
    click(p); pause(150)
}
func shortcut(_ code: CGKeyCode, _ flags: CGEventFlags = []) { requireEditor(); key(code, flags); pause(200) }
/// 以原圖像素座標操作畫布。
struct Canvas {
    let frame: CGRect
    let pixels: CGSize
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: frame.minX + x / pixels.width * frame.width, y: frame.minY + y / pixels.height * frame.height)
    }
    func stroke(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), flags: CGEventFlags = [], button: CGMouseButton = .left) {
        requireEditor()
        let from = point(a.0, a.1), to = point(b.0, b.1)
        dragPointer(from, to, flags: flags, button: button)
    }
    func tapPixel(_ x: CGFloat, _ y: CGFloat) { requireEditor(); click(point(x, y)); pause(200) }
}
/// 按面板的「標註」並等待標註視窗取得焦點。
func openEditor(_ pixels: CGSize) -> Canvas? {
    guard press("標註"), waitFor(3000, { editorRect != nil && frontmostIsSnip() && canvasFrame() != nil }) != nil else { return nil }
    pause(400)
    return canvasFrame().map { Canvas(frame: $0, pixels: pixels) }
}
/// 把文字放進剪貼簿後貼到輸入欄位，避免受輸入法影響。
func paste(_ text: String) {
    onMain { pb.clearContents(); pb.setString(text, forType: .string) }
    shortcut(9, .maskCommand)
}
func isRedInk(_ p: [Int]) -> Bool { p[0] > 200 && p[1] < 130 && p[2] < 130 }
func isBlueInk(_ p: [Int]) -> Bool { p[2] > 200 && p[0] < 110 }
func isGreenInk(_ p: [Int]) -> Bool { p[1] > 150 && p[0] < 130 && p[2] < 150 }
func isPaper(_ p: [Int]) -> Bool { p[0] > 245 && p[1] > 245 && p[2] > 245 }
func redInk(_ image: CGImage, _ r: CGRect) -> Int {
    var n = 0
    for x in stride(from: r.minX, to: r.maxX, by: 3) {
        for y in stride(from: r.minY, to: r.maxY, by: 3) where isRedInk(pixel(image, Int(x), Int(y))) { n += 1 }
    }
    return n
}
/// 馬賽克範圍內取樣：全部應為中間色（原始只有黑與白）。
func mosaicSamples(_ image: CGImage, scale: CGFloat = 1) -> [Int] {
    var values: [Int] = []
    for i in 0..<9 {
        for j in 0..<5 {
            values.append(pixel(image, Int((60 + CGFloat(i) * 65) * scale), Int((295 + CGFloat(j) * 32) * scale))[0])
        }
    }
    return values
}

func testAnnotate() {
    requireFront()
    show([], size: 16, stripes: CGRect(x: 30, y: 150, width: 300, height: 80))
    guard let original = captureRegion(textStart, textEnd), dialRect != nil else { check("標註：截圖", false); return }
    let size = CGSize(width: 1520, height: 540)
    check("標註前原圖含黑白條紋", mosaicSamples(original.image).allSatisfy { $0 < 20 || $0 > 235 })

    let before = changeCount()
    guard let canvas = openEditor(size) else { check("開啟標註畫面", false); return }
    check("舞台覆蓋整個螢幕", editorRect == CGRect(x: 0, y: 0, width: W, height: H), "\(editorRect ?? .zero)")
    check("開啟標註時面板關閉", dialRect == nil)
    check("畫布以螢幕原尺寸顯示", abs(canvas.frame.width - 760) <= 1 && abs(canvas.frame.height - 270) <= 1, "\(canvas.frame)")
    check("畫布左右置中", abs(canvas.frame.midX - W / 2) <= 1, "\(canvas.frame)")
    let names = ["選取", "箭頭", "直線", "框線", "螢光筆", "聚光燈", "編號章", "文字", "表情", "馬賽克", "紅色", "黃色", "綠色", "藍色",
                 "實線", "虛線", "點線", "裁剪", "圖層", "復原", "重做", "放棄", "複製"]
    let places = names.compactMap { button($0).flatMap(center) }
    check("筆盒按鈕齊全且不蓋住畫布", places.count == names.count && places.allSatisfy { !canvas.frame.contains($0) }, "\(places.count)")

    tap("框線"); canvas.stroke((700, 60), (900, 200))
    tap("箭頭"); tap("藍色"); canvas.stroke((1000, 250), (1300, 250))
    tap("馬賽克"); canvas.stroke((40, 280), (640, 440))
    tap("文字"); tap("紅色")
    canvas.tapPixel(700, 320); paste("取消我"); shortcut(53)
    check("文字輸入中按 Esc 只取消文字", editorRect != nil)
    canvas.tapPixel(700, 320); paste("SnipGo標註")
    let typed = changeCount()
    shortcut(0, .maskCommand); shortcut(8, .maskCommand)
    check("文字輸入中 ⌘C 複製文字、不結束標註", editorRect != nil && changeCount() == typed + 1 && pasteboardText() == "SnipGo標註", "\(pasteboardText() ?? "nil")")
    shortcut(36)
    check("文字輸入中按 Return 只結束輸入", editorRect != nil && changeCount() == typed + 1)
    shortcut(6, .maskCommand)             // ⌘Z：移除文字
    shortcut(6, [.maskCommand, .maskShift]) // ⌘⇧Z：還原文字
    tap("框線"); tap("綠色"); canvas.stroke((1100, 420), (1300, 500))
    tap("復原")
    tap("框線"); canvas.stroke((1400, 400), (1402, 401)) // 小於拖曳門檻，不應新增
    tap("復原"); tap("重做")
    check("編輯中不更動剪貼簿", changeCount() == typed + 1 && pasteboardText() == "SnipGo標註" && changeCount() != before)

    // 預覽畫面（畫布與其周圍都是測試視窗）。
    if frontmostIsSnip() {
        screenshot(stageArea(canvas.frame), "editor.png")
        screenshot(canvas.frame, "canvas.png")
    }

    requireEditor()
    let count = changeCount()
    key(36)
    guard let out = clipboard(after: count) else { check("Return 寫入剪貼簿", false); return }
    check("Return 寫入剪貼簿（原尺寸 PNG）", out.image.width == 1520 && out.image.height == 540, "\(out.image.width)x\(out.image.height) \(out.ms)ms")
    check("框線位置與顏色", isRedInk(pixel(out.image, 700, 130)) && isRedInk(pixel(out.image, 800, 60)) && isPaper(pixel(out.image, 800, 130)))
    check("箭頭位置與顏色", isBlueInk(pixel(out.image, 1100, 250)) && isBlueInk(pixel(out.image, 1280, 254)) && isPaper(pixel(out.image, 1100, 270)))
    let samples = mosaicSamples(out.image)
    check("馬賽克使條紋不可辨", samples.allSatisfy { (60...200).contains($0) }, "min=\(samples.min()!) max=\(samples.max()!)")
    let ink = redInk(out.image, CGRect(x: 700, y: 320, width: 260, height: 40))
    check("文字畫在點擊位置", ink > 40 && redInk(out.image, CGRect(x: 700, y: 270, width: 260, height: 44)) == 0, "ink=\(ink)")
    check("復原的框線不輸出、重做後仍無多餘標註", isPaper(pixel(out.image, 1100, 460)) && isPaper(pixel(out.image, 1200, 420)))
    if let source = CGImageSourceCreateWithURL(outDir.appending(path: "canvas.png") as CFURL, nil),
       let shown = CGImageSourceCreateImageAtIndex(source, 0, nil) {
        let fx = CGFloat(shown.width) / 1520, fy = CGFloat(shown.height) / 540
        let points = [(700, 130), (800, 130), (1100, 250), (1100, 270), (200, 360), (500, 400), (40, 40)]
        let differing = points.filter { x, y in
            let a = pixel(shown, Int(CGFloat(x) * fx), Int(CGFloat(y) * fy)), b = pixel(out.image, x, y)
            return !zip(a, b).allSatisfy { abs($0 - $1) <= 24 }
        }
        check("畫面預覽與匯出一致", differing.isEmpty, "\(shown.width)x\(shown.height) 不一致 \(differing)")
    } else { check("擷取預覽畫面", false) }
    save(out.image, "annotated.png")
    check("完成後關窗、焦點還給原 App", waitFor(2000) { editorRect == nil && frontmostIsMe() } != nil)
    check("完成後面板重新出現", waitFor(1500) { dialRect != nil } != nil && hasText("已複製 PNG 1520 × 540"))
    pause(200)
    let typedBefore = onMain { keyCount }
    key(124); pause(200)
    check("完成後打字進原視窗", onMain { keyCount } == typedBefore + 1)

    var next = changeCount()
    press("50%")
    if let half = clipboard(after: next) {
        check("完成後改 50% 仍含標註", half.image.width == 760 && isRedInk(pixel(half.image, 350, 65)) && mosaicSamples(half.image, scale: 0.5).allSatisfy { (60...200).contains($0) })
        let files = Set(savedFiles())
        press("存檔")
        _ = waitFor(2000) { Set(savedFiles()) != files }
        pause(100)
        let name = Set(savedFiles()).subtracting(files).first ?? ""
        check("存檔含標註", !name.isEmpty && (try? Data(contentsOf: saveDir.appending(path: name))) == half.data, name)
    } else { check("完成後改 50%", false) }
    next = changeCount(); press("100%"); _ = clipboard(after: next)

    // 再次開啟：保留既有標註，⌘Z 移除最後一個（文字），⌘C 完成。
    guard let again = openEditor(size) else { check("再次開啟標註", false); return }
    shortcut(6, .maskCommand)
    next = changeCount()
    shortcut(8, .maskCommand)
    if let c = clipboard(after: next) {
        check("再次開啟保留標註、⌘Z 後 ⌘C 輸出", redInk(c.image, CGRect(x: 700, y: 320, width: 260, height: 40)) == 0 && isRedInk(pixel(c.image, 700, 130)) && isBlueInk(pixel(c.image, 1100, 250)))
    } else { check("⌘C 寫入剪貼簿", false) }
    _ = waitFor(2000) { editorRect == nil && dialRect != nil }
    pause(300)

    // 放棄：⌘W、放棄鈕與 Esc 都不寫剪貼簿。
    for label in ["⌘W", "放棄鈕", "Esc 分層", "Esc（無修改）"] {
        if dialRect == nil { _ = captureRegion(textStart, textEnd) }
        guard let c = openEditor(again.pixels) else { check("開啟標註（\(label)）", false); continue }
        if label == "Esc（無修改）" {
            // 面板上的工作階段可能已有標註；沒有新修改時先回到選取工具，再按一次就關閉。
        } else {
            c.stroke((100, 60), (300, 200))
        }
        let count = changeCount()
        switch label {
        case "⌘W": shortcut(13, .maskCommand)
        case "放棄鈕": tap("放棄")
        case "Esc 分層":
            shortcut(53)
            check("Esc 先回到選取工具", editorRect != nil && hasText("點選標註即可移動或修改") && !hasText("再按一次 Esc"))
            shortcut(53)
            check("有修改時再按 Esc 只提醒", editorRect != nil && hasText("再按一次 Esc"))
            shortcut(53)
        default:
            shortcut(53)
            check("無修改 Esc 先回到選取工具", editorRect != nil && hasText("點選標註即可移動或修改"))
            shortcut(53)
        }
        let closed = waitFor(2000) { editorRect == nil && frontmostIsMe() } != nil
        pause(400)
        check("\(label) 放棄標註：關閉、還焦點、不寫剪貼簿、無面板", closed && changeCount() == count && dialRect == nil)
    }

    // 暗場蓋住螢幕，標註中不接受截圖。
    if captureRegion(textStart, textEnd) != nil, openEditor(size) != nil {
        requireEditor()
        let count = changeCount()
        fullScreenKey(); pause(600)
        requireEditor()
        selectionKey(); pause(600)
        check("標註中按截圖快捷鍵不動作", changeCount() == count && !overlayUp && editorRect != nil && dialRect == nil)
        shortcut(13, .maskCommand)
        _ = waitFor(2000) { editorRect == nil }
    } else { check("標註中截圖", false) }
    onMain { textWindow.orderOut(nil) }
}

/// 有馬賽克時，OCR 必須辨識遮蔽後的影像。
func testRedaction() {
    requireFront()
    show([("公開資訊：訂單編號 A-100", CGPoint(x: 30, y: 30)), ("機密資訊：SECRET 4821 ZQXW", CGPoint(x: 30, y: 90))], size: 18)
    guard captureRegion(textStart, textEnd) != nil, dialRect != nil else { check("遮蔽：截圖", false); return }
    guard let open = recognize() else { check("遮蔽前 OCR", false); return }
    check("遮蔽前 OCR 可讀到機密行", open.text.contains("SECRET") && open.text.contains("4821"), open.text.replacingOccurrences(of: "\n", with: " / "))
    guard let canvas = openEditor(CGSize(width: 1520, height: 540)) else { check("開啟標註", false); return }
    tap("馬賽克"); canvas.stroke((20, 150), (900, 230))
    let count = changeCount()
    tap("複製")
    guard let c = clipboard(after: count) else { check("複製鈕寫入剪貼簿", false); return }
    check("複製鈕寫入剪貼簿", true)
    save(c.image, "redacted.png")
    guard waitFor(2000, { editorRect == nil && dialRect != nil }) != nil else { check("面板重新出現", false); return }
    pause(300)
    if let hidden = recognize() {
        check("遮蔽後 OCR 只讀到公開行", hidden.text.contains("公開") && !hidden.text.contains("SECRET") && !hidden.text.contains("4821") && !hidden.text.contains("ZQXW"),
              hidden.text.replacingOccurrences(of: "\n", with: " / "))
    } else { check("遮蔽後 OCR", false) }
    press("關閉")
    onMain { textWindow.orderOut(nil) }
}

/// 點滑桿的指定比例位置。
func slide(_ title: String, _ fraction: CGFloat) {
    requireEditor()
    guard let frame = elementFrame(title) else { check("找到滑桿 \(title)", false); return }
    click(CGPoint(x: frame.minX + frame.width * fraction, y: frame.midY)); pause(200)
}
func sliderValue(_ title: String) -> String {
    find(AXUIElementCreateApplication(snipPID)) { attribute($0, kAXDescriptionAttribute) as? String == title }
        .flatMap { attribute($0, kAXValueDescriptionAttribute) as? String } ?? "-"
}
func doubleClick(_ p: CGPoint) {
    requireEditor()
    click(p); pause(60)
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
        let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: .left)!
        e.flags = []
        e.setIntegerValueField(.mouseEventClickState, value: 2)
        e.post(tap: .cghidEventTap)
        pause(40)
    }
    pause(250)
}
func isHighlight(_ p: [Int]) -> Bool { p[0] > 230 && p[1] > 200 && p[2] > 80 && p[2] < 215 }
/// 文字範圍內的紅色像素外框高度。
func inkHeight(_ image: CGImage, _ r: CGRect) -> Int {
    let rows = stride(from: Int(r.minY), to: Int(r.maxY), by: 1).filter { y in
        stride(from: Int(r.minX), to: Int(r.maxX), by: 2).contains { isRedInk(pixel(image, $0, y)) }
    }
    return rows.isEmpty ? 0 : rows.last! - rows.first! + 1
}
/// 白底測試圖上開啟標註。
func openBlankEditor() -> Canvas? {
    show([], size: 16)
    guard captureRegion(textStart, textEnd) != nil, dialRect != nil else { return nil }
    return openEditor(CGSize(width: 1520, height: 540))
}
func commitEditor() -> Clip? {
    requireEditor()
    let count = changeCount()
    key(36)
    let clip = clipboard(after: count)
    _ = waitFor(2000) { editorRect == nil && dialRect != nil }
    pause(350)
    return clip
}

/// 步驟 2：線型、粗細、螢光筆、編號章、字型字級與聚光燈。
func testTools() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("新工具：開啟標註", false); return }
    tap("直線"); tap("紅色"); tap("虛線"); slide("粗細", 0.5)
    check("滑桿可調整粗細", sliderValue("粗細") == "13", sliderValue("粗細"))
    canvas.stroke((700, 60), (1400, 60))
    tap("螢光筆"); tap("黃色"); canvas.stroke((700, 140), (900, 140))
    canvas.stroke((700, 140), (700, 190))
    tap("編號章"); tap("紅色"); canvas.tapPixel(1000, 150); canvas.tapPixel(1100, 150)
    // 放下 ❌ 後仍選取著，改點 ✅ 換掉它；滑桿放大到 72pt（1228–1372），再拖右下角縮成 40pt（1228–1308）。
    tap("表情"); tap("❌"); canvas.tapPixel(1300, 300); tap("✅"); slide("大小", 0.25)
    let emojiSize = sliderValue("大小")
    canvas.stroke((1372, 372), (1308, 308))
    check("拖角落後滑桿跟著變", sliderValue("大小") == "40", "\(emojiSize) → \(sliderValue("大小"))")
    tap("文字"); tap("紅色")
    requireEditor()
    // 以字首搜尋選取系統下拉選單中的字型。
    tap("字型")
    let opened = waitFor(2000) { !windowRects(pid: snipPID, layer: 101).isEmpty } != nil
    check("字型選單開啟", opened)
    if opened {
        pause(400)
        for code: CGKeyCode in [46, 14, 45, 37, 31] { key(code); pause(40) }
        pause(300); key(36)
        _ = waitFor(2000) { windowRects(pid: snipPID, layer: 101).isEmpty }
        pause(200)
    }
    check("選到指定字型", find(AXUIElementCreateApplication(snipPID)) {
        attribute($0, kAXDescriptionAttribute) as? String == "字型" && attribute($0, kAXValueAttribute) as? String == "Menlo"
    } != nil)
    slide("字級", 0.43)
    canvas.tapPixel(700, 250); paste("Menlo 48"); shortcut(36)
    tap("聚光燈"); canvas.stroke((660, 20), (1460, 390))
    tap("選取"); pause(300)
    if frontmostIsSnip() { screenshot(canvas.frame, "tools-canvas.png") }
    guard let out = commitEditor() else { check("新工具：輸出", false); return }
    save(out.image, "tools.png")

    let row = (720..<1380).map { isRedInk(pixel(out.image, $0, 60)) }
    let runs = row.indices.filter { row[$0] && ($0 == 0 || !row[$0 - 1]) }.count
    check("虛線有間隙", runs >= 4 && row.contains(false), "段數 \(runs)")
    check("線寬生效", (720..<1380).contains { isRedInk(pixel(out.image, $0, 70)) } && !(720..<1380).contains { isRedInk(pixel(out.image, $0, 82)) })
    check("螢光筆半透明、連續兩筆都保留", isHighlight(pixel(out.image, 850, 140)) && isHighlight(pixel(out.image, 700, 180)),
          "\(pixel(out.image, 850, 140)) \(pixel(out.image, 700, 180))")
    check("編號章蓋兩個", isRedInk(pixel(out.image, 980, 150)) && isRedInk(pixel(out.image, 1080, 150)))
    // 縮小後左上角固定在 (1228, 228)、右下到 1308；原本 72pt 的範圍外緣變回紙色。
    check("表情換成 ✅ 並拖角落縮放", isGreenInk(pixel(out.image, 1242, 268)) && isGreenInk(pixel(out.image, 1268, 242))
          && isPaper(pixel(out.image, 1340, 340)) && redInk(out.image, CGRect(x: 1232, y: 232, width: 70, height: 70)) == 0,
          "\(pixel(out.image, 1242, 268)) \(pixel(out.image, 1268, 242)) \(pixel(out.image, 1340, 340))")
    let height = inkHeight(out.image, CGRect(x: 700, y: 240, width: 400, height: 135))
    check("字級放大生效", height > 55, "字高 \(height)px（預設約 30px）")
    check("聚光燈框內明亮、框外變暗", isPaper(pixel(out.image, 1300, 200)) && (90...140).contains(pixel(out.image, 300, 100)[0]),
          "框內 \(pixel(out.image, 1300, 200)[0]) 框外 \(pixel(out.image, 300, 100)[0])")
    if let source = CGImageSourceCreateWithURL(outDir.appending(path: "tools-canvas.png") as CFURL, nil),
       let shown = CGImageSourceCreateImageAtIndex(source, 0, nil) {
        let fx = CGFloat(shown.width) / 1520, fy = CGFloat(shown.height) / 540
        let points = [(980, 150), (1080, 150), (850, 140), (1300, 200), (300, 100), (1300, 450)]
        let differing = points.filter { x, y in
            let a = pixel(shown, Int(CGFloat(x) * fx), Int(CGFloat(y) * fy)), b = pixel(out.image, x, y)
            return !zip(a, b).allSatisfy { abs($0 - $1) <= 24 }
        }
        check("新工具：畫面與匯出一致", differing.isEmpty, "不一致 \(differing)")
    } else { check("新工具：擷取畫布", false) }
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

/// 步驟 3：選取、移動、掰彎、節點刪除、改樣式、刪除與復原。
func testEditing() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("編輯：開啟標註", false); return }
    // 直線 → 掰彎 → 以握把下移 → 雙擊刪節點。
    tap("直線"); tap("紅色"); slide("粗細", 0.1); tap("實線")
    canvas.stroke((700, 100), (1300, 100))
    canvas.stroke((1000, 100), (1000, 250))
    canvas.stroke((1000, 56), (1000, 256))
    if frontmostIsSnip() { screenshot(stageArea(canvas.frame), "edit-line.png") }
    guard let bent = commitEditor() else { check("編輯：掰彎輸出", false); return }
    check("掰彎：曲線通過拖到的位置", isRedInk(pixel(bent.image, 1000, 450)), "\(pixel(bent.image, 1000, 450))")
    check("握把移動整條線", isRedInk(pixel(bent.image, 700, 300)) && isRedInk(pixel(bent.image, 1300, 300)) && isPaper(pixel(bent.image, 700, 100)))

    guard let again = openEditor(canvas.pixels) else { check("編輯：再次開啟", false); return }
    tap("選取"); again.tapPixel(1000, 450)
    doubleClick(again.point(1000, 450))
    // 框線：拖角點改大小，再拖邊移動。
    tap("框線"); tap("紅色"); tap("實線"); slide("粗細", 0.1); again.stroke((700, 60), (900, 160))
    again.stroke((900, 160), (1000, 200))
    again.stroke((700, 120), (760, 150))
    // 取消選取後改色不影響框線；重新點選再改色。
    tap("直線"); tap("框線"); again.tapPixel(760, 160); tap("藍色")
    // 刪除與復原。
    tap("編號章"); tap("紅色"); again.tapPixel(1100, 440); again.tapPixel(1250, 440)
    again.tapPixel(1100, 440); shortcut(51)
    shortcut(6, .maskCommand); shortcut(6, [.maskCommand, .maskShift])
    tap("選取"); again.stroke((1250, 440), (1450, 500))
    // 雙擊文字改內容。
    tap("文字"); tap("紅色"); again.tapPixel(1180, 200); paste("AB"); shortcut(36)
    doubleClick(again.point(1200, 218))
    shortcut(0, .maskCommand); paste("XYZXYZ"); shortcut(36)
    shortcut(53)
    check("編輯：Esc 取消選取後仍開啟", editorRect != nil)
    if frontmostIsSnip() { screenshot(stageArea(again.frame), "edit-all.png") }
    guard let out = commitEditor() else { check("編輯：輸出", false); return }
    save(out.image, "edited.png")
    check("雙擊刪除節點後變回直線", isRedInk(pixel(out.image, 1000, 300)) && isPaper(pixel(out.image, 1000, 450)))
    // 原框 (700,60)-(900,160) → 拖角成 (700,60)-(1000,200) → 移動 (+60,+30)。
    check("拖角點改大小、拖邊移動、改色套用到選取項",
          isBlueInk(pixel(out.image, 760, 160)) && isBlueInk(pixel(out.image, 1060, 160)) && isBlueInk(pixel(out.image, 900, 230))
          && isPaper(pixel(out.image, 700, 80)), "\(pixel(out.image, 760, 160)) \(pixel(out.image, 900, 230))")
    check("Delete 刪除、復原後重做仍刪除", isPaper(pixel(out.image, 1080, 440)))
    check("選取工具移動編號章", isRedInk(pixel(out.image, 1430, 500)) && isPaper(pixel(out.image, 1230, 440)))
    let wide = redInk(out.image, CGRect(x: 1270, y: 200, width: 70, height: 36))
    check("雙擊修改文字內容", wide > 20, "ink=\(wide)")
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

/// 右鍵拖曳、⌘＋左鍵拖曳直接移動標註，線身不掰彎、不畫新線。
func testDragMove() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("拖曳移動：開啟標註", false); return }
    tap("直線"); tap("紅色"); slide("粗細", 0.1); tap("實線")
    canvas.stroke((700, 100), (1300, 100))
    canvas.stroke((1000, 100), (1000, 300), button: .right)
    tap("框線"); tap("紅色"); tap("實線"); slide("粗細", 0.1)
    canvas.stroke((200, 350), (400, 450))
    // 換成直線工具，⌘ 拖框內仍是移動而非畫線。
    tap("直線")
    canvas.stroke((300, 400), (500, 400), flags: .maskCommand)
    if frontmostIsSnip() { screenshot(stageArea(canvas.frame), "drag-move.png") }
    guard let out = commitEditor() else { check("拖曳移動：輸出", false); return }
    save(out.image, "drag-move.png")
    check("右鍵拖線身整條移動、不掰彎",
          isRedInk(pixel(out.image, 700, 300)) && isRedInk(pixel(out.image, 1300, 300))
          && isPaper(pixel(out.image, 1000, 100)) && isPaper(pixel(out.image, 700, 100)) && isPaper(pixel(out.image, 1000, 200)),
          "\(pixel(out.image, 1000, 100)) \(pixel(out.image, 1000, 200))")
    check("⌘ 拖框內移動框線、不畫新線",
          isRedInk(pixel(out.image, 400, 400)) && isRedInk(pixel(out.image, 600, 400))
          && isPaper(pixel(out.image, 200, 400)) && isPaper(pixel(out.image, 450, 400)),
          "\(pixel(out.image, 200, 400)) \(pixel(out.image, 450, 400))")
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

/// 移動標註對齊其他標註的邊，拖曳中顯示虛線；按住 ⌃ 暫時關閉。群組整組移動也對齊。
func testAlign() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("對齊：開啟標註", false); return }
    let ppp = canvas.pixels.width / canvas.frame.width
    // 都在 6pt 吸附距離內。
    let d = (5 * ppp).rounded(), g = (4 * ppp).rounded()
    tap("框線"); tap("紅色"); tap("實線"); slide("粗細", 0.1)
    canvas.stroke((200, 100), (400, 200))
    canvas.stroke((700, 300), (800, 400))
    canvas.stroke((900, 300), (1000, 400))
    tap("選取")
    /// A 與 B 之間（x 200、y 240…260）有沒有深色虛線。
    func guideShown() -> Bool {
        let c = canvas.point(200, 250)
        guard let shot = screenshot(CGRect(x: c.x - 4, y: c.y - 5, width: 8, height: 10), "align-guide.png") else { return false }
        return (0..<shot.height).contains { y in (0..<shot.width).contains { x in pixel(shot, x, y)[0] < 120 } }
    }
    // B 左緣拖到 A 左緣右邊 d 像素處，放開前檢查虛線，按住 ⌃ 時消失。
    requireEditor()
    let from = canvas.point(700, 350), to = canvas.point(200 + d, 350)
    mouse(.mouseMoved, from); pause(60); mouse(.leftMouseDown, from); pause(60)
    for i in 1...8 {
        let t = CGFloat(i) / 8
        mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y)); pause(16)
    }
    pause(200)
    let shown = guideShown()
    screenshot(canvas.frame, "align-drag.png")
    mouse(.leftMouseDragged, to, flags: .maskControl); pause(200)
    let hidden = !guideShown()
    mouse(.leftMouseDragged, to); pause(100)
    mouse(.leftMouseUp, to); pause(150)
    check("拖曳中顯示對齊虛線", shown)
    check("按住 ⌃ 隱藏對齊虛線", hidden)
    // C 左緣拖到 A 右緣右邊 d 像素處，全程按住 ⌃。
    requireEditor()
    let cFrom = canvas.point(900, 350), cTo = canvas.point(400 + d, 350)
    mouse(.mouseMoved, cFrom); pause(60); mouse(.leftMouseDown, cFrom); pause(60)
    for i in 1...8 {
        let t = CGFloat(i) / 8
        mouse(.leftMouseDragged, CGPoint(x: cFrom.x + (cTo.x - cFrom.x) * t, y: cFrom.y), flags: .maskControl); pause(16)
    }
    mouse(.leftMouseUp, cTo, flags: .maskControl); pause(150)
    guard let out = commitEditor() else { check("對齊：輸出", false); return }
    save(out.image, "align.png")
    let (x, y) = (Int(d), 350)
    check("移動時左緣對齊另一個框",
          isRedInk(pixel(out.image, 200, y)) && isPaper(pixel(out.image, 200 + x, y)),
          "\(pixel(out.image, 200, y)) \(pixel(out.image, 200 + x, y))")
    check("按住 ⌃ 移動不對齊",
          isPaper(pixel(out.image, 400, y)) && isRedInk(pixel(out.image, 400 + x, y)),
          "\(pixel(out.image, 400, y)) \(pixel(out.image, 400 + x, y))")
    // 再次開啟：B、C 組成群組，整組右移到 B 左緣差 g 像素對上 A 右緣。
    guard let again = openEditor(canvas.pixels) else { check("對齊：再次開啟", false); return }
    tap("選取"); again.tapPixel(200, 350)
    requireEditor()
    let p = again.point(400 + d, 350)
    mouse(.mouseMoved, p); pause(60)
    mouse(.leftMouseDown, p, flags: .maskShift); pause(40)
    mouse(.leftMouseUp, p, flags: .maskShift); pause(250)
    again.stroke((200, 350), (400 - g, 350))
    guard let grouped = commitEditor() else { check("對齊：群組輸出", false); return }
    save(grouped.image, "align-group.png")
    // 拖了 200 - g、對齊補 g：整組右移 200，C 左緣在 600 + d。
    check("群組整組移動對齊非成員",
          isRedInk(pixel(grouped.image, 400, y)) && isPaper(pixel(grouped.image, 400 - Int(g), y))
          && isRedInk(pixel(grouped.image, 600 + x, y)),
          "\(pixel(grouped.image, 400, y)) \(pixel(grouped.image, 400 - Int(g), y)) \(pixel(grouped.image, 600 + x, y))")
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

/// 按住 Shift 畫線與拖端點，角度固定在 15° 的倍數。
func testShiftSnap() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("Shift：開啟標註", false); return }
    tap("直線"); tap("紅色"); tap("實線"); slide("粗細", 0.1)
    canvas.stroke((700, 100), (1000, 120), flags: .maskShift)
    canvas.stroke((200, 100), (400, 275), flags: .maskShift)
    tap("箭頭"); tap("藍色")
    canvas.stroke((1400, 150), (1420, 450), flags: .maskShift)
    // 螢光筆：中途繞路，放開時偏約 1°，應成為一條水平直線。
    tap("螢光筆"); tap("黃色"); slide("粗細", 0.25)
    requireEditor()
    let detour = [(200, 400), (280, 450), (350, 480), (430, 450), (500, 405)].map { canvas.point(CGFloat($0.0), CGFloat($0.1)) }
    mouse(.mouseMoved, detour[0]); pause(60); mouse(.leftMouseDown, detour[0], flags: .maskShift); pause(60)
    for p in detour.dropFirst() { mouse(.leftMouseDragged, p, flags: .maskShift); pause(40) }
    mouse(.leftMouseUp, detour.last!, flags: .maskShift); pause(150)
    guard let out = commitEditor() else { check("Shift：輸出", false); return }
    save(out.image, "shift.png")
    check("直線吸附水平（約 4° → 0°）", isRedInk(pixel(out.image, 950, 100)) && isPaper(pixel(out.image, 950, 117)))
    check("直線吸附斜角（約 41° → 45°）", isRedInk(pixel(out.image, 350, 250)) && isPaper(pixel(out.image, 350, 231)))
    check("箭頭吸附垂直（約 86° → 90°）", isBlueInk(pixel(out.image, 1400, 350)) && isPaper(pixel(out.image, 1415, 350)))
    check("螢光筆吸附成水平直線（不跟著繞路）",
          isHighlight(pixel(out.image, 350, 400)) && isHighlight(pixel(out.image, 490, 400)) && isPaper(pixel(out.image, 350, 470)),
          "\(pixel(out.image, 350, 400)) \(pixel(out.image, 490, 400)) \(pixel(out.image, 350, 470))")
    guard let again = openEditor(canvas.pixels) else { check("Shift：再次開啟", false); return }
    tap("選取"); again.tapPixel(850, 100)
    again.stroke((1001, 100), (1000, 230), flags: .maskShift)
    guard let moved = commitEditor() else { check("Shift：拖端點輸出", false); return }
    save(moved.image, "shift-node.png")
    check("拖端點吸附（約 23° → 30°）", isRedInk(pixel(moved.image, 850, 187)) && isPaper(pixel(moved.image, 850, 165)))
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

/// ⇧Return 換行，Return 結束輸入。
/// ⌥S 等同 ✓：文字輸入中也直接完成並複製。
func testOptionSave() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("⌥S：開啟標註", false); return }
    tap("文字"); tap("紅色")
    canvas.tapPixel(700, 120); paste("OPTION")
    requireEditor()
    let count = changeCount()
    key(1, .maskAlternate)
    guard let out = clipboard(after: count) else { check("⌥S 寫入剪貼簿", false); return }
    check("⌥S 完成並關閉標註", waitFor(2000) { editorRect == nil && dialRect != nil } != nil)
    check("⌥S 保留輸入中的文字", redInk(out.image, CGRect(x: 700, y: 120, width: 200, height: 50)) > 20)
    pause(350)
    closeDial()
}

func testOptionKeys() {
    requireFront()
    guard openBlankEditor() != nil, let first = elementFrame("選取"), let last = elementFrame("複製") else {
        check("⌥ 快捷鍵：開啟標註", false); return
    }
    // 筆盒連同上方鍵帽出現的範圍。
    let area = first.union(last).insetBy(dx: -10, dy: -10).offsetBy(dx: 0, dy: -20)
    guard let before = screenshot(area, "option-keys-off.png") else { check("⌥ 快捷鍵：截圖", false); return }
    optionKey(true); pause(300)
    let held = screenshot(area, "option-keys.png")
    key(20, .maskAlternate); pause(200)
    check("⌥3 切換到直線", elementFrame("虛線") != nil)
    key(29, .maskAlternate); pause(200)
    check("⌥0 切換到馬賽克", elementFrame("虛線") == nil && elementFrame("粗細") == nil)
    // 回到預設的框線，放開後畫面應與按下前相同（只差閃爍星點）。
    key(21, .maskAlternate); pause(400)
    check("⌥4 切回框線", elementFrame("虛線") != nil)
    optionKey(false); pause(300)
    let after = screenshot(area, "option-keys-released.png")
    let shown = held.map { meanDifference(before, $0) } ?? 0
    let released = after.map { meanDifference(before, $0) } ?? 99
    check("按住 ⌥ 顯示鍵帽", shown > 1, "\(shown)")
    check("放開 ⌥ 鍵帽消失", released < shown / 4, "\(released) vs \(shown)")
    shortcut(13, .maskCommand)
    _ = waitFor(2000) { editorRect == nil }
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

func testMultiline() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("換行：開啟標註", false); return }
    let field = { elementFrame("標註文字") }
    tap("文字"); tap("紅色"); slide("字級", 0.15)
    canvas.tapPixel(700, 120); paste("FIRST")
    let one = field()?.height ?? 0
    shortcut(36, .maskShift)
    check("⇧Return 不結束輸入、輸入框長高", (field()?.height ?? 0) > one * 1.6, "\(one) → \(field()?.height ?? 0)")
    paste("SECOND LINE")
    if frontmostIsSnip() { screenshot(canvas.frame, "multiline-editing.png") }
    shortcut(36)
    check("Return 結束輸入、仍在標註", field() == nil && editorRect != nil)
    doubleClick(canvas.point(760, 210))
    check("雙擊第二行可修改", field() != nil)
    shortcut(53)
    guard let out = commitEditor() else { check("換行：輸出", false); return }
    save(out.image, "multiline.png")
    let upper = redInk(out.image, CGRect(x: 700, y: 125, width: 150, height: 40))
    let lower = redInk(out.image, CGRect(x: 700, y: 185, width: 150, height: 40))
    let upperTail = redInk(out.image, CGRect(x: 930, y: 125, width: 90, height: 40))
    let lowerTail = redInk(out.image, CGRect(x: 930, y: 185, width: 90, height: 40))
    check("輸出為兩行文字", upper > 20 && lower > 20 && upperTail == 0 && lowerTail > 5, "\(upper) \(lower) \(upperTail) \(lowerTail)")
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

/// 文字標註：反白部分字改色、白底、框線、對齊。
func testTextStyle() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("文字樣式：開啟標註", false); return }
    // 先畫一條粗藍線，白底蓋住它才看得出來。
    tap("直線"); tap("藍色"); tap("實線"); slide("粗細", 1.0)
    canvas.stroke((560, 140), (1450, 140))
    tap("文字"); tap("紅色"); slide("字級", 0.15); tap("靠左")
    canvas.tapPixel(700, 120); paste("AAAA BBBB")
    for _ in 0..<4 { shortcut(123, .maskShift) }
    tap("綠色")
    check("反白改色後仍在輸入", elementFrame("標註文字") != nil)
    shortcut(36)
    // 新增後即選取：白底與框線套用到它。
    tap("白色底色"); tap("文字框線")
    shortcut(53); tap("文字")
    // 第二段：關掉白底與框線、置中。
    tap("白色底色"); tap("文字框線"); tap("置中")
    canvas.tapPixel(700, 330); paste("H"); shortcut(36, .maskShift); paste("HHHHHHHHHH")
    if frontmostIsSnip() { screenshot(stageArea(canvas.frame), "text-style-editing.png") }
    shortcut(36)
    if frontmostIsSnip() { screenshot(stageArea(canvas.frame), "text-style.png") }
    // 還原文字工具預設，避免影響後續項目。
    shortcut(53); tap("文字"); tap("靠左")
    // 雙擊重新編輯再結束，局部顏色應保留。
    doubleClick(canvas.point(750, 145))
    check("雙擊第一段可修改", elementFrame("標註文字") != nil)
    shortcut(36); shortcut(53)
    guard let out = commitEditor() else { check("文字樣式：輸出", false); return }
    save(out.image, "text-style.png")

    func columns(_ r: CGRect, _ match: ([Int]) -> Bool) -> [Int] {
        stride(from: Int(r.minX), to: Int(r.maxX), by: 1).filter { x in
            stride(from: Int(r.minY), to: Int(r.maxY), by: 2).contains { match(pixel(out.image, x, $0)) }
        }
    }
    let line = CGRect(x: 700, y: 125, width: 700, height: 45)
    let green = columns(line, isGreenInk)
    let red = columns(line, isRedInk)
    // 右側的紅色框線不算。
    let redText = red.filter { $0 < (green.max() ?? 0) }
    check("反白的字改色、其餘維持原色",
          green.count > 20 && redText.count > 20 && (redText.max() ?? .max) < (green.min() ?? 0),
          "red \(red.min() ?? -1)…\(red.max() ?? -1) green \(green.min() ?? -1)…\(green.max() ?? -1)")
    check("白底蓋住後方線條", isPaper(pixel(out.image, 694, 140)) && isBlueInk(pixel(out.image, 580, 140)),
          "\(pixel(out.image, 694, 140)) \(pixel(out.image, 580, 140))")
    check("框線為文字色", !columns(CGRect(x: 670, y: 130, width: 26, height: 20), isRedInk).isEmpty)
    let first = columns(CGRect(x: 690, y: 335, width: 600, height: 40), isRedInk)
    let second = columns(CGRect(x: 690, y: 395, width: 600, height: 40), isRedInk)
    check("置中：短行在長行中間",
          (first.min() ?? 0) > (second.min() ?? .max) + 80 && (first.max() ?? .max) < (second.max() ?? 0) - 80,
          "first \(first.min() ?? -1)…\(first.max() ?? -1) second \(second.min() ?? -1)…\(second.max() ?? -1)")
    check("第二段沒有白底", !columns(CGRect(x: 640, y: 335, width: 50, height: 90), isPaper).isEmpty)
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

func rowValue(_ n: Int) -> String {
    guard let e = find(AXUIElementCreateApplication(snipPID), { attribute($0, kAXDescriptionAttribute) as? String == "圖層 \(n)" })
    else { return "-" }
    let values = [kAXValueDescriptionAttribute, kAXValueAttribute].compactMap { attribute(e, $0) as? String }
    return values.first { !$0.isEmpty } ?? "-"
}
func rows(_ count: Int) -> [String] { (1...count).map(rowValue) }
func clickElement(_ description: String) {
    requireEditor()
    guard let r = elementFrame(description) else { check("找到 \(description)", false); return }
    click(CGPoint(x: r.midX, y: r.midY)); pause(250)
}
/// 放在列的上緣、下緣是改順序；列中央是疊上去組成群組。
enum RowSpot { case above, onto, below }
func dragRow(_ from: Int, to: Int, _ spot: RowSpot) {
    requireEditor()
    guard let a = elementFrame("圖層 \(from)"), let b = elementFrame("圖層 \(to)") else {
        check("找到圖層列 \(from)→\(to)", false); return
    }
    let y = switch spot {
    case .above: b.minY + 3
    case .onto: b.midY
    case .below: b.maxY - 3
    }
    dragPointer(CGPoint(x: a.midX, y: a.midY), CGPoint(x: a.midX, y: y)); pause(250)
}

/// 圖層清單：排序、顯示、點選、刪除、收合。
func testLayers() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("圖層：開啟標註", false); return }
    check("圖層清單預設開啟且為空", hasText("尚無標註"))
    tap("直線"); tap("紅色"); tap("實線"); slide("粗細", 0.3); canvas.stroke((700, 300), (1300, 300))
    tap("框線"); tap("藍色"); tap("實線"); slide("粗細", 0.1); canvas.stroke((750, 200), (900, 400))
    tap("馬賽克"); canvas.stroke((1100, 250), (1250, 350))
    tap("編號章"); tap("紅色"); canvas.tapPixel(800, 460); canvas.tapPixel(950, 460)
    let initial = ["編號章 2", "編號章 1", "框線 1", "直線 1", "馬賽克 1"]
    check("清單由上到下、馬賽克預設在底層", rows(5) == initial, "\(rows(5))")
    tap("框線"); canvas.stroke((1000, 380), (1100, 440))
    check("同類圖層依建立順序編號", rowValue(1) == "框線 2" && rowValue(4) == "框線 1", "\(rows(6))")
    shortcut(6, .maskCommand)
    dragRow(5, to: 1, .above)
    check("拖曳列到最上層", rows(5) == ["馬賽克 1", "編號章 2", "編號章 1", "框線 1", "直線 1"], "\(rows(5))")
    shortcut(6, .maskCommand)
    check("排序可復原", rows(5) == initial, "\(rows(5))")
    shortcut(6, [.maskCommand, .maskShift])
    dragRow(2, to: 3, .below)
    check("改順序不改編號", rows(3) == ["馬賽克 1", "編號章 1", "編號章 2"], "\(rows(3))")
    clickElement("圖層 4 顯示切換")
    check("隱藏圖層", rowValue(4) == "框線 1（隱藏）", rowValue(4))
    clickElement("圖層 5"); tap("綠色")
    if let r = elementFrame("圖層 1"), let last = elementFrame("圖層 5"), frontmostIsSnip() {
        screenshot(CGRect(x: 16, y: r.minY - 50, width: 252, height: last.maxY - r.minY + 70), "layers-panel.png")
        screenshot(canvas.frame, "layers-canvas.png")
    }
    clickElement("圖層 2 刪除")
    check("從清單刪除、編號重排", rows(4) == ["馬賽克 1", "編號章 1", "框線 1（隱藏）", "直線 1"], "\(rows(4))")
    tap("圖層"); pause(200)
    check("圖層按鈕可收起清單", elementFrame("圖層 1") == nil)
    tap("圖層"); pause(200)
    check("圖層按鈕可再打開", rowValue(1) == "馬賽克 1")
    guard let out = commitEditor() else { check("圖層：輸出", false); return }
    save(out.image, "layers.png")
    check("上層馬賽克蓋住下面的線", isPaper(pixel(out.image, 1175, 300)))
    check("清單點選後改色", isGreenInk(pixel(out.image, 1050, 300)), "\(pixel(out.image, 1050, 300))")
    check("隱藏的框線不輸出", isPaper(pixel(out.image, 750, 240)), "\(pixel(out.image, 750, 240))")
    check("刪除的編號章不輸出、另一個保留", isPaper(pixel(out.image, 780, 460)) && isRedInk(pixel(out.image, 930, 460)))
    guard openEditor(canvas.pixels) != nil else { check("圖層：再次開啟", false); return }
    check("再次開啟保留順序與隱藏", rows(4) == ["馬賽克 1", "編號章 1", "框線 1（隱藏）", "直線 1"], "\(rows(4))")
    shortcut(13, .maskCommand)
    _ = waitFor(2000) { editorRect == nil }
    onMain { textWindow.orderOut(nil) }
}

/// 群組：清單拖放組成、加入、移出；畫布上整組移動；子物件可單獨改；刪子物件或整組。
func testGroups() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("群組：開啟標註", false); return }
    tap("框線"); tap("紅色"); tap("實線"); slide("粗細", 0.1)
    canvas.stroke((200, 100), (400, 200))
    canvas.stroke((600, 100), (800, 200))
    tap("直線"); tap("藍色"); tap("實線"); slide("粗細", 0.1)
    canvas.stroke((200, 300), (800, 300))
    check("群組：初始清單", rows(3) == ["直線 1", "框線 2", "框線 1"], "\(rows(3))")
    dragRow(1, to: 2, .onto)
    check("疊到另一列組成群組", rows(4) == ["群組 1", "直線 1（群組 1）", "框線 2（群組 1）", "框線 1"], "\(rows(4))")
    dragRow(4, to: 1, .onto)
    let grouped = ["群組 1", "框線 1（群組 1）", "直線 1（群組 1）", "框線 2（群組 1）"]
    check("疊到群組列加入群組", rows(4) == grouped, "\(rows(4))")
    tap("選取")
    canvas.stroke((200, 150), (200, 250))
    if frontmostIsSnip() { screenshot(canvas.frame, "groups-canvas.png") }
    clickElement("圖層 2"); tap("綠色")
    clickElement("圖層 1 顯示切換")
    check("隱藏整組", rows(4) == ["群組 1（隱藏）", "框線 1（群組 1）（隱藏）", "直線 1（群組 1）（隱藏）", "框線 2（群組 1）（隱藏）"],
          "\(rows(4))")
    clickElement("圖層 1 顯示切換")
    if let r = elementFrame("圖層 1"), let last = elementFrame("圖層 4"), frontmostIsSnip() {
        let area = CGRect(x: r.minX - 40, y: r.minY - 50, width: r.width + 80, height: last.maxY - r.minY + 70)
        screenshot(area.intersection(CGRect(x: 0, y: 0, width: W, height: H)), "groups-panel.png")
    }
    guard let out = commitEditor() else { check("群組：輸出", false); return }
    save(out.image, "groups.png")
    check("拖一個成員整組移動",
          isRedInk(pixel(out.image, 600, 250)) && isBlueInk(pixel(out.image, 500, 400))
          && isPaper(pixel(out.image, 600, 150)) && isPaper(pixel(out.image, 500, 300)),
          "\(pixel(out.image, 600, 250)) \(pixel(out.image, 500, 400)) \(pixel(out.image, 600, 150))")
    check("清單點子物件只改那一個", isGreenInk(pixel(out.image, 200, 250)) && isRedInk(pixel(out.image, 800, 250)),
          "\(pixel(out.image, 200, 250)) \(pixel(out.image, 800, 250))")
    guard openEditor(canvas.pixels) != nil else { check("群組：再次開啟", false); return }
    check("再次開啟保留群組", rows(4) == grouped, "\(rows(4))")
    dragRow(4, to: 4, .below)
    check("拖到群組外移出", rows(4) == ["群組 1", "框線 1（群組 1）", "直線 1（群組 1）", "框線 2"], "\(rows(4))")
    clickElement("圖層 2 刪除")
    check("刪子物件、剩一個時解散", rows(2) == ["直線 1", "框線 1"], "\(rows(2))")
    shortcut(6, .maskCommand)
    check("復原還原群組", rows(4) == ["群組 1", "框線 1（群組 1）", "直線 1（群組 1）", "框線 2"], "\(rows(4))")
    clickElement("圖層 1 刪除")
    check("刪除整組", rows(1) == ["框線 1"] && rowValue(2) == "-", "\(rows(2))")
    shortcut(6, .maskCommand)
    clickElement("圖層 1")
    key(51); pause(250)
    check("選取群組後 Delete 刪整組", rows(1) == ["框線 1"] && rowValue(2) == "-", "\(rows(2))")
    shortcut(13, .maskCommand)
    _ = waitFor(2000) { editorRect == nil }
    onMain { textWindow.orderOut(nil) }
}

/// 鎖定：照常輸出，可點選但拖不動、改不了、刪不掉，可在上面畫新標註；可復原；群組整組或部分鎖定。
func testLock() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("鎖定：開啟標註", false); return }
    tap("框線"); tap("紅色"); tap("實線"); slide("粗細", 0.1)
    canvas.stroke((200, 100), (400, 200))
    canvas.stroke((600, 100), (800, 200))
    clickElement("圖層 2 鎖定切換")
    check("鎖定圖層", rows(2) == ["框線 2", "框線 1（鎖定）"], "\(rows(2))")
    tap("選取")
    canvas.tapPixel(200, 150)
    check("畫布點選鎖定的圖層：顯示已鎖定、沒有樣式選項", hasText("已鎖定") && button("綠色") == nil)
    if frontmostIsSnip() { screenshot(canvas.frame, "lock-selected.png") }
    canvas.stroke((200, 150), (200, 300))
    canvas.stroke((200, 150), (200, 300), button: .right)
    canvas.stroke((200, 150), (200, 300), flags: .maskCommand)
    canvas.stroke((400, 200), (500, 300))
    key(51); pause(250)
    check("Delete 鍵刪不掉鎖定的圖層", rows(2) == ["框線 2", "框線 1（鎖定）"], "\(rows(2))")
    tap("框線"); tap("藍色")
    canvas.stroke((200, 150), (300, 250))
    check("在鎖定的圖層上畫出新框線", rows(3) == ["框線 3", "框線 2", "框線 1（鎖定）"], "\(rows(3))")
    escape(); pause(200)
    clickElement("圖層 3")
    check("清單點選鎖定的圖層顯示已鎖定", hasText("已鎖定") && button("綠色") == nil)
    clickElement("圖層 3 刪除")
    check("清單刪除鈕刪不掉鎖定的圖層", rows(3) == ["框線 3", "框線 2", "框線 1（鎖定）"], "\(rows(3))")
    clickElement("圖層 3 鎖定切換")
    check("解鎖", rowValue(3) == "框線 1", rowValue(3))
    shortcut(6, .maskCommand)
    check("復原回到鎖定", rowValue(3) == "框線 1（鎖定）", rowValue(3))
    dragRow(1, to: 2, .onto)
    check("鎖定：組成群組", rows(4) == ["群組 1", "框線 3（群組 1）", "框線 2（群組 1）", "框線 1（鎖定）"], "\(rows(4))")
    clickElement("圖層 3 鎖定切換")
    tap("選取")
    canvas.stroke((300, 200), (300, 400))
    clickElement("圖層 1 鎖定切換")
    check("鎖定整組",
          rows(4) == ["群組 1（鎖定）", "框線 3（群組 1）（鎖定）", "框線 2（群組 1）（鎖定）", "框線 1（鎖定）"], "\(rows(4))")
    canvas.stroke((300, 400), (300, 500))
    canvas.stroke((600, 150), (600, 300), button: .right)
    if let r = elementFrame("圖層 1"), let last = elementFrame("圖層 4"), frontmostIsSnip() {
        let area = CGRect(x: r.minX - 40, y: r.minY - 50, width: r.width + 80, height: last.maxY - r.minY + 70)
        screenshot(area.intersection(CGRect(x: 0, y: 0, width: W, height: H)), "lock-panel.png")
    }
    guard let out = commitEditor() else { check("鎖定：輸出", false); return }
    save(out.image, "lock.png")
    check("鎖定的圖層照常輸出，拖曳、右鍵、⌘ 拖、拖角點都不動",
          isRedInk(pixel(out.image, 200, 120)) && isPaper(pixel(out.image, 200, 290)) && isPaper(pixel(out.image, 500, 250)),
          "\(pixel(out.image, 200, 120)) \(pixel(out.image, 200, 290)) \(pixel(out.image, 500, 250))")
    check("部分鎖定的群組只移動未鎖定成員",
          isBlueInk(pixel(out.image, 300, 400)) && isPaper(pixel(out.image, 250, 250)) && isRedInk(pixel(out.image, 600, 150)),
          "\(pixel(out.image, 300, 400)) \(pixel(out.image, 250, 250)) \(pixel(out.image, 600, 150))")
    check("整組鎖定後拖不動", isPaper(pixel(out.image, 300, 500)) && isPaper(pixel(out.image, 600, 300)),
          "\(pixel(out.image, 300, 500)) \(pixel(out.image, 600, 300))")
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

/// 移動群組的各種方式：選取工具拖、畫筆工具先點再拖、右鍵拖、⌘ 拖；都不畫新標註。
func testGroupMove() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("移動群組：開啟標註", false); return }
    tap("框線"); tap("紅色"); tap("實線"); slide("粗細", 0.1)
    canvas.stroke((200, 100), (400, 200))
    canvas.stroke((600, 100), (800, 200))
    dragRow(1, to: 2, .onto)
    let grouped = ["群組 1", "框線 2（群組 1）", "框線 1（群組 1）"]
    check("移動群組：組成群組", rows(3) == grouped, "\(rows(3))")
    tap("選取")
    canvas.stroke((200, 150), (200, 200))
    tap("箭頭")
    canvas.tapPixel(200, 200)
    canvas.stroke((200, 200), (300, 200))
    escape(); pause(200)
    tap("箭頭")
    canvas.stroke((300, 200), (300, 250), button: .right)
    escape(); pause(200)
    tap("箭頭")
    canvas.stroke((300, 250), (300, 300), flags: .maskCommand)
    check("移動群組：沒有多出標註", rows(3) == grouped && rowValue(4) == "-", "\(rows(4))")
    if frontmostIsSnip() { screenshot(canvas.frame, "group-move.png") }
    // 群組已選取時再點一下成員：單獨選取，改色與拖曳只作用在它。
    canvas.tapPixel(700, 300)
    tap("綠色")
    canvas.stroke((700, 300), (700, 450))
    check("再點成員單獨選取、仍在群組", rows(3) == grouped && rowValue(4) == "-", "\(rows(4))")
    if frontmostIsSnip() { screenshot(canvas.frame, "group-member.png") }
    guard let out = commitEditor() else { check("移動群組：輸出", false); return }
    save(out.image, "group-move-out.png")
    // 共位移 (+100, +150)：框線 1 在 x 300…500、y 250…350；框線 2 單獨再下移 150，在 y 400…500。
    check("四種方式累計整組位移",
          isRedInk(pixel(out.image, 300, 300)) && isRedInk(pixel(out.image, 500, 300)),
          "\(pixel(out.image, 300, 300)) \(pixel(out.image, 500, 300))")
    check("單獨選取的成員改色、單獨移動",
          isGreenInk(pixel(out.image, 700, 450)) && isGreenInk(pixel(out.image, 900, 450))
          && isPaper(pixel(out.image, 700, 300)),
          "\(pixel(out.image, 700, 450)) \(pixel(out.image, 700, 300))")
    check("原位置與拖曳路徑沒有殘留",
          isPaper(pixel(out.image, 200, 150)) && isPaper(pixel(out.image, 600, 150))
          && isPaper(pixel(out.image, 250, 200)) && isPaper(pixel(out.image, 300, 225)),
          "\(pixel(out.image, 200, 150)) \(pixel(out.image, 250, 200))")
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

/// Shift＋點擊組成、加入、移出群組；繪圖工具下從清單選取群組後，在框內拖曳移動整組。
func testGroupShift() {
    requireFront()
    guard let canvas = openBlankEditor() else { check("Shift 群組：開啟標註", false); return }
    func shiftTap(_ x: CGFloat, _ y: CGFloat) {
        requireEditor()
        let p = canvas.point(x, y)
        mouse(.mouseMoved, p); pause(60)
        mouse(.leftMouseDown, p, flags: .maskShift); pause(40)
        mouse(.leftMouseUp, p, flags: .maskShift); pause(250)
    }
    tap("框線"); tap("紅色"); tap("實線"); slide("粗細", 0.1)
    canvas.stroke((200, 100), (400, 200))
    canvas.stroke((600, 100), (800, 200))
    canvas.stroke((1000, 100), (1200, 200))
    escape(); pause(200)
    tap("框線")
    shiftTap(200, 150); shiftTap(600, 150); shiftTap(1100, 150)
    check("Shift 連續點擊組成群組（含點框內）",
          rows(4) == ["群組 1", "框線 3（群組 1）", "框線 2（群組 1）", "框線 1（群組 1）"] && rowValue(5) == "-", "\(rows(5))")
    shiftTap(600, 150)
    check("Shift 點成員移出群組",
          rows(4) == ["框線 2", "群組 1", "框線 3（群組 1）", "框線 1（群組 1）"] && rowValue(5) == "-", "\(rows(5))")
    escape(); pause(200)
    tap("框線")
    clickElement("圖層 2")
    canvas.stroke((300, 150), (300, 350))
    check("繪圖工具下拖框內移動群組、不畫新框", rows(4) == ["框線 2", "群組 1", "框線 3（群組 1）", "框線 1（群組 1）"]
          && rowValue(5) == "-", "\(rows(5))")
    tap("直線"); tap("紅色")
    canvas.stroke((600, 150), (800, 160), flags: .maskShift)
    check("從標註上 Shift 拖曳仍畫線", rowValue(1) == "直線 1" && rowValue(6) == "-", "\(rows(6))")
    if frontmostIsSnip() { screenshot(canvas.frame, "group-shift.png") }
    guard let out = commitEditor() else { check("Shift 群組：輸出", false); return }
    save(out.image, "group-shift-out.png")
    check("群組成員整組下移、移出的不動",
          isRedInk(pixel(out.image, 200, 350)) && isRedInk(pixel(out.image, 1000, 350))
          && isPaper(pixel(out.image, 200, 150)) && isPaper(pixel(out.image, 1000, 150))
          && isRedInk(pixel(out.image, 800, 130)),
          "\(pixel(out.image, 200, 350)) \(pixel(out.image, 1000, 350)) \(pixel(out.image, 200, 150))")
    check("Shift 拖曳的線吸附水平", isRedInk(pixel(out.image, 700, 150)) && isPaper(pixel(out.image, 700, 166)),
          "\(pixel(out.image, 700, 150)) \(pixel(out.image, 700, 166))")
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

/// 畫布加上下方（或上方）筆盒的範圍，避開選單列。
func stageArea(_ canvas: CGRect) -> CGRect {
    let places = ["箭頭", "複製", "紅色"].compactMap { button($0).flatMap(center) }
    let all = places.reduce(canvas) { $0.union(CGRect(origin: $1, size: .zero).insetBy(dx: -90, dy: -90)) }
    return all.insetBy(dx: -24, dy: -24).intersection(CGRect(x: 0, y: 50, width: W, height: H - 50))
}

func testStagePlacement() {
    requireFront()
    // 靠近螢幕底部擷取：影像仍置中，筆盒固定在螢幕底部置中。
    let low = CGPoint(x: 400, y: H - 240), lowEnd = CGPoint(x: 700, y: H - 80)
    if captureRegion(low, lowEnd) != nil, let canvas = openEditor(CGSize(width: 300 * S, height: 160 * S)) {
        let done = button("複製").flatMap(center) ?? .zero
        let tools = ["箭頭", "複製"].compactMap { button($0).flatMap(center) }
        check("靠底部：影像置中、筆盒在底部置中", abs(canvas.frame.midX - W / 2) <= 1 && canvas.frame.midY < H / 2
              && done.y > H - 120 && tools.count == 2 && abs((tools[0].x + tools[1].x) / 2 - W / 2) < 80,
              "畫布 \(canvas.frame) 筆盒 \(tools)")
        shortcut(13, .maskCommand)
        _ = waitFor(2000) { editorRect == nil }
    } else { check("靠底部開啟標註", false) }

    // 視窗截圖：同樣置中。
    closeOverlay()
    let count = changeCount()
    if openOverlay() != nil {
        pause(250); click(CGPoint(x: 250, y: 250))
        if clipboard(after: count) != nil, waitFor(1500, { dialRect != nil }) != nil {
            pause(350)
            if let canvas = openEditor(CGSize(width: 600 * S, height: 400 * S)) {
                check("視窗截圖置中", abs(canvas.frame.midX - W / 2) <= 1 && abs(canvas.frame.width - 600) <= 1,
                      "\(canvas.frame)")
                shortcut(13, .maskCommand)
                _ = waitFor(2000) { editorRect == nil }
            } else { check("視窗截圖開啟標註", false) }
        } else { check("視窗截圖", false) }
    } else { check("定位：overlay", false) }
}

/// 整個螢幕的大圖：視窗需縮小放得下。影像含選單列，不存檔。
/// 子母畫面：暫存紅色截圖 → 貼到白底截圖 → 等比縮放 → 交換底圖與復原。
func testPictureInPicture() {
    requireFront()
    guard captureRegion(CGPoint(x: 220, y: 220), CGPoint(x: 320, y: 300)) != nil, dialRect != nil else {
        check("子母畫面：截第一張", false); return
    }
    key(40, .maskAlternate)
    check("⌥K 暫存", waitFor(2000) { hasText("已暫存 \(Int(100 * S)) × \(Int(80 * S))") } != nil)
    pause(300)
    guard let canvas = openBlankEditor() else { check("子母畫面：開啟標註", false); return }
    check("有暫存時可貼上", button("貼上暫存截圖").map { attribute($0, kAXEnabledAttribute) as? Bool == true } ?? false)
    shortcut(9, .maskCommand)
    check("⌘V 貼上成為圖層", rowValue(1) == "圖片 1", rowValue(1))
    // 預設在可見範圍中央、維持螢幕上的原尺寸：(660, 190)–(860, 350)。拖右下角加寬，高度依比例。
    canvas.stroke((860, 350), (960, 352))
    guard let out = commitEditor() else { check("子母畫面：輸出", false); return }
    save(out.image, "pip.png")
    check("子畫面在中央", matches(pixel(out.image, 700, 200), red) && isPaper(pixel(out.image, 650, 300)), "\(pixel(out.image, 700, 200))")
    check("拖角落等比縮放", matches(pixel(out.image, 950, 420), red) && isPaper(pixel(out.image, 970, 300)) && isPaper(pixel(out.image, 800, 440)),
          "\(pixel(out.image, 950, 420)) \(pixel(out.image, 970, 300)) \(pixel(out.image, 800, 440))")

    guard let again = openEditor(canvas.pixels) else { check("子母畫面：再次開啟", false); return }
    tap("選取"); again.tapPixel(800, 300)
    if frontmostIsSnip() { screenshot(stageArea(again.frame), "pip-editor.png") }
    tap("交換底圖")
    let swapped = canvasFrame() ?? .zero
    check("交換後畫布換成暫存圖", abs(swapped.width - 100) <= 1 && abs(swapped.height - 80) <= 1, "\(swapped)")
    shortcut(6, .maskCommand)
    let undone = canvasFrame() ?? .zero
    check("交換可復原", abs(undone.width - 760) <= 1 && rowValue(1) == "圖片 1", "\(undone)")
    shortcut(6, [.maskCommand, .maskShift])
    if let frame = canvasFrame(), frontmostIsSnip() { screenshot(stageArea(frame), "pip-swapped-stage.png") }
    guard let flipped = commitEditor() else { check("子母畫面：交換後輸出", false); return }
    save(flipped.image, "pip-swapped.png")
    check("交換後輸出為暫存圖尺寸", flipped.image.width == Int(100 * S) && flipped.image.height == Int(80 * S),
          "\(flipped.image.width)x\(flipped.image.height)")
    // 原底圖縮成子畫面，位置依原子畫面的相對位置。
    check("原底圖成為子畫面", isPaper(pixel(flipped.image, 106, 91)) && matches(pixel(flipped.image, 5, 5), red)
          && matches(pixel(flipped.image, 106, 140), red),
          "\(pixel(flipped.image, 106, 91)) \(pixel(flipped.image, 106, 140))")
    onMain { textWindow.orderOut(nil) }
}

/// 裁剪：Speed Dial ⌥C 快速裁剪（比例＋直接複製）、50% 縮放、非破壞性重設、標註內裁剪＋復原重做、裁剪後 OCR。
func testCrop() {
    requireFront()
    show([("TOPLEFT", CGPoint(x: 40, y: 40)), ("BOTTOMRIGHT", CGPoint(x: 500, y: 180))], size: 22)
    guard let base = captureRegion(textStart, textEnd), dialRect != nil else { check("裁剪：截圖", false); return }
    let fullW = base.image.width, fullH = base.image.height

    // 1. Speed Dial 按 ⌥C 進入快速裁剪 → 選 1:1 → Return 直接複製並回 Speed Dial。
    key(8, .maskAlternate)
    let opened = waitFor(3000) { editorRect != nil && frontmostIsSnip() && button("1:1") != nil } != nil
    check("Speed Dial ⌥C 進入裁剪模式", opened && dialRect == nil)
    if opened {
        pause(400)
        tap("1:1")
        let cropSize = elementValue("裁剪尺寸")
        check("1:1 比例更新裁剪尺寸", cropSize == "\(fullH) × \(fullH)", cropSize ?? "nil")
        if let frame = canvasFrame(), frontmostIsSnip() { screenshot(stageArea(frame), "crop-mode.png") }
        let count = changeCount()
        shortcut(36) // Return：快速裁剪直接複製關閉
        let out = clipboard(after: count)
        let back = waitFor(2000) { editorRect == nil && dialRect != nil && frontmostIsMe() } != nil
        check("快速裁剪 Return 直接複製並回到 Speed Dial",
              back && out?.image.width == fullH && out?.image.height == fullH,
              out.map { "\($0.image.width)x\($0.image.height)" } ?? "nil")

        // 2. 裁剪後 50% 縮放依裁剪尺寸計算。
        let halfCount = changeCount()
        if press("50%"), let half = clipboard(after: halfCount) {
            check("裁剪後 50% 縮放尺寸正確",
                  half.image.width == Int((Double(fullH) * 0.5).rounded()) && half.image.height == Int((Double(fullH) * 0.5).rounded()),
                  "\(half.image.width)x\(half.image.height)")
        } else { check("裁剪後 50% 縮放", false) }
        let resetScaleCount = changeCount()
        if press("100%") { _ = clipboard(after: resetScaleCount) }

        // 3. 再次 ⌥C 進入裁剪 → 按「重設」非破壞性還原為完整尺寸。
        key(8, .maskAlternate)
        if waitFor(3000, { editorRect != nil && frontmostIsSnip() && button("重設") != nil }) != nil {
            pause(400)
            tap("重設")
            let restoredSize = elementValue("裁剪尺寸")
            check("重設還原完整尺寸", restoredSize == "\(fullW) × \(fullH)", restoredSize ?? "nil")
            let restoreCount = changeCount()
            shortcut(36)
            let restored = clipboard(after: restoreCount)
            _ = waitFor(2000) { editorRect == nil && dialRect != nil }
            check("還原後輸出恢復原始尺寸", restored?.image.width == fullW && restored?.image.height == fullH,
                  restored.map { "\($0.image.width)x\($0.image.height)" } ?? "nil")
        } else { check("再次開啟裁剪模式", false) }

        // 4. 標註中裁剪：畫紅框 → ⌥C 框選左上區 → Return 留在標註 → ⌘Z/⌘⇧Z → Return 輸出 → OCR 只讀裁剪區。
        if let canvas = openEditor(CGSize(width: fullW, height: fullH)) {
            let cropW = 320 * S, cropH = 170 * S
            tap("框線"); tap("紅色"); canvas.stroke((20 * S, 100 * S), (200 * S, 160 * S))
            shortcut(8, .maskAlternate) // ⌥C 進入裁剪
            check("標註中 ⌥C 進入裁剪模式", button("套用") != nil)
            // 拖右下角往內裁至 (0, 0)–(320*S, 170*S)（包含左上 TOPLEFT 與紅框，不含右下 BOTTOMRIGHT）。
            canvas.stroke((CGFloat(fullW), CGFloat(fullH)), (cropW, cropH))
            shortcut(36) // Return 套用裁剪並留在標註
            check("標註內套用裁剪後留在編輯器", editorRect != nil && button("套用") == nil)
            let croppedFrame = canvasFrame() ?? .zero
            shortcut(6, .maskCommand) // ⌘Z 復原裁剪
            let undoneFrame = canvasFrame() ?? .zero
            check("⌘Z 復原裁剪恢復畫布大小", undoneFrame.width > croppedFrame.width + 50, "\(undoneFrame) vs \(croppedFrame)")
            shortcut(6, [.maskCommand, .maskShift]) // ⌘⇧Z 重做裁剪
            let redoneFrame = canvasFrame() ?? .zero
            check("⌘⇧Z 重做裁剪", abs(redoneFrame.width - croppedFrame.width) <= 2, "\(redoneFrame) vs \(croppedFrame)")
            if let final = commitEditor() {
                check("標註＋裁剪輸出尺寸與紅框正確",
                      abs(final.image.width - Int(cropW)) <= Int(4 * S)
                          && abs(final.image.height - Int(cropH)) <= Int(4 * S)
                          && redInk(final.image, CGRect(x: 15 * S, y: 95 * S, width: 195 * S, height: 70 * S)) > 20,
                      "\(final.image.width)x\(final.image.height)")
                // 裁剪後 OCR 只辨識範圍內的文字。
                if let ocr = recognize() {
                    check("裁剪後 OCR 只辨識裁剪範圍內文字",
                          ocr.text.contains("TOPLEFT") && !ocr.text.contains("BOTTOMRIGHT"), ocr.text)
                } else { check("裁剪後 OCR", false, "逾時") }
            } else { check("標註＋裁剪輸出", false) }
        } else { check("標註內裁剪：開啟標註", false) }
    }
    closeDial()
    onMain { textWindow.orderOut(nil) }
}

func testAnnotateFullScreen() {
    requireFront()
    park()
    var count = changeCount()
    captureFullScreen()
    guard clipboard(after: count) != nil, waitFor(1500, { dialRect != nil }) != nil else { check("全螢幕截圖", false); return }
    pause(200)
    let size = CGSize(width: screen.frame.width * S, height: H * S)
    guard let canvas = openEditor(size) else { check("開啟大圖標註", false); return }
    check("大圖時圖層清單預設收起", !hasText("尚無標註"))
    let done = button("複製").flatMap(center) ?? .zero
    check("大圖縮小置中、筆盒在下方且都在螢幕內",
          CGRect(x: 0, y: H - visible.maxY, width: W, height: visible.maxY).contains(canvas.frame) && canvas.frame.width < W
          && abs(canvas.frame.width / canvas.frame.height - size.width / size.height) < 0.01
          && done.y > canvas.frame.maxY && done.y < H, "畫布 \(canvas.frame) 複製 \(done)")
    tap("馬賽克"); canvas.stroke((20, 150), (size.width - 20, size.height - 20))
    tap("框線"); tap("紅色"); canvas.stroke((400, 400), (900, 700))
    requireEditor()
    count = changeCount()
    key(36) // 不加暫停，才能量到按鍵到可貼上的時間
    if let c = clipboard(after: count) {
        check("大圖含整面馬賽克：Return → 可貼上", c.image.width == Int(size.width) && isRedInk(pixel(c.image, 400, 550)) && c.ms <= 500, "\(c.ms)ms 目標≤500ms")
    } else { check("大圖輸出", false) }
    _ = waitFor(2000) { editorRect == nil && dialRect != nil }
    press("關閉")
}

func scroll(_ dx: Int32, _ dy: Int32, flags: CGEventFlags = []) {
    let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0)!
    e.flags = flags
    e.post(tap: .cghidEventTap)
    pause(200)
}

/// 縮放、平移後畫的標註仍落在原圖正確位置；⌘0 回到預設版面。捏合手勢無法合成，未測。
func testZoom() {
    requireFront()
    park()
    var count = changeCount()
    captureFullScreen()
    guard clipboard(after: count) != nil, waitFor(1500, { dialRect != nil }) != nil else { check("縮放：全螢幕截圖", false); return }
    pause(200)
    let size = CGSize(width: screen.frame.width * S, height: H * S)
    guard let fit = openEditor(size) else { check("縮放：開啟標註", false); return }
    mouse(.mouseMoved, CGPoint(x: fit.frame.midX, y: fit.frame.midY)); pause(80)
    shortcut(27, .maskCommand)
    check("縮小不低於預設版面", canvasFrame() == fit.frame, "\(canvasFrame() ?? .zero)")
    shortcut(24, .maskCommand)
    let zoomed = canvasFrame() ?? .zero
    check("⌘= 放大 1.25 倍並顯示比例", abs(zoomed.width / fit.frame.width - 1.25) < 0.01 && hasText("縮放 "),
          "\(fit.frame) → \(zoomed)")
    // 再放大到超出螢幕才能平移。
    shortcut(24, .maskCommand); shortcut(24, .maskCommand)
    let large = canvasFrame() ?? .zero
    scroll(0, -30)
    let scrolled = canvasFrame() ?? .zero
    check("放大後捲動平移", scrolled.size == large.size && scrolled.minY < large.minY && scrolled.maxY >= H - 0.5,
          "\(large) → \(scrolled)")
    // 空白鍵＋左鍵拖曳：影像跟著游標，不畫出標註（之後的畫框檢查也會確認）。
    let from = CGPoint(x: W * 0.5, y: H * 0.4)
    func spaceKey(_ down: Bool) {
        let e = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: down)!
        e.post(tap: .cghidEventTap)
        pause(60)
    }
    spaceKey(true)
    dragPointer(from, CGPoint(x: from.x + 40, y: from.y + 60))
    spaceKey(false)
    pause(150)
    let spaced = canvasFrame() ?? .zero
    check("空白鍵＋拖曳平移", abs(spaced.minX - scrolled.minX - 40) <= 1 && abs(spaced.minY - scrolled.minY - 60) <= 1,
          "\(scrolled) → \(spaced)")
    // 中鍵拖曳。
    mouse(.mouseMoved, from); pause(60)
    mouse(.otherMouseDown, from, .center); pause(60)
    for i in 1...8 {
        mouse(.otherMouseDragged, CGPoint(x: from.x - CGFloat(i) * 5, y: from.y - CGFloat(i) * 5), .center); pause(16)
    }
    mouse(.otherMouseUp, CGPoint(x: from.x - 40, y: from.y - 40), .center); pause(150)
    let panned = canvasFrame() ?? .zero
    check("中鍵拖曳平移", abs(panned.minX - spaced.minX + 40) <= 1 && abs(panned.minY - spaced.minY + 40) <= 1,
          "\(spaced) → \(panned)")
    pause(1300)
    check("比例提示短暫顯示後消失", !hasText("縮放 "))
    tap("框線"); tap("紅色")
    // 在螢幕中央一帶畫框，換算成原圖像素供輸出比對。
    func pixelAt(_ x: CGFloat, _ y: CGFloat) -> (CGFloat, CGFloat) {
        ((x - panned.minX) / panned.width * size.width, (y - panned.minY) / panned.height * size.height)
    }
    let a = pixelAt(W * 0.3, H * 0.3), b = pixelAt(W * 0.5, H * 0.5)
    Canvas(frame: panned, pixels: size).stroke(a, b)
    requireEditor()
    scroll(0, 5, flags: .maskCommand)
    let bigger = canvasFrame() ?? .zero
    check("⌘＋捲動放大", bigger.width > panned.width * 1.01, "\(panned) → \(bigger)")
    shortcut(29, .maskCommand)
    check("⌘0 回到預設版面", canvasFrame() == fit.frame, "\(canvasFrame() ?? .zero)")
    count = changeCount()
    key(36)
    if let c = clipboard(after: count) {
        let midX = Int((a.0 + b.0) / 2), midY = Int((a.1 + b.1) / 2)
        check("放大平移後畫的框落在原圖位置", c.image.width == Int(size.width)
              && isRedInk(pixel(c.image, Int(a.0), midY)) && isRedInk(pixel(c.image, midX, Int(a.1))),
              "框 \(a) – \(b)")
    } else { check("縮放後輸出", false) }
    _ = waitFor(2000) { editorRect == nil && dialRect != nil }
    press("關閉")
}

func testRoundedCorners() {
    requireFront()
    let count = changeCount()
    guard openOverlay() != nil else { check("overlay", false); return }
    pause(250); click(CGPoint(x: 400, y: 900))
    guard let png = clipboard(after: count) else { check("標題列視窗截圖", false); return }
    _ = waitFor(1500) { dialRect != nil }
    pause(200)
    check("PNG 保留圓角透明", pixel(png.image, 1, 1)[3] == 0, "\(pixel(png.image, 1, 1))")
    let next = changeCount()
    press("JPG")
    guard let jpg = clipboard(after: next, type: "public.jpeg") else { check("JPG", false); return }
    check("JPG 圓角鋪白底", matches(pixel(jpg.image, 1, 1), white, tolerance: 20), "\(pixel(jpg.image, 1, 1))")
    press("關閉")
}

// MARK: - 系統情境

func testMenu() {
    requireFront()
    let menu = NSMenu()
    for i in 1...8 { menu.addItem(withTitle: "SnipGo 測試選單項目 \(i)", action: nil, keyEquivalent: "") }
    // 用 run loop 開選單，避免佔住 GCD main queue。
    RunLoop.main.perform { _ = menu.popUp(positioning: nil, at: NSPoint(x: 1100, y: H - 200), in: nil) }
    CFRunLoopWakeUp(CFRunLoopGetMain())
    guard waitFor(2000, { !windowRects(pid: myPID, layer: 101).isEmpty }) != nil, mainResponds() else {
        escape(); check("開啟測試選單", false); return
    }
    pause(400)
    let m = windowRects(pid: myPID, layer: 101)[0]
    let count = changeCount()
    check("選單開啟中 ⌘⇧2 有反應", openOverlay() != nil)
    if overlayUp {
        pause(300)
        let r = m.insetBy(dx: -30, dy: -30)
        drag(CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY))
        if let c = clipboard(after: count) {
            let w = c.image.width, h = c.image.height
            let corners = [pixel(c.image, 2, 2), pixel(c.image, w - 3, 2), pixel(c.image, 2, h - 3), pixel(c.image, w - 3, h - 3)]
            var differing = 0
            for i in 1...9 {
                for j in 1...9 {
                    let p = pixel(c.image, Int((30 + m.width * CGFloat(i) / 10) * S), Int((30 + m.height * CGFloat(j) / 10) * S))
                    if abs(p[0] - 128) > 5 { differing += 1 }
                }
            }
            let onBackdrop = corners.allSatisfy(isBackdrop)
            check("選單入鏡", onBackdrop && differing > 25, "differing=\(differing)/81")
            if onBackdrop { save(c.image, "menu.png") }
        } else { check("選單截圖", false, "剪貼簿無影像") }
    }
    closeOverlay()
    DispatchQueue.main.async { menu.cancelTrackingWithoutAnimation() }
    pause(600)
}

/// 選單列放不下時，系統把新啟動的狀態列圖示收進「<<」，收起的圖示不在 AXExtrasMenuBar 裡。
func menuBarAgentButton(_ description: String) -> AXUIElement? {
    guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return nil }
    let ax = AXUIElementCreateApplication(agent.processIdentifier)
    guard let bar = attribute(ax, "AXExtrasMenuBar") else { return nil }
    return (attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement])?.first {
        attribute($0, kAXDescriptionAttribute) as? String == description
    }
}

func testMenuBar() {
    requireFront()
    let app = AXUIElementCreateApplication(snipPID)
    AXUIElementSetMessagingTimeout(app, 1)
    // 剛啟動時狀態列圖示可能尚未登記；被收進「<<」時先展開，測完收回。
    var item: AXUIElement?
    var revealed = false
    defer {
        if revealed, let hide = menuBarAgentButton("Hide Menu Bar Items") { AXUIElementPerformAction(hide, kAXPressAction as CFString) }
    }
    _ = waitFor(8000) {
        if let bar = attribute(app, "AXExtrasMenuBar") {
            item = (attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement])?.first
        }
        if item == nil, !revealed, let show = menuBarAgentButton("Show Hidden Menu Bar Items") {
            revealed = AXUIElementPerformAction(show, kAXPressAction as CFString) == .success
        }
        return item != nil
    }
    guard let item else { check("找到選單列圖示", false); return }
    AXUIElementPerformAction(item, kAXPressAction as CFString)
    guard waitFor(2000, { !windowRects(pid: snipPID, layer: 101).isEmpty }) != nil else { check("開啟 SnipGo 選單", false); return }
    pause(500)
    func menuItem(_ title: String) -> AXUIElement? {
        find(app) { attribute($0, kAXRoleAttribute) as? String == kAXMenuItemRole && attribute($0, kAXTitleAttribute) as? String == title }
    }
    let titles = ["框選／視窗截圖", "全螢幕截圖", "設定…", "檢查更新…", "結束 Snip Go"]
    let missing = titles.filter { menuItem($0) == nil }
    check("選單項目齊全", missing.isEmpty, "缺少 \(missing)")
    let moved = ["快捷鍵設定…", "存檔資料夾…", "縮圖卡片停留時間", "螢幕錄製權限…", "語言"].filter { menuItem($0) != nil }
    check("設定項目不在選單", moved.isEmpty, "仍有 \(moved)")
    let shortcuts = titles.prefix(2).map { menuItem($0).flatMap { attribute($0, kAXMenuItemCmdCharAttribute) as? String } ?? "-" }
    check("選單顯示快捷鍵", shortcuts == ["2", "1"], "\(shortcuts)")
    let version = find(app) {
        (attribute($0, kAXTitleAttribute) as? String)?.wholeMatch(of: #/Snip Go \d+\.\d+\.\d+ \(\d+ · [0-9a-f]+(-dirty)?\)/#) != nil
    }.flatMap { attribute($0, kAXTitleAttribute) as? String }
    check("選單顯示版本", version != nil, version ?? "找不到版本項目")
    if let r = windowRects(pid: snipPID, layer: 101).first { screenshot(r, "menubar.png") }
    escape()
    check("選單關閉", waitFor(2000) { windowRects(pid: snipPID, layer: 101).isEmpty } != nil)
    pause(300)
}

/// 在深淺交錯的測試背景上擷取各畫面，供目視檢查（需指定名稱才執行）。
// MARK: - 設定視窗

/// 設定視窗不在 AXWindows 裡，只能從焦點視窗取得。
func settingsWindow() -> AXUIElement? {
    guard let w = attribute(AXUIElementCreateApplication(snipPID), kAXFocusedWindowAttribute) else { return nil }
    let window = w as! AXUIElement
    return attribute(window, kAXTitleAttribute) as? String == "設定" ? window : nil
}
var settingsOpen: Bool { windowRects(pid: snipPID, layer: 3).contains { $0.width == 440 } }
/// 再次開啟執行中的 App 會打開設定視窗。
func openSettings() -> AXUIElement? {
    if let w = settingsWindow() { return w }
    guard let url = snip.bundleURL else { return nil }
    let open = Process()
    open.executableURL = URL(filePath: "/usr/bin/open")
    open.arguments = [url.path(percentEncoded: false)]
    try? open.run()
    open.waitUntilExit()
    var window: AXUIElement?
    _ = waitFor(3000) { window = settingsWindow(); return window != nil }
    pause(400)
    return window
}
func settingsText(_ text: String) -> Bool {
    settingsWindow().flatMap { w in
        find(w) { attribute($0, kAXRoleAttribute) as? String == kAXStaticTextRole && attribute($0, kAXValueAttribute) as? String == text }
    } != nil
}
/// SwiftUI 把按鈕標題放在 description，且修飾鍵改成 ⇧⌘ 的順序，所以不計順序比對。
func settingsButton(_ title: String) -> AXUIElement? {
    settingsWindow().flatMap { w in
        find(w) {
            attribute($0, kAXRoleAttribute) as? String == kAXButtonRole
                && (attribute($0, kAXDescriptionAttribute) as? String).map { $0.sorted() == title.sorted() } == true
        }
    }
}

var settingsMenus: [AXUIElement] {
    func collect(_ e: AXUIElement) -> [AXUIElement] {
        let children = attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
        return (attribute(e, kAXRoleAttribute) as? String == kAXMenuButtonRole ? [e] : []) + children.flatMap(collect)
    }
    return settingsWindow().map(collect) ?? []
}
/// 打開選單，回傳輔助使用讀得到的項目標題（VoiceOver 靠這個瀏覽選單）。
func settingsMenuItems(_ menu: AXUIElement) -> [String] {
    AXUIElementPerformAction(menu, kAXPressAction as CFString)
    guard waitFor(2000, { !windowRects(pid: snipPID, layer: 101).isEmpty }) != nil else { return [] }
    pause(400)
    func titles(_ e: AXUIElement) -> [String] {
        let own = attribute(e, kAXRoleAttribute) as? String == kAXMenuItemRole ? [attribute(e, kAXTitleAttribute) as? String ?? ""] : []
        return own + (attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).flatMap(titles)
    }
    // 選單前後有不顯示的分隔線，標題為空。
    let items = (settingsWindow().map(titles) ?? []).filter { !$0.isEmpty }
    escape()
    _ = waitFor(2000) { windowRects(pid: snipPID, layer: 101).isEmpty }
    pause(200)
    return items
}

func testShortcuts() {
    requireFront()
    let custom: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
    // 前一項留下的縮圖卡片會攔走 ⌥ 鍵。
    _ = waitFor(8000) { dialRect == nil }
    guard openSettings() != nil, let recorder = settingsButton("⌘⇧2") else {
        check("開啟設定", false); escape(); return
    }
    if let w = settingsWindow(), let p = attribute(w, kAXPositionAttribute), let s = attribute(w, kAXSizeAttribute) {
        var point = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &point)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        screenshot(CGRect(origin: point, size: size), "shortcuts.png")
    }
    let labels = ["存檔資料夾", "縮圖卡片停留時間", "語言", "螢幕錄製權限"]
    let missing = labels.filter { !settingsText($0) }
    check("設定項目齊全", missing.isEmpty, "缺少 \(missing)")
    let menus = settingsMenus
    let names = menus.map { attribute($0, kAXTitleUIElementAttribute).flatMap { attribute($0 as! AXUIElement, kAXValueAttribute) as? String } ?? "-" }
    check("選單有名稱", names == ["縮圖卡片停留時間", "語言"], "\(names)")
    // 停留時間由測試的啟動參數指定；語言看 App 自己的設定，值不固定。
    let values = menus.map { attribute($0, kAXValueAttribute) as? String ?? "-" }
    check("選單有目前值", values.count == 2 && values[0].hasSuffix(" 秒") && ["跟隨系統", "English", "繁體中文"].contains(values[1]), "\(values)")
    if menus.count == 2 {
        let seconds = settingsMenuItems(menus[0]), languages = settingsMenuItems(menus[1])
        check("輔助使用讀得到停留時間項目", seconds == (2...10).map { "\($0) 秒" }, "\(seconds)")
        check("輔助使用讀得到語言項目", languages == ["跟隨系統", "English", "繁體中文"], "\(languages)")
    }
    check("變更資料夾按鈕", settingsButton("變更…") != nil)
    AXUIElementPerformAction(recorder, kAXPressAction as CFString)
    _ = waitFor(1000) { settingsButton("請按下新組合…") != nil }
    check("進入錄製", settingsButton("請按下新組合…") != nil)
    // 錄製中按目前的組合不截圖。
    selectionKey()
    pause(300)
    check("錄製中原組合不截圖", !overlayUp)
    check("錄製原組合不需變更", settingsButton("⌘⇧2") != nil)
    if let b = settingsButton("⌘⇧2") { AXUIElementPerformAction(b, kAXPressAction as CFString); pause(200) }
    if frontmostIsSnip() { key(25, custom) }  // ⌃⌥⌘9
    check("錄製新組合", waitFor(1000) { settingsButton("⌃⌥⌘9") != nil } != nil)
    // 只有 ⌥ 的組合不接受。
    if let b = settingsButton("⌘⇧1") {
        AXUIElementPerformAction(b, kAXPressAction as CFString); pause(200)
        if frontmostIsSnip() { key(6, .maskAlternate) }  // ⌥Z，不是卡片的按鍵
        check("拒絕不含 ⌘⌃ 的組合", waitFor(1000) { settingsText("需包含 ⌘ 或 ⌃") } != nil && settingsButton("⌘⇧1") != nil)
    }

    requireFront()
    check("新組合可截圖", { key(25, custom); return waitFor(3000) { overlayUp } != nil }())
    closeOverlay()
    selectionKey()
    check("舊組合失效", waitFor(1200) { overlayUp } == nil)
    closeOverlay()

    guard openSettings() != nil, let reset = settingsButton("還原預設") else { check("再次開啟設定", false); return }
    AXUIElementPerformAction(reset, kAXPressAction as CFString)
    check("還原預設", waitFor(1000) { settingsButton("⌘⇧2") != nil } != nil)
    if let w = settingsWindow(), let close = attribute(w, kAXCloseButtonAttribute) {
        AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString)
    }
    check("設定視窗關閉", waitFor(2000) { !settingsOpen } != nil)
    requireFront()
    check("還原後 ⌘⇧2 可截圖", openOverlay() != nil)
    closeOverlay()
}

/// 會重新啟動 SnipGo，之後的項目找不到原本的程序，所以只能單獨指定。測試機已授權，導引直接進入「權限已開啟」頁。
func testPermissionGuide() {
    let titles: Set<String> = ["Snip Go 導引", "Snip Go Setup"]
    func running(except old: pid_t) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "local.snipgo.app")
            .first { !$0.isTerminated && $0.processIdentifier != old }?.processIdentifier
    }
    func guide(_ pid: pid_t) -> AXUIElement? {
        (attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement])?
            .first { titles.contains(attribute($0, kAXTitleAttribute) as? String ?? "") }
    }
    func frame(_ e: AXUIElement) -> CGRect {
        var point = CGPoint.zero, size = CGSize.zero
        if let p = attribute(e, kAXPositionAttribute) { AXValueGetValue(p as! AXValue, .cgPoint, &point) }
        if let s = attribute(e, kAXSizeAttribute) { AXValueGetValue(s as! AXValue, .cgSize, &size) }
        return CGRect(origin: point, size: size)
    }
    func element(_ window: AXUIElement, role: String, _ match: (String) -> Bool) -> AXUIElement? {
        find(window) { e in
            attribute(e, kAXRoleAttribute) as? String == role
                && [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].contains { match(attribute(e, $0) as? String ?? "") }
        }
    }
    func pendingIntro() -> Bool {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/defaults")
        p.arguments = ["read", "local.snipgo.app", "pendingShortcutIntro"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    // 程序結束後 bundleURL 會變成 nil，要先取。
    guard let bundle = snip.bundleURL else { check("取得 SnipGo 路徑", false); return }
    snip.terminate()
    _ = waitFor(5000) { snip.isTerminated }
    let open = Process()
    open.executableURL = URL(filePath: "/usr/bin/open")
    open.arguments = ["-n", bundle.path(percentEncoded: false), "--args", "-showPermissionGuide", "YES", "-AppleLanguages", "(zh-Hant)"]
    try? open.run()
    var first: pid_t = 0
    var window: AXUIElement?
    _ = waitFor(20000) {
        guard let pid = running(except: snipPID) else { return false }
        first = pid
        window = guide(pid).flatMap { element($0, role: kAXStaticTextRole) { $0 == "權限已開啟" } != nil ? $0 : nil }
        return window != nil
    }
    guard let granted = window else { check("已授權時導引顯示「權限已開啟」", false); return }
    check("已授權時導引顯示「權限已開啟」", true)
    pause(300)
    screenshot(frame(granted), "permission-guide-granted.png")
    // 系統的權限確認視窗可能蓋在導引上，改用輔助使用動作按下；App 隨即結束，回傳值不可靠。
    guard let restart = element(granted, role: kAXButtonRole, { $0 == "重新啟動 Snip Go" }) else {
        check("找到「重新啟動 Snip Go」", false); return
    }
    AXUIElementPerformAction(restart, kAXPressAction as CFString)
    var second: pid_t = 0
    window = nil
    let elapsed = waitFor(20000) {
        guard let pid = running(except: first), running(except: pid) == nil else { return false }
        second = pid
        window = guide(pid).flatMap { element($0, role: kAXStaticTextRole) { $0.contains("⌘") || $0.contains("⌃") } != nil ? $0 : nil }
        return window != nil
    }
    guard let intro = window else { check("重新啟動後顯示快捷鍵介紹", false); return }
    check("重新啟動後顯示快捷鍵介紹", true, "\(elapsed ?? -1)ms pid \(first)→\(second)")
    pause(300)
    screenshot(frame(intro), "permission-guide-intro.png")
    check("介紹顯示後清除旗標", !pendingIntro())
    guard let done = element(intro, role: kAXButtonRole, { $0 == "完成" || $0 == "Done" }),
          AXUIElementPerformAction(done, kAXPressAction as CFString) == .success else {
        check("按下「完成」", false); return
    }
    check("按「完成」關閉導引", waitFor(3000) { guide(second) == nil } != nil)
}

func testGallery() {
    requireFront()
    show([("版本 0.1.0 發佈說明", CGPoint(x: 30, y: 30)), ("螢幕截圖、標註與文字辨識", CGPoint(x: 30, y: 80))], size: 22)
    let scene = onMain { () -> NSWindow in
        let w = window(CGRect(x: W - 460, y: H - 400, width: 460, height: 400), style: [.borderless], blocks: [
            (CGRect(x: 0, y: 0, width: 230, height: 400), white), (CGRect(x: 230, y: 0, width: 230, height: 400), color(0.1, 0.12, 0.2)),
            (CGRect(x: 0, y: 250, width: 460, height: 50), yellow),
        ])
        w.orderFrontRegardless()
        return w
    }
    pause(400)
    if captureRegion(textStart, textEnd) != nil, let r = dialRect {
        let area = r.insetBy(dx: -24, dy: -24).intersection(screen.frame)
        park(); pause(200)
        screenshot(area, "gallery-panel.png")
        if let b = button("標註"), let p = center(b) { mouse(.mouseMoved, p); pause(500); screenshot(area, "gallery-hover.png") }
        let count = changeCount()
        press("OCR"); _ = waitFor(10000) { changeCount() != count }; pause(300)
        screenshot(area, "gallery-ocr.png")
        press("關閉")
    } else { check("展示：面板", false) }
    if captureRegion(textStart, textEnd) != nil, let canvas = openEditor(CGSize(width: 1520, height: 540)) {
        let area = stageArea(canvas.frame)
        tap("框線"); tap("虛線"); canvas.stroke((40, 30), (660, 190))
        tap("箭頭"); tap("藍色"); canvas.stroke((1100, 440), (700, 140)); canvas.stroke((900, 290), (1000, 190))
        tap("螢光筆"); canvas.stroke((60, 106), (620, 106))
        tap("編號章"); canvas.tapPixel(760, 60); canvas.tapPixel(840, 60)
        tap("文字"); tap("紅色"); slide("字級", 0.2); canvas.tapPixel(940, 40); paste("重點在這裡"); shortcut(36)
        tap("馬賽克"); canvas.stroke((40, 220), (560, 300))
        tap("聚光燈"); canvas.stroke((20, 20), (1200, 460))
        for tool in ["直線", "文字", "聚光燈"] {
            tap(tool); park(); pause(500)
            requireEditor()
            screenshot(area, "stage-\(tool).png")
        }
        // 選取中的曲線：節點與移動握把。
        tap("選取"); canvas.tapPixel(900, 290); park(); pause(300)
        screenshot(area, "stage-selected.png")
        shortcut(13, .maskCommand)
        _ = waitFor(2000) { editorRect == nil }
    } else { check("展示：標註", false) }
    onMain { scene.orderOut(nil); textWindow.orderOut(nil) }
}

func testFullScreenSpace() {
    requireFront()
    onMain { titled.makeKeyAndOrderFront(nil); titled.toggleFullScreen(nil) }
    pause(2500)
    guard onMain({ titled.styleMask.contains(.fullScreen) }) else { check("進入全螢幕", false); return }
    let count = changeCount()
    check("全螢幕 Space 出現 overlay", openOverlay() != nil)
    if overlayUp {
        pause(300); drag(regionStart, regionEnd)
        if let c = clipboard(after: count) {
            check("全螢幕 Space 擷取到該畫面", matches(pixel(c.image, 100, 100), cyan) && c.image.width == Int(200 * S))
        } else { check("全螢幕 Space 擷取", false, "剪貼簿無影像") }
    }
    closeOverlay(); pause(500)
    check("擷取後仍停在全螢幕 Space", frontmostIsMe() && onMain { titled.isOnActiveSpace })
    if dialRect != nil, openEditor(CGSize(width: 400, height: 240)) != nil {
        check("全螢幕 Space 上開啟標註", onMain { titled.isOnActiveSpace })
        shortcut(13, .maskCommand)
        check("關閉標註後回到全螢幕 Space", waitFor(3000) { editorRect == nil && frontmostIsMe() && onMain { titled.isOnActiveSpace } } != nil)
    } else { check("全螢幕 Space 開啟標註", false) }
    onMain { titled.toggleFullScreen(nil) }
    pause(2000)
}

/// 框選中按住空白鍵改成整個螢幕，放開左鍵才擷取；放開空白鍵回到拖出的範圍。
func testSpaceKey() {
    let full = (Int(screen.frame.width * S), Int(H * S))
    func isFull(_ c: Clip?) -> Bool { c.map { $0.image.width == full.0 && $0.image.height == full.1 } == true }
    func size(_ c: Clip?) -> String { c.map { "\($0.image.width)x\($0.image.height)" } ?? "剪貼簿無影像" }
    defer { spaceKey(false); closeOverlay() }

    requireFront(); closeOverlay()
    var count = changeCount()
    guard openOverlay() != nil else { check("空白鍵 overlay", false); return }
    pause(250)
    mouse(.mouseMoved, CGPoint(x: 250, y: 250)); pause(200)
    spaceKey(true); pause(300)
    check("hover 按住空白鍵顯示整面尺寸", hasText("\(full.0) × \(full.1)"))
    check("按住空白鍵不立即擷取", changeCount() == count)
    click(CGPoint(x: 250, y: 250))
    var clip = clipboard(after: count)
    spaceKey(false)
    check("hover 按住空白鍵單擊＝整個螢幕", isFull(clip), size(clip))
    if let clip { check("空白鍵全螢幕 內容位置正確", matches(pixel(clip.image, Int(210 * S), Int(210 * S)), red)) }
    _ = waitFor(1500) { dialRect != nil }; pause(350)

    requireFront(); closeOverlay()
    count = changeCount()
    guard openOverlay() != nil else { check("空白鍵 overlay", false); return }
    pause(250)
    mouse(.mouseMoved, regionStart); pause(60); mouse(.leftMouseDown, regionStart); pause(40)
    for i in 1...8 {
        let t = CGFloat(i) / 8
        mouse(.leftMouseDragged, CGPoint(x: regionStart.x + 200 * t, y: regionStart.y + 120 * t)); pause(16)
    }
    spaceKey(true); pause(300)
    check("拖曳中按住空白鍵顯示整面尺寸", hasText("\(full.0) × \(full.1)"))
    screenshot(CGRect(x: 200, y: 200, width: 600, height: 400), "overlay-space.png")
    check("拖曳中按住空白鍵不立即擷取", changeCount() == count)
    mouse(.leftMouseUp, regionEnd)
    clip = clipboard(after: count)
    spaceKey(false)
    check("拖曳中按住空白鍵放開左鍵＝整個螢幕", isFull(clip), size(clip))
    _ = waitFor(1500) { dialRect != nil }; pause(350)

    requireFront(); closeOverlay()
    count = changeCount()
    guard openOverlay() != nil else { check("空白鍵 overlay", false); return }
    pause(250)
    mouse(.mouseMoved, regionStart); pause(60); mouse(.leftMouseDown, regionStart); pause(40)
    for i in 1...8 {
        let t = CGFloat(i) / 8
        mouse(.leftMouseDragged, CGPoint(x: regionStart.x + 200 * t, y: regionStart.y + 120 * t)); pause(16)
    }
    spaceKey(true); pause(200); spaceKey(false); pause(300)
    check("放開空白鍵回到拖出範圍的尺寸", hasText("\(Int(200 * S)) × \(Int(120 * S))"))
    mouse(.leftMouseUp, regionEnd)
    clip = clipboard(after: count)
    check("放開空白鍵後擷取拖出的範圍", clip.map { $0.image.width == Int(200 * S) && $0.image.height == Int(120 * S) } == true, size(clip))
    _ = waitFor(1500) { dialRect != nil }; pause(350)
}

func testLatency() {
    requireFront()
    var overlayTimes: [Int] = [], fullTimes: [Int] = []
    for _ in 0..<10 {
        if let ms = openOverlay() { overlayTimes.append(ms) }
        pause(150); closeOverlay(); pause(350)
    }
    park()
    for _ in 0..<10 {
        let count = changeCount()
        captureFullScreen()
        if let c = clipboard(after: count) { fullTimes.append(c.ms) }
        pause(400)
    }
    func report(_ name: String, _ values: [Int], limit: Int) {
        let s = values.sorted()
        guard s.count == 10 else { check(name, false, "樣本數 \(s.count)"); return }
        check(name, s[9] <= limit, "min=\(s[0]) median=\(s[5]) max=\(s[9]) 目標≤\(limit)ms")
    }
    var regionTimes: [Int] = [], windowTimes: [Int] = []
    for _ in 0..<10 {
        requireFront()
        if let c = captureRegion(regionStart, regionEnd) { regionTimes.append(c.ms) }
        closeOverlay()
        let count = changeCount()
        guard openOverlay() != nil else { continue }
        pause(250); click(CGPoint(x: 250, y: 250))
        if let c = clipboard(after: count) { windowTimes.append(c.ms) }
        pause(300)
    }
    report("延遲 ⌘⇧2→overlay", overlayTimes, limit: 150)
    report("延遲 ⌘⇧1 單擊→可貼上", fullTimes, limit: 500)
    report("延遲 放開→可貼上（區域）", regionTimes, limit: 300)
    report("延遲 放開→可貼上（視窗）", windowTimes, limit: 300)
}

// MARK: - 資源用量（需指定名稱才執行）

/// 實體記憶體（MB）、累計 CPU 秒數、閒置喚醒次數。
func usage() -> (footprint: Double, cpu: Double, wakeups: UInt64) {
    var info = rusage_info_v4()
    let status = withUnsafeMutableBytes(of: &info) {
        proc_pid_rusage(snipPID, RUSAGE_INFO_V4, $0.baseAddress!.assumingMemoryBound(to: rusage_info_t?.self))
    }
    guard status == 0 else { check("讀取資源用量", false, "errno=\(errno)"); finish() }
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    let ticks = Double(info.ri_user_time + info.ri_system_time)
    return (Double(info.ri_phys_footprint) / 1_048_576, ticks * Double(base.numer) / Double(base.denom) / 1e9, info.ri_pkg_idle_wkups)
}
func closeDial() {
    if waitFor(1500, { dialRect != nil }) != nil { pause(200); press("關閉") }
    _ = waitFor(1000) { dialRect == nil }
}

/// 需要 Debug 建置（heap 工具要能附加到程序）。
func testHeap() {
    requireFront()
    show([("記憶體測試：標註與文字辨識", CGPoint(x: 30, y: 30))], size: 18)
    let failed = (0..<10).filter { i in requireFront(); return !mixedStep(i) }.count
    check("混合流程 10 次完成", failed == 0, "失敗 \(failed)")
    // 文字編輯視窗開啟後取消。
    requireFront()
    if captureRegion(textStart, textEnd) != nil, dialRect != nil, recognize() != nil,
       waitFor(1000, { button("編輯文字") != nil }) != nil, press("編輯文字"),
       waitFor(3000, { textEditorRect != nil && frontmostIsSnip() }) != nil {
        pause(300); textKey(13, .maskCommand)
        check("heap：文字編輯視窗開關", closed())
    } else { check("heap：開啟文字編輯視窗", false) }
    onMain { textWindow.orderOut(nil) }
    park(); pause(3000)

    let heap = Process()
    heap.executableURL = URL(filePath: "/usr/bin/heap")
    heap.arguments = ["\(snipPID)"]
    let pipe = Pipe()
    heap.standardOutput = pipe
    heap.standardError = pipe
    try? heap.run()
    let report = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    heap.waitUntilExit()
    try? report.write(to: outDir.appending(path: "heap.txt"), atomically: true, encoding: .utf8)
    check("heap 可讀取", heap.terminationStatus == 0 && report.contains("Physical footprint"))
    // 面板與標註畫面都關閉後，原圖持有者應已釋放。
    let names = ["CaptureSession", "EditorModel", "CanvasView", "StagePanel", "SelectionView", "SpeedDialPanel", "TextEditorWindow", "TextDraft"]
    let alive = report.split(separator: "\n").filter { line in names.contains { line.contains($0) } }
    for line in alive { print("INFO | heap | \(line)") }
    print("INFO | heap | 符合的類別列數 \(alive.count)")
}

func testIdle() {
    if dialRect != nil { closeDial() }
    park(); pause(10_000)
    let before = usage()
    pause(60_000)
    let after = usage()
    let percent = (after.cpu - before.cpu) / 60 * 100
    check("待機 CPU≈0%（60 秒）", percent < 0.5,
          String(format: "%.3f%% 閒置喚醒 %llu 次 footprint %.1fMB", percent, after.wakeups - before.wakeups, after.footprint))
}

/// 每輪結束、面板關閉並靜置後量測。
func rounds(_ count: Int, _ label: String, _ body: (Int) -> Bool) -> [Double] {
    var samples: [Double] = [], failed = 0
    for round in 1...count {
        for i in 0..<10 {
            requireFront()
            if !body(i) { failed += 1 }
        }
        park(); pause(3000)
        samples.append(usage().footprint)
        print("INFO | \(label) 第 \(round) 輪 | footprint \(String(format: "%.1f", samples.last!))MB")
    }
    check("\(label)：\(count * 10) 次操作全部完成", failed == 0, "失敗 \(failed)")
    return samples
}
/// 成長量小於一張全螢幕原圖（約 29MB）。漏掉任何一張原圖都會超過。
func checkStable(_ name: String, _ samples: [Double], from: Int) {
    let growth = samples.last! - samples[from]
    let list = samples.map { String(format: "%.0f", $0) }.joined(separator: " ")
    check(name, growth < 29, String(format: "第 %d 輪到最後成長 %.1fMB｜", from + 1, growth) + list)
}

/// 涵蓋 OCR、標註完成、全螢幕標註放棄、框選取消、視窗截圖。
func mixedStep(_ i: Int) -> Bool {
    switch i % 5 {
    case 0: // 區域 → OCR
        guard captureRegion(textStart, textEnd) != nil, dialRect != nil, recognize() != nil else { return false }
        closeDial()
    case 1: // 區域 → 標註完成
        guard captureRegion(textStart, textEnd) != nil, dialRect != nil,
              let canvas = openEditor(CGSize(width: 1520, height: 540)) else { return false }
        tap("馬賽克"); canvas.stroke((20, 20), (700, 200))
        let count = changeCount()
        shortcut(36)
        guard clipboard(after: count) != nil, waitFor(2000, { editorRect == nil }) != nil else { return false }
        closeDial()
    case 2: // 全螢幕 → 標註放棄
        park()
        let count = changeCount()
        captureFullScreen()
        guard clipboard(after: count) != nil, waitFor(1500, { dialRect != nil }) != nil else { return false }
        pause(200)
        guard let canvas = openEditor(CGSize(width: screen.frame.width * S, height: H * S)) else { return false }
        tap("框線"); canvas.stroke((400, 400), (900, 700))
        shortcut(13, .maskCommand)
        return waitFor(2000, { editorRect == nil }) != nil
    case 3: // 框選取消
        guard openOverlay() != nil else { return false }
        pause(150); closeOverlay(); pause(150)
    default: // 視窗截圖
        let count = changeCount()
        guard openOverlay() != nil else { return false }
        pause(200); click(CGPoint(x: 250, y: 250))
        guard clipboard(after: count) != nil else { return false }
        closeDial()
    }
    return true
}

func testMemory() {
    requireFront()
    print("INFO | 起始 footprint | \(String(format: "%.1f", usage().footprint))MB")
    let full = rounds(10, "全螢幕截圖") { _ in
        let count = changeCount()
        captureFullScreen()
        let ok = clipboard(after: count) != nil
        closeDial()
        return ok
    }
    // 第 5 輪即第 50 次；之後再跑一倍確認沒有持續成長。
    checkStable("記憶體：全螢幕 100 次不持續成長", full, from: 0)

    show([("記憶體測試：標註與文字辨識", CGPoint(x: 30, y: 30))], size: 18)
    let mixed = rounds(6, "混合流程", mixedStep)
    checkStable("記憶體：混合流程 60 次不持續成長", mixed, from: 1)
    onMain { textWindow.orderOut(nil) }
}

/// 其他 App 蓋在測試視窗上方的視窗會干擾取樣；只列擁有者與範圍，不讀標題。
// MARK: - 錄影

/// 錄影設定存在 App 的偏好設定裡：每項從預設開始，結束時還原使用者原本的值。
let snipDefaults = UserDefaults(suiteName: "local.snipgo.app")
let savedRecordingOptions = snipDefaults?.data(forKey: "recordingOptions")
func resetRecordingOptions() { snipDefaults?.removeObject(forKey: "recordingOptions") }
func restoreRecordingOptions() {
    if let savedRecordingOptions { snipDefaults?.set(savedRecordingOptions, forKey: "recordingOptions") } else { resetRecordingOptions() }
}
/// 只送 ⌃ 的按下或放開（系統會轉成 flagsChanged）。
func controlKey(_ down: Bool) {
    let e = CGEvent(keyboardEventSource: source, virtualKey: 59, keyDown: down)!
    e.flags = down ? .maskControl : []
    e.post(tap: .cghidEventTap)
    pause(12)
}
/// 錄影中的紅框與控制條（statusBar 層）。
var hudRects: [CGRect] { windowRects(pid: snipPID, layer: 25) }
func redPixels(_ image: CGImage) -> Int {
    var count = 0
    for y in stride(from: 0, to: image.height, by: 2) {
        for x in stride(from: 0, to: image.width, by: 2) {
            let p = pixel(image, x, y)
            if p[0] > 170, p[1] < 90, p[2] < 90 { count += 1 }
        }
    }
    return count
}
func element(role: String, _ description: String) -> AXUIElement? {
    find(AXUIElementCreateApplication(snipPID)) { e in
        attribute(e, kAXRoleAttribute) as? String == role
            && [kAXTitleAttribute, kAXDescriptionAttribute].contains { attribute(e, $0) as? String == description }
    }
}
@discardableResult
func pressSnip(_ title: String) -> Bool {
    guard let b = button(title), let p = center(b) else { check("找到按鈕 \(title)", false); return false }
    click(p); pause(200)
    return true
}
func clipboardFile() -> URL? {
    onMain { (pb.readObjects(forClasses: [NSURL.self]) as? [URL])?.first }
}
func waitForSaved(_ ext: String, after before: Set<String>, timeout: Int) -> String? {
    _ = waitFor(timeout) { Set(savedFiles()).subtracting(before).contains { $0.hasSuffix(".\(ext)") } }
    pause(200)
    return Set(savedFiles()).subtracting(before).first { $0.hasSuffix(".\(ext)") }
}
func isSavedName(_ name: String, _ ext: String) -> Bool {
    name.range(of: "^SnipGo_\\d{4}-\\d{2}-\\d{2}_\\d{2}-\\d{2}-\\d{2}(_\\d+)?\\.\(ext)$", options: .regularExpression) != nil
}
/// 四象限顏色，`top`／`bottom` 為取樣的相對高度。
func quadrants(_ image: CGImage, top: Double, bottom: Double, tolerance: Int = 40) -> (Bool, String) {
    let points = [(0.25, top), (0.75, top), (0.25, bottom), (0.75, bottom)]
    let samples = points.map { pixel(image, Int($0.0 * Double(image.width)), Int($0.1 * Double(image.height))) }
    return (zip(samples, [red, green, blue, yellow]).allSatisfy { matches($0, $1, tolerance: tolerance) }, "\(samples)")
}
/// ⌃ 框選後等待設定面板。
func openRecordingSetup(_ a: CGPoint, _ b: CGPoint) -> Bool {
    closeOverlay()
    guard openOverlay() != nil else { return false }
    pause(250)
    dragPointer(a, b, flags: .maskControl)
    return waitFor(2000) { button("開始錄影") != nil } != nil && overlayUp
}
func outputSize() -> String? {
    find(AXUIElementCreateApplication(snipPID)) { attribute($0, kAXDescriptionAttribute) as? String == "輸出尺寸" }
        .flatMap { attribute($0, kAXValueAttribute) as? String }
}
// winA 四色交點在 (500,400)。
let recordStart = CGPoint(x: 300, y: 250), recordEnd = CGPoint(x: 700, y: 500)

func testRecordToggle() {
    requireFront()
    closeOverlay()
    guard openOverlay() != nil else { check("錄影切換 overlay", false); return }
    defer { controlKey(false); closeOverlay() }
    pause(250)
    // 灰色背景區，沒有紅色內容。
    let a = CGPoint(x: 1000, y: 150), b = CGPoint(x: 1300, y: 350)
    let area = CGRect(x: 990, y: 140, width: 320, height: 220)
    mouse(.mouseMoved, a); pause(60); mouse(.leftMouseDown, a); pause(40)
    for i in 1...10 {
        let t = CGFloat(i) / 10
        mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)); pause(12)
    }
    pause(250)
    let off = screenshot(area, "record-toggle-off.png").map(redPixels) ?? -1
    controlKey(true); pause(250)
    let on = screenshot(area, "record-toggle-on.png").map(redPixels) ?? -1
    check("拖曳中按住 ⌃ 選取框變紅", off == 0 && on > 100, "off=\(off) on=\(on)")
    check("按住 ⌃ 尺寸標籤顯示錄影", hasText("● 錄影  \(Int(300 * S)) × \(Int(200 * S))"))
    controlKey(false); pause(250)
    let released = screenshot(area, "record-toggle-released.png").map(redPixels) ?? -1
    check("放開 ⌃ 恢復白框", released == 0, "\(released)")
    let count = changeCount()
    mouse(.leftMouseUp, b)
    let clip = clipboard(after: count)
    check("放開 ⌃ 後放開滑鼠仍是截圖", clip.map { $0.image.width == Int(300 * S) && $0.image.height == Int(200 * S) } == true,
          clip.map { "\($0.image.width)x\($0.image.height)" } ?? "剪貼簿無影像")
    check("截圖流程未進入錄影", button("開始錄影") == nil && hudRects.isEmpty)
    _ = waitFor(1500) { dialRect != nil }
    pause(350)
}

func testRecordMP4() {
    requireFront()
    resetRecordingOptions()
    guard openRecordingSetup(recordStart, recordEnd) else { check("⌃ 框選後出現錄影設定", false); closeOverlay(); return }
    check("⌃ 框選後出現錄影設定", true)
    check("設定面板顯示輸出尺寸", outputSize() == "\(Int(400 * S)) × \(Int(250 * S))", outputSize() ?? "nil")
    screenshot(CGRect(x: 200, y: 150, width: 700, height: 700), "record-setup.png")
    pressSnip("16:9")
    check("16:9 調整範圍與尺寸", waitFor(1000) { outputSize() == "\(Int(400 * S)) × \(Int(225 * S))" } != nil, outputSize() ?? "nil")
    screenshot(CGRect(x: 200, y: 150, width: 700, height: 700), "record-setup-16x9.png")
    let before = Set(savedFiles())
    guard pressSnip("開始錄影") else { closeOverlay(); return }
    let started = waitFor(3000) { !overlayUp && hudRects.count == 2 }
    check("開始後 overlay 關閉、出現紅框與控制條", started != nil, "\(hudRects)")
    guard started != nil else { return }
    // 紅框在範圍外側 3pt。
    let border = CGRect(x: 297, y: 259.5, width: 406, height: 231)
    check("紅框貼著錄影範圍", hudRects.contains {
        abs($0.minX - border.minX) <= 1 && abs($0.minY - border.minY) <= 1 && abs($0.width - border.width) <= 1 && abs($0.height - border.height) <= 1
    }, "\(hudRects)")
    pause(3000)
    if let bar = hudRects.first(where: { $0.height < 60 }) { screenshot(bar.insetBy(dx: -8, dy: -8), "record-bar.png") }
    guard pressSnip("停止錄影") else { return }
    check("停止後控制條關閉", waitFor(1500) { hudRects.isEmpty } != nil)
    guard let name = waitForSaved("mp4", after: before, timeout: 5000) else { check("存成 MP4", false); return }
    check("MP4 檔名", isSavedName(name, "mp4"), name)
    let url = saveDir.appending(path: name)
    let asset = AVURLAsset(url: url)
    let duration = asset.duration.seconds
    check("影片長度約 3 秒", (2.6...4.0).contains(duration), String(format: "%.2fs", duration))
    let size = asset.tracks(withMediaType: .video).first?.naturalSize
    check("16:9 原解析度", size == CGSize(width: 400 * S, height: 225 * S), "\(size.map { "\($0)" } ?? "nil")")
    let generator = AVAssetImageGenerator(asset: asset)
    if let frame = try? generator.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil) {
        save(frame, "record-mp4-frame.png")
        // 範圍 y 262.5–487.5，四色交點在高度 60% 處。
        let (ok, detail) = quadrants(frame, top: 0.3, bottom: 0.85)
        check("影片內容是錄影範圍", ok, detail)
    } else { check("讀取影片畫面", false) }
    check("剪貼簿是影片檔", clipboardFile()?.standardizedFileURL == url.standardizedFileURL, "\(clipboardFile().map { $0.path } ?? "nil")")
    check("結果卡顯示存檔", waitFor(2000) { hasText("已存檔並複製 \(name)") } != nil)
    if let r = dialRect { screenshot(r.insetBy(dx: -24, dy: -24).intersection(screen.frame), "record-result.png") }
}

func testRecordGIF() {
    requireFront()
    resetRecordingOptions()
    guard openRecordingSetup(recordStart, recordEnd) else { check("GIF 錄影設定", false); closeOverlay(); return }
    pressSnip("GIF")
    check("GIF 以 1x 尺寸輸出", waitFor(1000) { outputSize() == "400 × 250" } != nil, outputSize() ?? "nil")
    guard let toggle = element(role: kAXCheckBoxRole, "浮水印"), let p = center(toggle) else {
        check("找到浮水印開關", false); closeOverlay(); return
    }
    click(p); pause(200)
    pressSnip("往下斜")
    guard let field = element(role: kAXTextFieldRole, "浮水印文字") ?? find(AXUIElementCreateApplication(snipPID), {
        attribute($0, kAXRoleAttribute) as? String == kAXTextFieldRole
    }), let fp = center(field) else { check("找到浮水印輸入框", false); closeOverlay(); return }
    click(fp); pause(200)
    // 貼上，避免受輸入法影響；同時驗證 ⌘V 轉送。
    onMain { pb.clearContents(); pb.setString("WM", forType: .string) }
    key(9, .maskCommand); pause(200)
    check("浮水印可貼上文字", attribute(field, kAXValueAttribute) as? String == "WM", "\(attribute(field, kAXValueAttribute) ?? "nil" as CFTypeRef)")
    screenshot(CGRect(x: 200, y: 150, width: 700, height: 700), "record-setup-gif.png")
    let startButton = button("開始錄影").flatMap(center)
    key(36); pause(200)
    check("輸入框按 Return 不開始錄影", overlayUp && hudRects.isEmpty)
    let moved = button("開始錄影").flatMap(center)
    check("結束輸入後設定面板不移位", moved != nil && moved == startButton, "\(String(describing: startButton)) → \(String(describing: moved))")
    let before = Set(savedFiles())
    key(36)
    check("Return 開始錄影", waitFor(3000) { !overlayUp && hudRects.count == 2 } != nil)
    pause(2000)
    selectionKey()
    check("再按截圖快捷鍵停止錄影", waitFor(1500) { hudRects.isEmpty } != nil && !overlayUp)
    guard let name = waitForSaved("gif", after: before, timeout: 8000) else { check("存成 GIF", false); return }
    check("GIF 檔名", isSavedName(name, "gif"), name)
    let url = saveDir.appending(path: name)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let first = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { check("讀取 GIF", false); return }
    let count = CGImageSourceGetCount(source)
    let gif = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
    let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0
    check("GIF 12 fps", (0.07...0.1).contains(delay), "delay=\(delay)")
    check("GIF 張數符合長度", (20...40).contains(count), "\(count) 張")
    check("GIF 尺寸", first.width == 400 && first.height == 250, "\(first.width)x\(first.height)")
    save(first, "record-gif-frame.png")
    // 四色交點在高度 60% 處（右下角另有 winB 的洋紅）。浮水印鋪滿畫面：每個象限多數是底色，也都有浮水印的字。
    let quads: [(CGRect, NSColor)] = [
        (CGRect(x: 20, y: 20, width: 160, height: 100), red), (CGRect(x: 220, y: 20, width: 160, height: 100), green),
        (CGRect(x: 20, y: 160, width: 160, height: 80), blue), (CGRect(x: 220, y: 160, width: 120, height: 40), yellow),
    ]
    let stats = quads.map { rect, color -> (base: Double, marked: Int) in
        var base = 0, marked = 0, total = 0
        for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: 2) { for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: 2) {
            if matches(pixel(first, x, y), color, tolerance: 40) { base += 1 } else { marked += 1 }
            total += 1
        } }
        return (Double(base) / Double(total), marked)
    }
    check("GIF 內容是錄影範圍", stats.allSatisfy { $0.base > 0.6 }, "\(stats.map { String(format: "%.2f", $0.base) })")
    check("GIF 浮水印鋪滿畫面", stats.allSatisfy { $0.marked > 20 }, "\(stats.map(\.marked))")
    check("剪貼簿是 GIF 檔", clipboardFile()?.standardizedFileURL == url.standardizedFileURL)
    check("設定被記住", snipDefaults?.data(forKey: "recordingOptions") != nil)
}

/// 灰階像素（原尺寸）。
func grayPixels(_ image: CGImage) -> [UInt8] {
    var buffer = [UInt8](repeating: 0, count: image.width * image.height)
    buffer.withUnsafeMutableBytes { raw in
        let context = CGContext(
            data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return buffer
}
/// 水平與垂直相鄰像素差的平均，模糊時變小。
func gradient(_ g: [UInt8], width: Int, height: Int) -> Double {
    var sum = 0, count = 0
    for y in 0..<(height - 1) { for x in 0..<(width - 1) {
        let i = y * width + x
        sum += abs(Int(g[i]) - Int(g[i + 1])) + abs(Int(g[i]) - Int(g[i + width]))
        count += 2
    } }
    return Double(sum) / Double(count)
}

/// 錄影中每 100ms 換一次整片文字，最後停在一段文字上：最後一張畫面與螢幕截圖逐像素比對。
func testRecordSharpness() {
    requireFront()
    resetRecordingOptions()
    func page(_ seed: Int) -> [(String, CGPoint)] {
        (0..<16).map { row in
            let words = (0..<6).map { "Wd\((seed * 31 + row * 7 + $0 * 13) % 997)字" }.joined(separator: " ")
            return (words, CGPoint(x: 24, y: 24 + CGFloat(row) * 17))
        }
    }
    show(page(0), size: 12)
    defer { onMain { textWindow.orderOut(nil) } }
    // 奇數寬度＋4:3：範圍高度 309.75pt，不在像素格上。
    let drag = CGRect(x: 701, y: 141, width: 413, height: 300)
    guard openRecordingSetup(drag.origin, CGPoint(x: drag.maxX, y: drag.maxY)) else { check("清晰度錄影設定", false); closeOverlay(); return }
    pressSnip("4:3")
    let area = CGRect(x: drag.minX, y: drag.midY - 413 * 3 / 8, width: 413, height: 413 * 3 / 4)
    let before = Set(savedFiles())
    guard pressSnip("開始錄影"), waitFor(3000, { hudRects.count == 2 }) != nil else { check("清晰度開始錄影", false); return }
    park()
    for i in 1...20 {
        onMain { ocrView.lines = page(i); ocrView.needsDisplay = true; textWindow.display() }
        pause(100)
    }
    onMain { ocrView.lines = page(99); ocrView.needsDisplay = true; textWindow.display() }
    pause(400)
    // 多截一圈，比對時找最吻合的位移。
    let margin: CGFloat = 4
    let reference = screenshot(CGRect(x: floor(area.minX) - margin, y: floor(area.minY) - margin,
                                      width: ceil(area.width) + margin * 2, height: ceil(area.height) + margin * 2), "record-sharp-screen.png")
    pause(300)
    guard pressSnip("停止錄影"), let name = waitForSaved("mp4", after: before, timeout: 5000), let reference else {
        check("清晰度錄影存檔", false); return
    }
    let asset = AVURLAsset(url: saveDir.appending(path: name))
    let generator = AVAssetImageGenerator(asset: asset)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let end = CMTimeSubtract(asset.duration, CMTime(value: 1, timescale: 600))
    guard let frame = try? generator.copyCGImage(at: end, actualTime: nil) else { check("清晰度讀取畫面", false); return }
    save(frame, "record-sharp-frame.png")
    check("影片尺寸是範圍的原生像素", abs(CGFloat(frame.width) - area.width * S) <= 2 && abs(CGFloat(frame.height) - area.height * S) <= 2,
          "\(frame.width)x\(frame.height)")
    let a = grayPixels(frame), full = grayPixels(reference)
    // 以中央一塊找位移，再比對整張。
    let probe = (x: frame.width / 2 - 80, y: frame.height / 2 - 40, w: 160, h: 80)
    var best = (dx: 0, dy: 0, error: Int.max)
    let limit = Int(margin * S * 2)
    for dy in 0...limit { for dx in 0...limit {
        var error = 0
        for y in 0..<probe.h { for x in 0..<probe.w {
            let fi = (probe.y + y) * frame.width + probe.x + x
            let ri = (probe.y + y + dy) * reference.width + probe.x + x + dx
            error += abs(Int(a[fi]) - Int(full[ri]))
        } }
        if error < best.error { best = (dx, dy, error) }
    } }
    var b = [UInt8](repeating: 0, count: a.count)
    for y in 0..<frame.height { for x in 0..<frame.width {
        let ry = min(y + best.dy, reference.height - 1), rx = min(x + best.dx, reference.width - 1)
        b[y * frame.width + x] = full[ry * reference.width + rx]
    } }
    let error = Double(zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(a.count)
    let ratio = gradient(a, width: frame.width, height: frame.height) / gradient(b, width: frame.width, height: frame.height)
    let bitRate = asset.tracks(withMediaType: .video).first?.estimatedDataRate ?? 0
    check("錄影文字清晰", error < 3 && ratio > 0.9,
          String(format: "平均誤差 %.2f 銳利度 %.2f 位元率 %.1fMbps", error, ratio, bitRate / 1_000_000))
}

func testRecordCancel() {
    requireFront()
    resetRecordingOptions()
    let files = savedFiles()
    if openRecordingSetup(recordStart, recordEnd) {
        escape()
        check("設定面板 Esc 取消", waitFor(1500) { !overlayUp } != nil && hudRects.isEmpty)
    } else { check("設定面板 Esc 取消", false, "設定未出現"); closeOverlay() }
    if openRecordingSetup(recordStart, recordEnd), let field = find(AXUIElementCreateApplication(snipPID), {
        attribute($0, kAXRoleAttribute) as? String == kAXTextFieldRole
    }), let toggle = element(role: kAXCheckBoxRole, "浮水印"), let p = center(toggle) {
        click(p); pause(200)
        if let fp = center(field) { click(fp); pause(200) }
        escape()
        check("輸入浮水印時 Esc 也取消", waitFor(1500) { !overlayUp } != nil && hudRects.isEmpty)
    } else { check("輸入浮水印時 Esc 也取消", false, "設定未出現"); closeOverlay() }
    // ⌃＋點視窗：以視窗範圍錄影。
    closeOverlay()
    if openOverlay() != nil {
        pause(250)
        let p = CGPoint(x: 800, y: 600)
        mouse(.mouseMoved, p); pause(100)
        mouse(.leftMouseDown, p, flags: .maskControl); pause(40); mouse(.leftMouseUp, p, flags: .maskControl)
        let shown = waitFor(2000) { button("開始錄影") != nil } != nil
        check("⌃＋點視窗出現設定", shown, "overlay=\(overlayUp)")
        check("⌃＋點視窗以視窗範圍設定", outputSize() == "\(Int(300 * S)) × \(Int(250 * S))", outputSize() ?? "nil")
        screenshot(CGRect(x: 550, y: 350, width: 600, height: 600), "record-window.png")
        pressSnip("取消")
        check("取消鈕關閉", waitFor(1500) { !overlayUp } != nil)
    }
    check("取消不產生檔案", savedFiles() == files)
    check("取消後可再截圖", captureRegion(regionStart, regionEnd) != nil)
}

func foreignOverlays() -> [String] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let area = CGRect(x: 0, y: 40, width: screen.frame.width, height: H - 120)
    return list.compactMap { e in
        guard let layer = e[kCGWindowLayer as String] as? Int, layer > 0,
              let pid = e[kCGWindowOwnerPID as String] as? pid_t, pid != myPID, pid != snipPID,
              let owner = e[kCGWindowOwnerName as String] as? String, !["Window Server", "Dock"].contains(owner),
              let b = e[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
              e[kCGWindowAlpha as String] as? Double ?? 1 > 0,
              r.width > 20, r.height > 12, r.intersects(area) else { return nil }
        return "\(owner) layer=\(layer) \(r)"
    }
}

func run() {
    pause(500)
    let tests: [(String, () -> Void)] = [
        ("overlay", testOverlay), ("loupe", testLoupe), ("window", testRegionAndWindow), ("fullscreen", testFullScreenKey),
        ("ocr", testOCRAccuracy), ("ocr-behaviour", testOCRBehaviour), ("ocr-edit", testTextEditing),
        ("annotate", testAnnotate), ("redaction", testRedaction), ("annotate-full", testAnnotateFullScreen), ("zoom", testZoom),("stage", testStagePlacement), ("tools", testTools), ("edit", testEditing), ("drag-move", testDragMove), ("align", testAlign), ("shift", testShiftSnap), ("option-s", testOptionSave), ("option-keys", testOptionKeys), ("multiline", testMultiline), ("text-style", testTextStyle), ("layers", testLayers), ("groups", testGroups), ("lock", testLock), ("group-move", testGroupMove), ("group-shift", testGroupShift),("pip", testPictureInPicture), ("crop", testCrop),
        ("dial", testDialOutputs), ("save", testSave), ("lifetime", testDialLifetime), ("dial-keys", testDialKeys),
        ("corners", testRoundedCorners), ("menu", testMenu), ("menubar", testMenuBar), ("shortcuts", testShortcuts), ("space", testFullScreenSpace), ("space-key", testSpaceKey),
        ("record-toggle", testRecordToggle), ("record-mp4", testRecordMP4), ("record-gif", testRecordGIF), ("record-cancel", testRecordCancel), ("record-sharp", testRecordSharpness),
        ("latency", testLatency),
    ]
    let optional: [(String, () -> Void)] = [("idle", testIdle), ("memory", testMemory), ("idle-after", testIdle), ("heap", testHeap), ("gallery", testGallery), ("progress", testEncodingProgress), ("permission-guide", testPermissionGuide)]
    // 第二個之後的參數指定只跑哪些項目；未指定則執行 tests 全部。
    let only = Set(CommandLine.arguments.dropFirst(2))
    let selected = only.isEmpty ? tests : (tests + optional).filter { only.contains($0.0) }
    // 失敗與還沒跑的項目，供 run.sh failed 重跑；每項跑完就更新，中止或逾時也留得下來。
    var unfinished = selected.map(\.0)
    func saveUnfinished() {
        try? unfinished.joined(separator: "\n").write(to: outDir.appending(path: "unfinished.txt"), atomically: true, encoding: .utf8)
    }
    saveUnfinished()
    guard bringToFront() else { check("測試視窗取得焦點", false, "中止"); finish() }
    print("rss(start)=\(rss())")
    for (name, test) in selected {
        for window in foreignOverlays() { print("WARN | \(name) 開始時有其他 App 的覆蓋視窗 | \(window)") }
        let before = failures, start = Date()
        test()
        print(String(format: "TIME | %@ | %.1fs", name, -start.timeIntervalSinceNow))
        if failures == before { unfinished.removeAll { $0 == name } }
        saveUnfinished()
    }
    // 閒置記憶體只在完整執行時量。
    if only.isEmpty {
        pause(7000)
        print("rss(end, idle)=\(rss())")
    }
    finish()
}

DispatchQueue.global().asyncAfter(deadline: .now() + 900) {
    if overlayUp { escape() }
    DispatchQueue.main.sync { restoreClipboard() }
    print("TIMEOUT")
    exit(2)
}
setvbuf(stdout, nil, _IOLBF, 0)
Thread.detachNewThread { run() }
app.run()
