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
