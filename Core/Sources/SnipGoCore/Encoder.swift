import CoreGraphics
import Foundation
import ImageIO

public struct EncodedImage: Sendable {
    public let data: Data
    public let width: Int
    public let height: Int
}

public enum ImageEncoder {
    static let jpegQuality = 0.9

    /// 原圖（或交換後的底圖）→ 標註 → 縮放 → 編碼。DPI 設為 72 × 螢幕倍率，Retina 截圖貼上時才會是邏輯尺寸。
    public static func encode(_ original: CGImage, recipe: EditRecipe, screenScale: CGFloat) -> EncodedImage? {
        let base = recipe.base?.image ?? original
        let screenScale = recipe.base?.unit ?? screenScale
        guard let image = Renderer.render(base, recipe: recipe, unit: screenScale) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, recipe.format.type.identifier as CFString, 1, nil)
        else { return nil }
        let dpi = 72 * screenScale
        var properties: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        if recipe.format == .jpeg { properties[kCGImageDestinationLossyCompressionQuality] = jpegQuality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return EncodedImage(data: data as Data, width: image.width, height: image.height)
    }
}
