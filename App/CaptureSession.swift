import AppKit
import Observation
import SnipGoCore

struct SessionStatus: Equatable {
    enum Kind { case success, progress, info, failure }
    let kind: Kind
    let message: String
}

/// 一張截圖的原圖與目前輸出設定。由 Speed Dial 或標註畫面持有，兩者都關閉時釋放。
@Observable
final class CaptureSession {
    /// 縮圖的像素上限。
    static let thumbnailLimit = CGSize(width: 512, height: 300)
    /// 編碼超過此時間才顯示「編碼中…」。
    static let progressDelay = Duration.milliseconds(200)

    private(set) var recipe = EditRecipe()
    private(set) var status: SessionStatus?
    private(set) var isRecognizing = false
    /// 最近一次辨識出的文字，供編輯；重新辨識或標註改變時清除。
    private(set) var recognizedText: String?
    /// 含目前標註的預覽；產生中為 nil。
    private(set) var thumbnail: CGImage?
    /// 最近一次複製的延遲進度提示；被更新的複製或 OCR 取代時取消，以免蓋掉它們的狀態。
    private var pendingProgress: Task<Void, Error>?

    let original: CGImage
    let screenScale: CGFloat
    /// 擷取時影像左上角在螢幕上的位置（CG 全域座標，point）。
    let sourceOrigin: CGPoint?
    private let clipboard: ClipboardWriter

    /// 目前的底圖：交換過時是另一張截圖。
    var base: CGImage { recipe.base?.image ?? original }
    /// 底圖的螢幕倍率。
    var unit: CGFloat { recipe.base?.unit ?? screenScale }

    init(original: CGImage, screenScale: CGFloat, sourceOrigin: CGPoint?, clipboard: ClipboardWriter) {
        self.original = original
        self.screenScale = screenScale
        self.sourceOrigin = sourceOrigin
        self.clipboard = clipboard
        refreshThumbnail()
    }

    /// 依目前設定寫入剪貼簿。回傳 nil 代表已被更新的要求取代。
    @discardableResult
    func copy() async throws -> EncodedImage? {
        let recipe = recipe
        // 大圖 PNG 可能要數百毫秒，期間剪貼簿仍是舊內容；短於門檻不顯示，避免狀態列閃爍。
        pendingProgress?.cancel()
        let progress = Task {
            try await Task.sleep(for: Self.progressDelay)
            status = SessionStatus(kind: .progress, message: String(localized: "編碼中…"))
        }
        pendingProgress = progress
        defer { progress.cancel() }
        guard let encoded = try await clipboard.write(original, recipe: recipe, screenScale: screenScale)
        else { return nil }
        let format = recipe.format.fileExtension.uppercased()
        // 尺寸先組成字串，整數插值會被在地化加上千分位。
        let size = "\(encoded.width) × \(encoded.height)"
        status = SessionStatus(kind: .success, message: String(localized: "已複製 \(format) \(size)"))
        return encoded
    }

    func select(_ scale: OutputScale) {
        recipe.scale = scale
        recopy()
    }

    func select(_ format: ImageFormat) {
        recipe.format = format
        recopy()
    }

    /// 套用標註、底圖與裁剪並寫入剪貼簿；寫入失敗時保留原本的內容。
    func apply(_ layers: [AnnotationLayer], base: Backdrop?, crop: CGRect?) async throws {
        let previous = recipe
        // 舊文字可能含新馬賽克要遮蔽或已裁掉的內容。
        if layers != previous.layers || base != previous.base || crop != previous.crop { recognizedText = nil }
        recipe.layers = layers
        recipe.base = base
        recipe.crop = crop
        refreshThumbnail()
        do {
            try await copy()
        } catch {
            recipe = previous
            refreshThumbnail()
            throw error
        }
    }

    /// 含標註與裁剪的全解析度結果，供暫存後貼到其他截圖。
    func flattened() async -> Backdrop? {
        guard let image = await Renderer.annotatedInBackground(base, recipe.layers, unit: unit, crop: recipe.crop) else {
            report(String(localized: "暫存失敗"))
            return nil
        }
        let size = "\(image.width) × \(image.height)"
        status = SessionStatus(kind: .success, message: String(localized: "已暫存 \(size)"))
        return Backdrop(image: image, unit: unit)
    }

    func save() {
        let recipe = recipe
        Task {
            do {
                let url = try await FileSaver.save(original, recipe: recipe, screenScale: screenScale)
                status = SessionStatus(kind: .success, message: String(localized: "已存檔 \(url.lastPathComponent)"))
            } catch {
                report(String(localized: "存檔失敗：\(error.localizedDescription)"))
            }
        }
    }

    /// 以原始解析度辨識裁剪後範圍，不受目前的縮放與格式影響；馬賽克先套用。
    func recognizeText() {
        guard !isRecognizing else { return }
        isRecognizing = true
        pendingProgress?.cancel()
        recognizedText = nil
        status = SessionStatus(kind: .progress, message: String(localized: "辨識中…"))
        let started = ContinuousClock.now
        let layers = recipe.layers, base = base, unit = unit, crop = recipe.crop
        Task {
            defer { isRecognizing = false }
            do {
                // 套用失敗就中止，不可退回未遮蔽的原圖。
                guard let image = Renderer.redacted(base, layers, unit: unit, crop: crop)
                else { throw CaptureError.noImage }
                guard let text = try await clipboard.writeText({ try await TextRecognizer.recognize(image) })
                else { return }
                let count = text.count { !$0.isWhitespace }
                recognizedText = count == 0 ? nil : text
                status = count == 0
                    ? SessionStatus(kind: .info, message: String(localized: "找不到文字"))
                    : SessionStatus(kind: .success, message: String(localized: "已複製 \(count) 字"))
                // 只記字數，不記內容。
                Log.app.notice("ocr: chars=\(count, privacy: .public) elapsed=\(started.elapsedMS, privacy: .public)ms")
            } catch CaptureError.clipboardChanged {
                report(CaptureError.clipboardChanged.localizedDescription)
            } catch {
                report(String(localized: "辨識失敗：\(error.localizedDescription)"))
            }
        }
    }

    private func refreshThumbnail() {
        // 先清掉，避免剛加上馬賽克時仍顯示舊的未遮蔽縮圖。
        thumbnail = nil
        let layers = recipe.layers, base = base, unit = unit, crop = recipe.crop
        Task {
            let image = await Renderer.thumbnailInBackground(
                base, layers, unit: unit, crop: crop, fitting: Self.thumbnailLimit)
            if layers == recipe.layers, base === self.base, crop == recipe.crop { thumbnail = image }
        }
    }

    private func recopy() {
        Task {
            do {
                try await copy()
            } catch {
                report(error.localizedDescription)
            }
        }
    }

    private func report(_ message: String) {
        NSSound.beep()
        status = SessionStatus(kind: .failure, message: message)
        Log.app.error("\(message, privacy: .public)")
    }
}
