import CoreGraphics
import SnipGoCore

extension ImageEncoder {
    @concurrent
    nonisolated static func encodeInBackground(
        _ original: CGImage, recipe: EditRecipe, screenScale: CGFloat
    ) async throws -> EncodedImage {
        guard let encoded = encode(original, recipe: recipe, screenScale: screenScale)
        else { throw CaptureError.encoding }
        return encoded
    }
}

extension Renderer {
    /// 失敗時回傳 nil，不退回未遮蔽的原圖。
    @concurrent
    nonisolated static func thumbnailInBackground(
        _ original: CGImage, _ layers: [AnnotationLayer], unit: CGFloat, fitting limit: CGSize
    ) async -> CGImage? {
        thumbnail(original, layers, unit: unit, fitting: limit)
    }

    @concurrent
    nonisolated static func annotatedInBackground(
        _ original: CGImage, _ layers: [AnnotationLayer], unit: CGFloat
    ) async -> CGImage? {
        layers.isEmpty ? original : annotated(original, layers, unit: unit)
    }
}
