import SnipGoCore
import SwiftUI

/// 圖層清單：列表由上到下對應畫面由上到下。點選、拖曳改順序、顯示或隱藏、刪除。
struct LayerPanel: View {
    private static let rowHeight = 12 * pixelUnit
    private static let visibleRows = 8
    /// 固定大小，超過的列用捲動。
    static let size = CGSize(width: 96 * pixelUnit, height: CGFloat(visibleRows) * rowHeight + 24 * pixelUnit)

    private struct Drag {
        let id: Int
        var offset: CGFloat
    }

    let model: EditorModel
    let onFinishText: () -> Void
    @State private var drag: Drag?

    var body: some View {
        let layers = Array(model.items.reversed())
        let numbers = model.items.layerNumbers
        VStack(alignment: .leading, spacing: 2 * pixelUnit) {
            PixelText(string: "圖層", color: Color(hex: 0xffdc66))
            if layers.isEmpty {
                PixelText(string: "尚無標註", color: Color(hex: 0x808aa2))
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(layers.enumerated()), id: \.element.id) { row, layer in
                            self.row(row, layer, name: layer.annotation.layerName(number: numbers[layer.id]), in: layers)
                        }
                    }
                }
            }
        }
        .padding(6 * pixelUnit)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background { PixelWindow() }
    }

    private func row(_ row: Int, _ layer: AnnotationLayer, name: String, in layers: [AnnotationLayer]) -> some View {
        let isSelected = model.selection.map { model.items.indices.contains($0) && model.items[$0].id == layer.id } ?? false
        let ink = Color(hex: layer.isHidden ? 0x808aa2 : isSelected ? 0xffdc66 : 0xfdf6e3)
        return HStack(spacing: pixelUnit) {
            icon("圖層 \(row + 1) 顯示切換", layer.isHidden ? Self.eyeClosed : Self.eye) {
                perform(on: layer.id) { model.toggleVisibility(at: $0) }
            }
            HStack(spacing: pixelUnit) {
                ZStack {
                    if let color = layer.annotation.layerColor {
                        PixelSprite(rows: ToolDock.gem, palette: PixelPalette(accent: Color(cgColor: color.cgColor)))
                    }
                }
                .frame(width: 9 * pixelUnit)
                PixelText(string: name, color: ink)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(reorder(layer.id, in: layers))
            .accessibilityElement()
            .accessibilityLabel("圖層 \(row + 1)")
            .accessibilityValue(layer.isHidden ? "\(name)（隱藏）" : name)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            icon("圖層 \(row + 1) 刪除", ToolDock.closeIcon) {
                perform(on: layer.id) { model.removeLayer(at: $0) }
            }
        }
        .frame(height: Self.rowHeight)
        .background { if isSelected { PixelFrame() } }
        .overlay(alignment: insertionEdge(at: row, in: layers) ?? .top) {
            if insertionEdge(at: row, in: layers) != nil {
                Rectangle().fill(Color(hex: 0xffdc66)).frame(height: pixelUnit)
            }
        }
        .offset(y: drag?.id == layer.id ? drag?.offset ?? 0 : 0)
        .zIndex(drag?.id == layer.id ? 1 : 0)
    }

    private func icon(_ title: String, _ rows: [String], _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            PixelSprite(rows: rows)
                .frame(width: 11 * pixelUnit, height: Self.rowHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    /// 輸入中的文字先成為圖層，之後用編號找位置才不會對錯列。
    private func perform(on id: Int, _ action: (Int) -> Void) {
        onFinishText()
        if let index = model.items.firstIndex(where: { $0.id == id }) { action(index) }
    }

    /// 沒有拖動就是點選。
    private func reorder(_ id: Int, in layers: [AnnotationLayer]) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { drag = Drag(id: id, offset: $0.translation.height) }
            .onEnded { value in
                defer { drag = nil }
                guard Geometry.isDrag(from: .zero, to: CGPoint(x: 0, y: value.translation.height)) else {
                    return perform(on: id) { model.selectLayer(at: $0) }
                }
                guard let from = layers.firstIndex(where: { $0.id == id }) else { return }
                let target = target(from: from, offset: value.translation.height, count: layers.count)
                // 清單第 n 列是陣列倒數第 n 個。
                let targetID = layers[target].id
                perform(on: id) { source in
                    guard let destination = model.items.firstIndex(where: { $0.id == targetID }) else { return }
                    model.moveLayer(from: source, to: destination)
                }
            }
    }

    private func target(from row: Int, offset: CGFloat, count: Int) -> Int {
        min(max(row + Int((offset / Self.rowHeight).rounded()), 0), count - 1)
    }

    /// 拖曳中在放開後的落點畫線。
    private func insertionEdge(at row: Int, in layers: [AnnotationLayer]) -> Alignment? {
        guard let drag, let from = layers.firstIndex(where: { $0.id == drag.id }) else { return nil }
        let target = target(from: from, offset: drag.offset, count: layers.count)
        guard row == target, target != from else { return nil }
        return target < from ? .top : .bottom
    }

    private static let eye = [
        ".......",
        "..www..",
        ".w.w.w.",
        "w.www.w",
        ".w.w.w.",
        "..www..",
        ".......",
    ]
    private static let eyeClosed = [
        ".......",
        ".......",
        "w.....w",
        ".wwwww.",
        "..w.w..",
        ".......",
        ".......",
    ]
}

private extension [AnnotationLayer] {
    /// 同類圖層依建立順序編號，與編號章一致：改順序不變，刪除後重排。
    var layerNumbers: [Int: Int] {
        Dictionary(grouping: self, by: \.annotation.tool).values.reduce(into: [:]) { result, group in
            for (offset, id) in group.map(\.id).sorted().enumerated() { result[id] = offset + 1 }
        }
    }
}

private extension Annotation {
    func layerName(number: Int?) -> String {
        switch self {
        case .text(let string, _, _, _):
            let flat = string.split(whereSeparator: \.isNewline).joined(separator: " ")
            return flat.count > 5 ? flat.prefix(4) + "…" : flat
        default: return "\(tool.title) \(number ?? 0)"
        }
    }

    var layerColor: AnnotationColor? {
        switch self {
        case .line(_, let style, _), .rectangle(_, let style): style.color
        case .highlight(_, let color, _), .step(_, let color, _): color
        case .text(_, _, let style, _): style.color
        case .spotlight, .mosaic, .image: nil
        }
    }
}
