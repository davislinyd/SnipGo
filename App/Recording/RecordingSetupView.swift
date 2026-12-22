import Observation
import SnipGoCore
import SwiftUI

extension RecordingOptions {
    private static let defaultsKey = "recordingOptions"

    static var saved: RecordingOptions {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let options = try? JSONDecoder().decode(RecordingOptions.self, from: data)
        else { return RecordingOptions() }
        return options
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.defaultsKey)
    }
}

extension AspectRatio {
    var title: String {
        switch self {
        case .free: String(localized: "任意")
        case .wide: "16:9"
        case .standard: "4:3"
        case .square: "1:1"
        }
    }
}

extension WatermarkDirection {
    var symbol: String {
        switch self {
        case .rising: "↗"
        case .horizontal: "→"
        case .falling: "↘"
        }
    }

    var title: String {
        switch self {
        case .rising: String(localized: "往上斜")
        case .horizontal: String(localized: "水平")
        case .falling: String(localized: "往下斜")
        }
    }
}

@Observable
final class RecordingSetupModel {
    var options: RecordingOptions {
        didSet { onChange?() }
    }
    /// 依目前範圍與格式算出的輸出像素尺寸。
    var outputSize = CGSize.zero
    @ObservationIgnored var onChange: (() -> Void)?

    init(options: RecordingOptions) {
        self.options = options
    }
}

/// 錄影前的設定面板，疊在框選畫面上、選取範圍旁。
struct RecordingSetupView: View {
    @Bindable var model: RecordingSetupModel
    let onStart: () -> Void
    let onCancel: () -> Void
    /// 浮水印輸入框按 Return：結束輸入，之後的 Return 才開始錄影。
    let onEndEditing: () -> Void

    private var watermark: Binding<Watermark> { $model.options.watermark }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(.red).frame(width: 8, height: 8)
                Text("錄影").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                let size = "\(Int(model.outputSize.width)) × \(Int(model.outputSize.height))"
                Text(size)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("輸出尺寸")
                    .accessibilityValue(size)
            }
            row("格式") {
                SegmentGroup {
                    ForEach(VideoFormat.allCases, id: \.self) { format in
                        OptionButton(format.fileExtension.uppercased(), isSelected: model.options.format == format) {
                            model.options.format = format
                        }
                    }
                }
                Spacer(minLength: 8)
                Text("FPS").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
                SegmentGroup {
                    ForEach(model.options.format.frameRates, id: \.self) { rate in
                        OptionButton("\(rate)", isSelected: model.options.frameRate == rate) {
                            model.options.frameRate = rate
                        }
                    }
                }
            }
            row("比例") {
                SegmentGroup {
                    ForEach(AspectRatio.allCases, id: \.self) { ratio in
                        OptionButton(ratio.title, isSelected: model.options.aspectRatio == ratio) {
                            model.options.aspectRatio = ratio
                        }
                    }
                }
            }
            row("浮水印") {
                Toggle("浮水印", isOn: watermark.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                TextField("浮水印文字", text: watermark.text)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .disabled(!model.options.watermark.isEnabled)
                    .onSubmit(onEndEditing)
            }
            row("方向") {
                SegmentGroup {
                    ForEach(WatermarkDirection.allCases, id: \.self) { direction in
                        OptionButton(direction.symbol, isSelected: model.options.watermark.direction == direction) {
                            model.options.watermark.direction = direction
                        }
                        .accessibilityLabel(direction.title)
                        .help(direction.title)
                    }
                }
                Spacer(minLength: 8)
                Text("透明度").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
                Slider(value: watermark.opacity, in: 0.1...1)
                    .controlSize(.mini)
                    .frame(width: 80)
                    .accessibilityLabel("浮水印透明度")
            }
            .disabled(!model.options.watermark.isEnabled)
            .opacity(model.options.watermark.isEnabled ? 1 : 0.45)
            Divider()
            HStack {
                Button("取消", action: onCancel)
                    .buttonStyle(.glass)
                    .help("Esc")
                Spacer()
                Button(action: onStart) {
                    Label("開始錄影", systemImage: "record.circle")
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
                .help("↩")
            }
        }
        .padding(14)
        .frame(width: 380)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .onExitCommand(perform: onCancel)
        .fixedSize()
    }

    private func row<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)
            content()
        }
    }
}
