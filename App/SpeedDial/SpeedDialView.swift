import SnipGoCore
import SwiftUI

/// 縮圖卡片：預覽、狀態、輸出設定與動作。
struct SpeedDialView: View {
    private static let width: CGFloat = 280
    private static let thumbnailSize = CGSize(width: 256, height: 150)

    let session: CaptureSession
    let onCrop: () -> Void
    let onAnnotate: () -> Void
    let onEditText: () -> Void
    /// 暫存含標註的結果，供貼到下一張截圖。
    let onStash: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            preview
            StatusRow(status: session.status, onEditText: session.recognizedText == nil ? nil : onEditText)
            HStack {
                SegmentGroup {
                    ForEach(Array(OutputScale.allCases.enumerated()), id: \.element) { index, scale in
                        OptionButton("\(scale.rawValue)%", isSelected: session.recipe.scale == scale) {
                            session.select(scale)
                        }
                        .help("⌥\(index + 1)")
                    }
                }
                Spacer(minLength: 0)
                SegmentGroup {
                    ForEach(ImageFormat.allCases, id: \.self) { format in
                        OptionButton(format.fileExtension.uppercased(), isSelected: session.recipe.format == format) {
                            session.select(format)
                        }
                        .help(format == .png ? "⌥P" : "⌥J")
                    }
                }
            }
            Divider()
            HStack(spacing: 2) {
                ActionButton("存檔", systemImage: "square.and.arrow.down", shortcut: "⌥S") { session.save() }
                ActionButton("裁剪", systemImage: "crop", shortcut: "⌥C", action: onCrop)
                ActionButton("標註", systemImage: "pencil.tip.crop.circle", shortcut: "⌥A", action: onAnnotate)
                ActionButton("OCR", systemImage: "text.viewfinder", shortcut: "⌥O") { session.recognizeText() }
                ActionButton("暫存", systemImage: "rectangle.on.rectangle", shortcut: "⌥K", action: onStash)
            }
        }
        .padding(12)
        .frame(width: Self.width)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .fixedSize()
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.5))
            if let thumbnail = session.thumbnail {
                // 小圖不放大，最多顯示螢幕上的原尺寸。
                Image(thumbnail, scale: 1, label: Text("截圖縮圖"))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(
                        maxWidth: CGFloat(thumbnail.width) / session.unit,
                        maxHeight: CGFloat(thumbnail.height) / session.unit)
                    .clipShape(.rect(cornerRadius: 6))
                    .padding(6)
            }
        }
        .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("關閉")
            .help("⌥W")
            .padding(6)
        }
    }
}

struct StatusRow: View {
    let status: SessionStatus?
    /// 有可編輯的辨識文字時才提供。
    let onEditText: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            switch status?.kind {
            case .success: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .progress: ProgressView().controlSize(.small)
            case .info: Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
            case .failure: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case nil: EmptyView()
            }
            Text(status?.message ?? "")
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(status?.message ?? "")
            if let onEditText {
                OptionButton(String(localized: "編輯文字"), action: onEditText)
                    .background(.quaternary, in: .capsule)
                    .help("⌥E")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 18)
    }
}

struct SegmentGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 2) { content }
            .padding(2)
            .background(.quaternary, in: .capsule)
    }
}

/// 分段選項。不用系統 segmented 控制項：面板不會成為 key，系統控制項會呈現停用外觀。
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
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(height: 22)
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ActionButton: View {
    private let title: String
    private let systemImage: String
    private let shortcut: String
    private let action: () -> Void
    @State private var isHovering = false

    init(_ title: String.LocalizationValue, systemImage: String, shortcut: String, action: @escaping () -> Void) {
        self.title = String(localized: title)
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .medium))
                    .frame(height: 22)
                Text(title).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.85)
                Text(shortcut).font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(isHovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(title)
    }
}
