import AppKit
import SnipGoCore
import SwiftUI

/// 選項視窗加像素筆盒。大小固定，切換工具時版面不跳動。
struct ToolDock: View {
    /// 需容得下「▶」加三個中文字或六個英文字母（文字不隨像素格縮放）。
    private static let slotWidth: CGFloat = 35 * pixelUnit
    /// 選取的道具升起的高度。
    private static let lift: CGFloat = 6 * pixelUnit
    private static let lipHeight: CGFloat = 12 * pixelUnit
    private static let boxHeight: CGFloat = 17 * pixelUnit

    let model: EditorModel
    let onSelectTool: (AnnotationTool) -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onFinishText: () -> Void
    /// 輸入中改文字色；回傳 true 代表只改了反白的字。
    let onTextColor: (AnnotationColor) -> Bool
    let onToggleCrop: () -> Void
    let onConfirmCrop: () -> Void
    let onCancelCrop: () -> Void
    let onToggleLayers: () -> Void
    let onPaste: () -> Void
    let onSwapBase: () -> Void
    let onDiscard: () -> Void
    let onCommit: () -> Void

    var body: some View {
        VStack(spacing: 2 * pixelUnit) {
            optionBar
            penBox
        }
        .padding(4 * pixelUnit)
        .fixedSize()
    }

    /// 依目前工具、裁剪模式或選取中的標註顯示可調整的項目。
    private var optionBar: some View {
        HStack(spacing: 5 * pixelUnit) {
            if !model.status.isEmpty {
                PixelText(string: model.status, color: Color(hex: 0xffdc66))
            } else if model.isCropping {
                cropOptions
            } else if model.isSelectionLocked {
                // 鎖定的標註不能改樣式。
                PixelText(string: String(localized: "已鎖定"), color: Color(hex: 0x808aa2))
            } else {
                options(for: model.activeKind)
            }
        }
        .padding(.horizontal, 6 * pixelUnit)
        .frame(height: 17 * pixelUnit)
        .background { PixelWindow() }
    }

    @ViewBuilder
    private var cropOptions: some View {
        let rect = model.activeCropRect
        let sizeText = "\(Int(rect.width)) × \(Int(rect.height))"
        let isFull = CropGeometry.normalized(rect, in: model.canvas.size) == nil
        HStack(spacing: pixelUnit) {
            ForEach(AspectRatio.allCases, id: \.self) { ratio in
                let isSelected = model.cropAspectRatio == ratio
                Button { model.setCropAspectRatio(ratio) } label: {
                    PixelText(string: ratio.title, color: Color(hex: isSelected ? 0xffdc66 : 0xfdf6e3))
                        .padding(.horizontal, 3 * pixelUnit)
                        .frame(height: 11 * pixelUnit)
                        .background { if isSelected { PixelFrame() } }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ratio.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        HStack(spacing: 0) {
            PixelText(string: sizeText, color: Color(hex: 0xffdc66))
        }
        .accessibilityElement()
        .accessibilityLabel("裁剪尺寸")
        .accessibilityValue(sizeText)
        HStack(spacing: 2 * pixelUnit) {
            cropAction("重設", help: "還原完整範圍") { model.resetCropDraft() }
                .disabled(isFull)
                .opacity(isFull ? 0.4 : 1)
            cropAction("取消", help: "Esc", action: onCancelCrop)
            cropAction("套用", help: "Return", isProminent: true, action: onConfirmCrop)
        }
    }

    private func cropAction(
        _ title: String.LocalizationValue, help: String.LocalizationValue,
        isProminent: Bool = false, action: @escaping () -> Void
    ) -> some View {
        let label = String(localized: title)
        return Button(action: action) {
            PixelText(string: label, color: Color(hex: isProminent ? 0xffdc66 : 0xfdf6e3))
                .padding(.horizontal, 3 * pixelUnit)
                .frame(height: 11 * pixelUnit)
                .background { PixelFrame() }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(String(localized: help))
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func options(for kind: AnnotationTool) -> some View {
        if kind.hasColor {
            HStack(spacing: pixelUnit) {
                ForEach(AnnotationColor.allCases, id: \.self) { color in
                    swatch(color)
                }
            }
        }
        switch kind {
        case .arrow, .line, .rectangle:
            slider("粗細", \.width, 1...24)
            HStack(spacing: pixelUnit) {
                ForEach(LineDash.allCases, id: \.self) { dash in
                    choice(dash.title, isSelected: model.style.dash == dash, rows: dash.icon) {
                        model.restyle { $0.dash = dash }
                    }
                }
            }
        case .highlight: slider("粗細", \.width, 8...40)
        case .step: slider("大小", \.size, 18...64)
        case .text:
            fontButton
            slider("字級", \.size, 12...96)
            HStack(spacing: pixelUnit) {
                ForEach(TextAlign.allCases, id: \.self) { alignment in
                    choice(alignment.title, isSelected: model.style.alignment == alignment, rows: alignment.icon) {
                        model.restyle { $0.alignment = alignment }
                    }
                }
            }
            HStack(spacing: pixelUnit) {
                choice(String(localized: "白色底色"), isSelected: model.style.hasBackground, rows: Self.backgroundIcon) {
                    model.restyle { $0.hasBackground.toggle() }
                }
                choice(String(localized: "文字框線"), isSelected: model.style.hasBorder, rows: Self.borderIcon) {
                    model.restyle { $0.hasBorder.toggle() }
                }
            }
        case .emoji:
            HStack(spacing: pixelUnit) {
                ForEach(emojiChoices, id: \.self) { symbol in
                    emojiChoice(symbol)
                }
            }
            slider("大小", \.size, Annotation.emojiSizes)
        case .spotlight: PixelText(string: String(localized: "拖曳框出要打亮的範圍"))
        case .mosaic: PixelText(string: String(localized: "拖曳框出要遮蔽的範圍"))
        case .select: PixelText(string: String(localized: "點選標註即可移動或修改"))
        case .image:
            Button(action: onSwapBase) {
                PixelText(string: String(localized: "交換底圖"))
                    .padding(.horizontal, 3 * pixelUnit)
                    .frame(height: 11 * pixelUnit)
                    .background { PixelFrame() }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("這張變成底圖，原本的底圖連同標註變成子畫面")
            .accessibilityLabel("交換底圖")
            PixelText(string: String(localized: "拖曳角落縮放"))
        }
    }

    private func swatch(_ color: AnnotationColor) -> some View {
        choice(
            color.title, isSelected: model.style.color == color, rows: Self.gem,
            palette: PixelPalette(accent: Color(cgColor: color.cgColor))
        ) {
            if model.activeKind == .text, onTextColor(color) { return }
            model.restyle { $0.color = color }
        }
    }

    /// 單選圖示；選取時加白色像素框。
    private func choice(
        _ title: String, isSelected: Bool, rows: [String], palette: PixelPalette = PixelPalette(),
        _ perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            PixelSprite(rows: rows, palette: palette)
                .frame(width: 9 * pixelUnit, height: 9 * pixelUnit)
                .background { if isSelected { PixelFrame() } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// 系統彩色 emoji，選取框與 `choice` 相同。
    private func emojiChoice(_ symbol: String) -> some View {
        let isSelected = model.style.emoji == symbol
        return Button { model.restyle { $0.emoji = symbol } } label: {
            Text(symbol)
                .font(.system(size: 6 * pixelUnit))
                .frame(width: 9 * pixelUnit, height: 9 * pixelUnit)
                .background { if isSelected { PixelFrame() } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(symbol)
        .accessibilityLabel(symbol)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func slider(
        _ title: String.LocalizationValue, _ keyPath: WritableKeyPath<ToolStyle, CGFloat>, _ range: ClosedRange<CGFloat>
    ) -> some View {
        PixelSlider(title: String(localized: title), value: model.style[keyPath: keyPath], range: range) { value, isFinal in
            model.restyle(isFinal: isFinal) { $0[keyPath: keyPath] = value }
        }
    }

    private var fontButton: some View {
        let family = model.style.fontFamily
        let name = family.map(FontMenu.displayName) ?? FontMenu.systemName
        return Button {
            FontMenu.show(current: family) { chosen in model.restyle { $0.fontFamily = chosen } }
        } label: {
            PixelText(string: (name.count > 10 ? name.prefix(9) + "…" : name) + " ▼")
                .padding(.horizontal, 3 * pixelUnit)
                .frame(height: 11 * pixelUnit)
                .background { PixelFrame() }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("字型")
        .accessibilityLabel("字型")
        .accessibilityValue(name)
    }

    private var penBox: some View {
        HStack(alignment: .bottom, spacing: 3 * pixelUnit) {
            pens
            HStack(spacing: pixelUnit) {
                action("裁剪", Self.cropIcon, "⌥C", isProminent: model.isCropping, onToggleCrop)
                    .accessibilityAddTraits(model.isCropping ? .isSelected : [])
                action("圖層", Self.layersIcon, isProminent: model.showsLayers, onToggleLayers)
                    .accessibilityAddTraits(model.showsLayers ? .isSelected : [])
                action("貼上暫存截圖", Self.pasteIcon, "⌘V", onPaste).disabled(model.stash == nil)
                action("復原", Self.undoIcon, "⌘Z", isCapRaised: true, onUndo)
                    .disabled(!model.history.canUndo && !model.hasUnsavedCropDraft)
                action("重做", Self.undoIcon.map { String($0.reversed()) }, "⌘⇧Z", onRedo)
                    .disabled(!model.history.canRedo)
                action("放棄", Self.closeIcon, "⌘W", isCapRaised: true, onDiscard)
                // 最右邊的鍵帽靠右，不超出筆盒被裁掉。
                action("複製", Self.checkIcon, "Return", keyCap: "⌥S", capAlignment: .topTrailing,
                       isProminent: true, onCommit)
            }
            .frame(height: Self.boxHeight)
        }
        .padding(.horizontal, 4 * pixelUnit)
        .padding(.bottom, 2 * pixelUnit)
        .background(alignment: .bottom) {
            PixelWood(isBack: true)
                .frame(height: Self.boxHeight + 2 * pixelUnit)
                // HD-2D 的柔和景深陰影，襯托銳利像素。
                .shadow(color: .black.opacity(0.6), radius: 16, y: 10)
        }
    }

    private var pens: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(AnnotationTool.pens, id: \.self) { tool in
                pen(tool)
            }
        }
        // 前緣蓋住道具下段，看起來插在盒裡；點擊仍落在道具上。
        .overlay(alignment: .bottom) {
            ZStack {
                PixelWood().overlay { Self.lamplight }
                HStack(spacing: 0) {
                    ForEach(AnnotationTool.pens, id: \.self) { tool in
                        label(tool).frame(width: Self.slotWidth)
                    }
                }
            }
            .frame(height: Self.lipHeight)
            .padding(.horizontal, -2 * pixelUnit)
            .allowsHitTesting(false)
        }
    }

    private func label(_ tool: AnnotationTool) -> some View {
        let isSelected = !model.isCropping && model.tool == tool
        return HStack(spacing: pixelUnit) {
            if isSelected { PixelSprite(rows: Self.cursor, unit: 2) }
            PixelText(string: tool.title, color: Color(hex: isSelected ? 0xffdc66 : 0xfdf6e3))
        }
        .accessibilityHidden(true)
    }

    private func pen(_ tool: AnnotationTool) -> some View {
        let isSelected = !model.isCropping && model.tool == tool
        let accent = accent(of: tool)
        return Button {
            onSelectTool(tool)
        } label: {
            PenView(tool: tool, accent: isSelected ? accent : nil)
                .brightness(isSelected ? 0 : -0.08)
                .background { if isSelected { Glow(color: accent) } }
                .overlay { if isSelected { Sparkles() } }
                .offset(y: isSelected ? -Self.lift : 0)
                .frame(width: Self.slotWidth, height: PenView.size.height + Self.lift, alignment: .bottom)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            if model.showsShortcuts, let index = AnnotationTool.pens.firstIndex(of: tool) {
                KeyCap(text: "⌥\((index + 1) % 10)").offset(y: isSelected ? -Self.lift : 0)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isSelected)
        .help(tool.title)
        .accessibilityLabel(tool.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func accent(of tool: AnnotationTool) -> Color {
        // 沒有顏色的工具以固定光色表示。
        switch tool {
        case .select: Color(hex: 0xffdc66)
        case .spotlight: Color(hex: 0xffb84d)
        case .mosaic: Color(hex: 0x9fd8ff)
        case .emoji: Color(hex: 0xff9ec7)
        default:
            Color(cgColor: (model.activeKind == tool ? model.style : model.style(of: tool)).color.cgColor)
        }
    }

    private func action(
        _ title: String.LocalizationValue, _ icon: [String], _ shortcut: String? = nil, keyCap: String? = nil,
        isCapRaised: Bool = false, capAlignment: Alignment = .top, isProminent: Bool = false, _ perform: @escaping () -> Void
    ) -> some View {
        let title = String(localized: title)
        return Button(action: perform) { PixelSprite(rows: icon) }
            .buttonStyle(PixelButtonStyle(isProminent: isProminent))
            .overlay(alignment: capAlignment) {
                if model.showsShortcuts, let cap = keyCap ?? shortcut {
                    // 鍵帽比按鈕寬，相鄰的上下交錯才不重疊。
                    KeyCap(text: cap).fixedSize().offset(y: (isCapRaised ? -23 : -12) * pixelUnit)
                }
            }
            .help(shortcut.map { String(localized: "\(title)（\($0)）") } ?? title)
            .accessibilityLabel(title)
    }

    /// 上方暖光、下方壓暗。
    private static var lamplight: some View {
        LinearGradient(
            colors: [Color(hex: 0xffc978).opacity(0.5), .clear, .black.opacity(0.45)],
            startPoint: .top, endPoint: .bottom)
            .blendMode(.softLight)
    }

    static let gem = [
        ".........",
        "...kkk...",
        "..khhak..",
        ".khwaaak.",
        ".khaaask.",
        ".kaaassk.",
        "..kassk..",
        "...kkk...",
        ".........",
    ]
    private static let backgroundIcon = [
        ".........",
        ".wwwwwww.",
        ".wwwwwww.",
        ".ww.k.ww.",
        ".w.k.k.w.",
        ".w.kkk.w.",
        ".w.k.k.w.",
        ".wwwwwww.",
        ".........",
    ]
    private static let borderIcon = [
        ".........",
        ".yyyyyyy.",
        ".y.....y.",
        ".y..w..y.",
        ".y.w.w.y.",
        ".y.www.y.",
        ".y.w.w.y.",
        ".yyyyyyy.",
        ".........",
    ]
    private static let cursor = ["w...", "ww..", "www.", "wwww", "www.", "ww..", "w..."]
    private static let cropIcon = [
        ".w.....",
        "wwwwww.",
        ".w...w.",
        ".w...w.",
        ".w...w.",
        ".wwwwww",
        ".....w.",
    ]
    private static let layersIcon = [
        "wwwww..",
        "w...w..",
        "w.wwwww",
        "w.w...w",
        "www...w",
        "..w...w",
        "..wwwww",
    ]
    /// 大框裡疊一張小圖。
    private static let pasteIcon = [
        "wwwwwww",
        "w.....w",
        "w.....w",
        "w..wwww",
        "w..wyyw",
        "w..wyyw",
        "wwwwwww",
    ]
    private static let undoIcon = [
        "..w....",
        ".ww....",
        "wwwwww.",
        ".ww..ww",
        "..w...w",
        ".....ww",
        "..wwww.",
    ]
    static let closeIcon = [
        "w.....w",
        "ww...ww",
        ".ww.ww.",
        "..www..",
        ".ww.ww.",
        "ww...ww",
        "w.....w",
    ]
    private static let checkIcon = [
        ".......",
        "......w",
        ".....ww",
        "w...ww.",
        "ww.ww..",
        ".www...",
        "..w....",
    ]
}

/// 單層像素框，用於選取狀態與下拉按鈕。
struct PixelFrame: View {
    var body: some View {
        ZStack {
            PixelRectShape(notch: 1).fill(Color(hex: 0xfdf6e3))
            PixelRectShape(notch: 1).fill(Color(hex: 0x1b1226)).padding(pixelUnit)
        }
    }
}

/// 像素滑桿：拖曳中即時預覽，放開才成為一個復原步驟。
private struct PixelSlider: View {
    private static let width = 40 * pixelUnit

    let title: String
    let value: CGFloat
    let range: ClosedRange<CGFloat>
    let onChange: (CGFloat, Bool) -> Void

    var body: some View {
        let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        let knob = (fraction * (Self.width - 3 * pixelUnit) / pixelUnit).rounded() * pixelUnit
        HStack(spacing: 2 * pixelUnit) {
            PixelText(string: title).accessibilityHidden(true)
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(hex: 0x454d68)).frame(height: 2 * pixelUnit)
                Rectangle().fill(Color(hex: 0xffdc66)).frame(width: knob, height: 2 * pixelUnit)
                PixelFrame()
                    .frame(width: 3 * pixelUnit, height: 9 * pixelUnit)
                    .offset(x: knob)
            }
            .frame(width: Self.width, height: 11 * pixelUnit)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { onChange(value(at: $0.location.x), false) }
                .onEnded { onChange(value(at: $0.location.x), true) })
            .help(title)
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityValue("\(Int(value))")
            PixelText(string: "\(Int(value))")
                .frame(width: 12 * pixelUnit, alignment: .leading)
                .accessibilityHidden(true)
        }
    }

    private func value(at x: CGFloat) -> CGFloat {
        let fraction = min(max(x / Self.width, 0), 1)
        return (range.lowerBound + fraction * (range.upperBound - range.lowerBound)).rounded()
    }
}

/// 系統的下拉選單，列出本機字型。
private final class FontMenu: NSObject {
    static let systemName = String(localized: "系統字型")
    private let onChoose: (String?) -> Void

    private init(onChoose: @escaping (String?) -> Void) {
        self.onChoose = onChoose
    }

    static func displayName(_ family: String) -> String {
        NSFontManager.shared.localizedName(forFamily: family, face: nil)
    }

    static func show(current: String?, onChoose: @escaping (String?) -> Void) {
        let target = FontMenu(onChoose: onChoose)
        let menu = NSMenu()
        let families: [String?] = [nil] + NSFontManager.shared.availableFontFamilies
        for family in families {
            let item = NSMenuItem(
                title: family.map(displayName) ?? systemName, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = target
            item.representedObject = family
            item.state = family == current ? .on : .off
            menu.addItem(item)
        }
        // 顯示期間阻塞，`target` 因此存活到選完。
        withExtendedLifetime(target) {
            _ = menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    @objc private func choose(_ item: NSMenuItem) {
        onChoose(item.representedObject as? String)
    }
}

/// 按住 ⌥ 時浮在按鈕上的快捷鍵。
private struct KeyCap: View {
    let text: String

    var body: some View {
        PixelText(string: text)
            .padding(.horizontal, 3 * pixelUnit)
            .frame(height: 11 * pixelUnit)
            .background { PixelFrame() }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 小型像素視窗按鈕；按下時下沉一格。
private struct PixelButtonStyle: ButtonStyle {
    let isProminent: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 15 * pixelUnit, height: 15 * pixelUnit)
            .background {
                if isProminent {
                    PixelWindow(fill: [Color(hex: 0xe8a52f), Color(hex: 0x9a5414)])
                } else {
                    PixelWindow()
                }
            }
            .opacity(isEnabled ? 1 : 0.4)
            .offset(y: configuration.isPressed ? pixelUnit : 0)
            .contentShape(.rect)
    }
}

/// 選取道具背後的光暈。
private struct Glow: View {
    let color: Color

    var body: some View {
        Ellipse()
            .fill(RadialGradient(
                colors: [color.opacity(0.75), .clear], center: .center, startRadius: 0, endRadius: 15 * pixelUnit))
            .frame(width: 30 * pixelUnit, height: 40 * pixelUnit)
            .offset(y: -6 * pixelUnit)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }
}

/// 選取道具周圍閃爍的星點。
private struct Sparkles: View {
    /// (x, y, 相位)，座標以像素格計、相對道具左上角。
    private static let stars: [(Int, Int, Int)] = [(-2, 5, 0), (15, 2, 3), (17, 15, 5), (-3, 19, 2), (13, -3, 6)]
    private static let frames = 8

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.16)) { timeline in
            let tick = reduceMotion ? 0 : Int(timeline.date.timeIntervalSinceReferenceDate / 0.16)
            Canvas { context, _ in
                for (x, y, phase) in Self.stars {
                    // 每顆星依序：熄滅 → 點 → 十字 → 點。
                    let stage = (tick + phase) % Self.frames
                    guard stage < 3 else { continue }
                    let u = pixelUnit
                    let center = CGPoint(x: CGFloat(x + 4) * u, y: CGFloat(y + 4) * u)
                    var cells = [(0, 0)]
                    if stage == 1 { cells += [(-1, 0), (1, 0), (0, -1), (0, 1)] }
                    for (dx, dy) in cells {
                        context.fill(
                            Path(CGRect(x: center.x + CGFloat(dx) * u, y: center.y + CGFloat(dy) * u, width: u, height: u)),
                            with: .color(Color(hex: 0xfff6c8)))
                    }
                }
            }
            .padding(-4 * pixelUnit)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension LineDash {
    var title: String {
        switch self {
        case .solid: String(localized: "實線")
        case .dashed: String(localized: "虛線")
        case .dotted: String(localized: "點線")
        }
    }

    var icon: [String] {
        let middle = switch self {
        case .solid: "yyyyyyy"
        case .dashed: "yyy.yyy"
        case .dotted: "y.y.y.y"
        }
        let blank = "......."
        // 點線只有一列才看得出是圓點。
        return [blank, blank, blank, middle, self == .dotted ? blank : middle, blank, blank]
    }
}

private extension TextAlign {
    var title: String {
        switch self {
        case .left: String(localized: "靠左")
        case .center: String(localized: "置中")
        case .right: String(localized: "靠右")
        }
    }

    /// 長短交錯的四行，短行依對齊方式貼邊。
    var icon: [String] {
        let short = switch self {
        case .left: "wwww..."
        case .center: ".wwwww."
        case .right: "...wwww"
        }
        let blank = "......."
        return [blank, "wwwwwww", blank, short, blank, "wwwwwww", blank, short, blank].map { ".\($0)." }
    }
}

private extension AnnotationColor {
    var title: String {
        switch self {
        case .red: String(localized: "紅色")
        case .yellow: String(localized: "黃色")
        case .green: String(localized: "綠色")
        case .blue: String(localized: "藍色")
        }
    }
}
