import SnipGoCore
import SwiftUI

struct EditorToolbar: View {
    let model: EditorModel
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onCommit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 2) {
                ForEach(AnnotationTool.allCases, id: \.self) { tool in
                    OptionButton(tool.title, isSelected: model.tool == tool) { model.tool = tool }
                }
            }
            HStack(spacing: 6) {
                ForEach(AnnotationColor.allCases, id: \.self) { color in
                    Button { model.color = color } label: {
                        Circle()
                            .fill(Color(cgColor: color.cgColor))
                            .frame(width: 16, height: 16)
                            .padding(2)
                            .overlay(Circle().stroke(.primary, lineWidth: model.color == color ? 2 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(color.title)
                    .accessibilityAddTraits(model.color == color ? .isSelected : [])
                }
            }
            HStack(spacing: 2) {
                OptionButton("復原", action: onUndo).disabled(!model.history.canUndo)
                OptionButton("重做", action: onRedo).disabled(!model.history.canRedo)
            }
            Spacer(minLength: 0)
            Text(model.status)
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(1)
            OptionButton("複製", isSelected: true, action: onCommit)
        }
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
    }
}

private extension AnnotationColor {
    var title: String {
        switch self {
        case .red: "紅色"
        case .yellow: "黃色"
        case .green: "綠色"
        case .blue: "藍色"
        }
    }
}
