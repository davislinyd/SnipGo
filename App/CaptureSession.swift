import AppKit
import Observation
import SnipGoCore

/// 一張截圖的原圖與目前輸出設定。由 Speed Dial 或標註視窗持有，兩者都關閉時釋放。
@Observable
final class CaptureSession {
    private(set) var recipe = EditRecipe()
    private(set) var status = ""
    private(set) var isRecognizing = false

    let original: CGImage
    let screenScale: CGFloat
    private let clipboard: ClipboardWriter

    init(original: CGImage, screenScale: CGFloat, clipboard: ClipboardWriter) {
        self.original = original
        self.screenScale = screenScale
        self.clipboard = clipboard
    }

    /// 依目前設定寫入剪貼簿。回傳 nil 代表已被更新的要求取代。
    @discardableResult
    func copy() async throws -> EncodedImage? {
        guard let encoded = try await clipboard.write(original, recipe: recipe, screenScale: screenScale)
        else { return nil }
        status = "已複製 \(encoded.width) × \(encoded.height)"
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

    /// 套用標註並寫入剪貼簿；寫入失敗時保留原本的標註。
    func apply(_ annotations: [Annotation]) async throws {
        let previous = recipe.annotations
        recipe.annotations = annotations
        do {
            try await copy()
        } catch {
            recipe.annotations = previous
            throw error
        }
    }

    func save() {
        let recipe = recipe
        Task {
            do {
                let url = try await FileSaver.save(original, recipe: recipe, screenScale: screenScale)
                status = "已存檔 \(url.lastPathComponent)"
            } catch {
                report("存檔失敗：\(error.localizedDescription)")
            }
        }
    }

    /// 以原始解析度辨識，不受目前的縮放與格式影響；馬賽克先套用。
    func recognizeText() {
        guard !isRecognizing else { return }
        isRecognizing = true
        status = "辨識中…"
        let started = ContinuousClock.now
        let annotations = recipe.annotations
        Task {
            defer { isRecognizing = false }
            do {
                // 套用失敗就中止，不可退回未遮蔽的原圖。
                guard let image = Renderer.redacted(original, annotations, unit: screenScale)
                else { throw CaptureError.noImage }
                guard let text = try await clipboard.writeText({ try await TextRecognizer.recognize(image) })
                else { return }
                let count = text.count { !$0.isWhitespace }
                status = count == 0 ? "找不到文字" : "已複製 \(count) 字"
                // 只記字數，不記內容。
                Log.app.notice("ocr: chars=\(count, privacy: .public) elapsed=\(started.elapsedMS, privacy: .public)ms")
            } catch CaptureError.clipboardChanged {
                report(CaptureError.clipboardChanged.localizedDescription)
            } catch {
                report("辨識失敗：\(error.localizedDescription)")
            }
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
        status = message
        Log.app.error("\(message, privacy: .public)")
    }
}
