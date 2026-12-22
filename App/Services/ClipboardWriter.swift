import AppKit
import SnipGoCore

/// 剪貼簿的唯一寫入點。產生內容期間若有更新的要求，舊結果丟棄並回傳 nil。
final class ClipboardWriter {
    private var latestRequest = 0
    private let pasteboard = NSPasteboard.general

    /// 背景算圖與編碼後寫入。
    func write(_ original: CGImage, recipe: EditRecipe, screenScale: CGFloat) async throws -> EncodedImage? {
        guard let encoded = try await latest({
            try await ImageEncoder.encodeInBackground(original, recipe: recipe, screenScale: screenScale)
        }) else { return nil }
        pasteboard.clearContents()
        guard pasteboard.setData(encoded.data, forType: .init(recipe.format.type.identifier))
        else { throw CaptureError.clipboard }
        return encoded
    }

    /// 產生文字可能耗時數秒；期間剪貼簿被其他內容更新就不覆寫。空字串不寫入。
    func writeText(_ produce: () async throws -> String) async throws -> String? {
        let changeCount = pasteboard.changeCount
        guard let text = try await latest(produce) else { return nil }
        guard !text.isEmpty else { return text }
        guard pasteboard.changeCount == changeCount else { throw CaptureError.clipboardChanged }
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else { throw CaptureError.clipboard }
        return text
    }

    /// 錄影檔：寫入檔案位置，可直接貼到 Finder 或聊天軟體。進行中的圖片複製一併作廢。
    func writeFile(_ url: URL) throws {
        latestRequest += 1
        pasteboard.clearContents()
        guard pasteboard.writeObjects([url as NSURL]) else { throw CaptureError.clipboard }
    }

    private func latest<Value>(_ produce: () async throws -> Value) async throws -> Value? {
        latestRequest += 1
        let request = latestRequest
        let value = try await produce()
        return request == latestRequest ? value : nil
    }
}
