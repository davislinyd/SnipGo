import SnipGoCore
import SwiftUI

struct SpeedDialView: View {
    let session: CaptureSession
    let onAnnotate: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                HStack(spacing: 2) {
                    ForEach(OutputScale.allCases, id: \.self) { scale in
                        OptionButton("\(scale.rawValue)%", isSelected: session.recipe.scale == scale) {
                            session.select(scale)
                        }
                    }
                }
                HStack(spacing: 2) {
                    ForEach(ImageFormat.allCases, id: \.self) { format in
                        OptionButton(format.fileExtension.uppercased(), isSelected: session.recipe.format == format) {
                            session.select(format)
                        }
                    }
                }
                HStack(spacing: 2) {
                    OptionButton("存檔") { session.save() }
                    OptionButton("標註", action: onAnnotate)
                    OptionButton("OCR") { session.recognizeText() }
                }
                Spacer(minLength: 0)
                Button("關閉", systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
            }
            Text(session.status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(10)
        .frame(width: 440, alignment: .leading)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
        .fixedSize()
    }
}

struct OptionButton: View {
    private let title: String
    private let isSelected: Bool
    private let action: () -> Void

    init(_ title: String, isSelected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(
                    isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                    in: .rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
