import SnipGoCore
import SwiftUI

/// 圖層清單：列表由上到下對應畫面由上到下。點選、拖曳改順序或組成群組、顯示或隱藏、鎖定、刪除。
struct LayerPanel: View {
    private static let rowHeight = 12 * pixelUnit
    private static let visibleRows = 8
    /// 固定大小，超過的列用捲動。
    static let size = CGSize(width: 108 * pixelUnit, height: CGFloat(visibleRows) * rowHeight + 24 * pixelUnit)

    /// 清單的一列：群組標題或一個圖層。
    private enum Row: Hashable {
        case group(Int)
        case layer(Int)
    }

    /// 放開的位置：疊到第 n 列，或第 n 列上方的縫隙（n 等於列數時為最下方）。
    private enum Drop: Equatable {
        case onto(Int)
        case gap(Int)
    }

    private struct Drag {
        let row: Row
        var offset: CGFloat
    }

    /// 一列顯示的內容。
    private struct Line {
        var name: String
        var value: String
        var color: AnnotationColor?
        var isHidden: Bool
        var isLocked: Bool
        var isSelected: Bool
        var isMember: Bool
    }

    let model: EditorModel
    let onFinishText: () -> Void
    @State private var drag: Drag?

    var body: some View {
        let rows = rows
        VStack(alignment: .leading, spacing: 2 * pixelUnit) {
            PixelText(string: String(localized: "圖層"), color: Color(hex: 0xffdc66))
            if rows.isEmpty {
                PixelText(string: String(localized: "尚無標註"), color: Color(hex: 0x808aa2))
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element) { index, row in
                            self.row(index, row, in: rows)
                        }
                    }
                }
            }
        }
        .padding(6 * pixelUnit)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background { PixelWindow() }
    }

    /// 由上到下；群組先一列標題，其下是成員。
    private var rows: [Row] {
        var rows: [Row] = []
        var previous: Int?
        for layer in model.items.reversed() {
            if let group = layer.group, group != previous { rows.append(.group(group)) }
            previous = layer.group
            rows.append(.layer(layer.id))
        }
        return rows
    }

    private func line(_ row: Row) -> Line {
        let items = model.items
        let groups = items.groupNumbers
        switch row {
        case .group(let group):
            let isHidden = items.allSatisfy { $0.group != group || $0.isHidden }
            let isLocked = items.allSatisfy { $0.group != group || $0.isLocked }
            let name = String(localized: "群組 \(groups[group] ?? 0)")
            var value = name
            if isHidden { value = String(localized: "\(value)（隱藏）") }
            if isLocked { value = String(localized: "\(value)（鎖定）") }
            return Line(
                name: name, value: value, isHidden: isHidden, isLocked: isLocked,
                isSelected: model.selectedGroup == group, isMember: false)
        case .layer(let id):
            guard let index = items.firstIndex(where: { $0.id == id }) else {
                return Line(name: "", value: "", isHidden: true, isLocked: false, isSelected: false, isMember: false)
            }
            let layer = items[index]
            let name = layer.annotation.layerName(number: items.layerNumbers[id])
            var value = name
            if let group = layer.group { value = String(localized: "\(value)（群組 \(groups[group] ?? 0)）") }
            if layer.isHidden { value = String(localized: "\(value)（隱藏）") }
            if layer.isLocked { value = String(localized: "\(value)（鎖定）") }
            return Line(
                name: name, value: value, color: layer.annotation.layerColor, isHidden: layer.isHidden,
                isLocked: layer.isLocked, isSelected: model.selection == index, isMember: layer.group != nil)
        }
    }

    private func row(_ index: Int, _ row: Row, in rows: [Row]) -> some View {
        let line = line(row)
        let ink = Color(hex: line.isHidden ? 0x808aa2 : line.isSelected ? 0xffdc66 : 0xfdf6e3)
        let drop = drag.flatMap { self.drop($0, in: rows)?.drop }
        let edge: Alignment? = drop == .gap(index) ? .top : drop == .gap(index + 1) && index == rows.count - 1 ? .bottom : nil
        let isDragged = drag.map { $0.row == row || $0.row == .group(group(of: row) ?? -1) } ?? false
        return HStack(spacing: pixelUnit) {
            icon("圖層 \(index + 1) 顯示切換", line.isHidden ? Self.eyeClosed : Self.eye) {
                act(row, group: model.toggleGroupVisibility, layer: model.toggleVisibility)
            }
            icon("圖層 \(index + 1) 鎖定切換", line.isLocked ? Self.locked : Self.unlocked) {
                act(row, group: model.toggleGroupLock, layer: model.toggleLock)
            }
            HStack(spacing: pixelUnit) {
                if line.isMember { Color.clear.frame(width: 4 * pixelUnit) }
                // 群組標題不留寶石欄，成員才看得出縮排。
                if case .layer = row {
                    ZStack {
                        if let color = line.color {
                            PixelSprite(rows: ToolDock.gem, palette: PixelPalette(accent: Color(cgColor: color.cgColor)))
                        }
                    }
                    .frame(width: 9 * pixelUnit)
                }
                PixelText(string: line.name, color: ink)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(reorder(row, in: rows))
            .accessibilityElement()
            .accessibilityLabel("圖層 \(index + 1)")
            .accessibilityValue(line.value)
            .accessibilityAddTraits(line.isSelected ? [.isButton, .isSelected] : .isButton)
            // 鎖定的圖層不能刪除。
            icon("圖層 \(index + 1) 刪除", ToolDock.closeIcon) {
                act(row, group: model.removeGroup, layer: model.removeLayer)
            }
            .disabled(line.isLocked)
            .opacity(line.isLocked ? 0.3 : 1)
        }
        .frame(height: Self.rowHeight)
        .background { if line.isSelected { PixelFrame() } }
        .overlay {
            if drop == .onto(index) {
                PixelRectShape(notch: 1).stroke(Color(hex: 0xffdc66), lineWidth: pixelUnit)
            }
        }
        .overlay(alignment: edge ?? .top) {
            if edge != nil { Rectangle().fill(Color(hex: 0xffdc66)).frame(height: pixelUnit) }
        }
        .offset(y: isDragged ? drag?.offset ?? 0 : 0)
        .zIndex(isDragged ? 1 : 0)
    }

    private func icon(_ title: LocalizedStringKey, _ rows: [String], _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            PixelSprite(rows: rows)
                .frame(width: 11 * pixelUnit, height: Self.rowHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    /// 輸入中的文字先成為圖層，之後用編號找位置才不會對錯列。
    private func act(_ row: Row, group: (Int) -> Void, layer: (Int) -> Void) {
        onFinishText()
        switch row {
        case .group(let id): group(id)
        case .layer(let id): if let index = model.items.firstIndex(where: { $0.id == id }) { layer(index) }
        }
    }

    private func group(of row: Row) -> Int? {
        switch row {
        case .group(let group): group
        case .layer(let id): model.items.first { $0.id == id }?.group
        }
    }

    /// 只有圖層列算成員；群組標題上方的縫隙在群組外。
    private func memberGroup(_ row: Row) -> Int? {
        if case .layer = row { group(of: row) } else { nil }
    }

    /// 第 `index` 列起第一個不在 `skipping` 中的圖層；放在它正上方。
    private func anchor(at index: Int, in rows: [Row], skipping: Set<Int>) -> Int? {
        rows[min(index, rows.count)...].lazy.compactMap { row -> Int? in
            if case .layer(let id) = row, !skipping.contains(id) { id } else { nil }
        }.first
    }

    /// 沒有拖動就是點選。
    private func reorder(_ row: Row, in rows: [Row]) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { drag = Drag(row: row, offset: $0.translation.height) }
            .onEnded { value in
                defer { drag = nil }
                guard Geometry.isDrag(from: .zero, to: CGPoint(x: 0, y: value.translation.height)) else {
                    return act(row, group: model.selectGroup, layer: model.selectLayer)
                }
                guard let result = drop(Drag(row: row, offset: value.translation.height), in: rows) else { return }
                onFinishText()
                model.changeLayers(result.change)
            }
    }

    /// 列中央一半是疊到該列（組成或加入群組），上下各四分之一是列間縫隙（改順序，縫隙在群組內則加入、在外則移出）。
    /// 整組拖曳只改順序，不插進其他群組中間。放開後清單沒有改變時為 nil。
    private func drop(
        _ drag: Drag, in rows: [Row]
    ) -> (drop: Drop, change: (inout [AnnotationLayer]) -> Void)? {
        guard let from = rows.firstIndex(of: drag.row) else { return nil }
        let position = min(max(CGFloat(from) + 0.5 + drag.offset / Self.rowHeight, 0), CGFloat(rows.count))
        let index = min(Int(position), rows.count - 1)
        let fraction = position - CGFloat(index)
        let gap = fraction < 0.5 ? index : index + 1
        let above = gap > 0 ? group(of: rows[gap - 1]) : nil
        let below = gap < rows.count ? memberGroup(rows[gap]) : nil
        let result: (drop: Drop, change: (inout [AnnotationLayer]) -> Void)
        switch drag.row {
        case .layer(let id):
            if index != from, (0.25...0.75).contains(fraction),
               let target = anchor(at: index, in: rows, skipping: [id]) {
                result = (.onto(index), { $0.join(id, onto: target) })
            } else {
                let anchor = anchor(at: gap, in: rows, skipping: [id])
                let group = above == below ? above : nil
                result = (.gap(gap), { $0.move([id], above: anchor, group: group) })
            }
        case .group(let group):
            let members = model.items.filter { $0.group == group }.map(\.id)
            var anchor = anchor(at: gap, in: rows, skipping: Set(members))
            if let other = above, other == below, other != group,
               let top = model.items.last(where: { $0.group == other }) {
                anchor = top.id
            }
            result = (.gap(gap), { $0.move(members, above: anchor, group: group) })
        }
        var changed = model.items
        result.change(&changed)
        changed.dissolveLoneGroups()
        return changed == model.items ? nil : result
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
    /// 未鎖定時是暗色的開鎖，不搶眼。
    private static let unlocked = [
        "..ddd..",
        ".d...d.",
        ".d.....",
        "ddddddd",
        "ddd.ddd",
        "ddd.ddd",
        "ddddddd",
    ]
    private static let locked = [
        "..www..",
        ".w...w.",
        ".w...w.",
        "wwwwwww",
        "www.www",
        "www.www",
        "wwwwwww",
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

    /// 群組依建立順序編號。
    var groupNumbers: [Int: Int] {
        Dictionary(uniqueKeysWithValues: Set(compactMap(\.group)).sorted().enumerated().map { ($0.element, $0.offset + 1) })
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
        case .spotlight, .emoji, .mosaic, .image: nil
        }
    }
}
