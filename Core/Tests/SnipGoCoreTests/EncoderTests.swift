import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import SnipGoCore

struct EncoderTests {
    let original = makeImage(width: 401, height: 241)

    @Test func pngKeepsPixelSizeAndRecordsRetinaDPI() throws {
        let encoded = try #require(ImageEncoder.encode(original, recipe: EditRecipe(), screenScale: 2))
        let decoded = try #require(decode(encoded.data))
        #expect(decoded.type == "public.png")
        #expect(decoded.image.width == 401 && decoded.image.height == 241)
        #expect(encoded.width == 401 && encoded.height == 241)
        let dpi = try #require(decoded.properties[kCGImagePropertyDPIWidth] as? Double)
        #expect(abs(dpi - 144) < 0.5)
    }

    @Test(arguments: [(OutputScale.full, 401, 241), (.threeQuarters, 301, 181), (.half, 201, 121)])
    func scaledSizeIsRounded(scale: OutputScale, width: Int, height: Int) throws {
        for format in ImageFormat.allCases {
            let recipe = EditRecipe(scale: scale, format: format)
            let encoded = try #require(ImageEncoder.encode(original, recipe: recipe, screenScale: 2))
            let decoded = try #require(decode(encoded.data))
            #expect(decoded.image.width == width && decoded.image.height == height)
        }
    }

    @Test func pngKeepsTransparencyAndColorSpace() throws {
        let encoded = try #require(ImageEncoder.encode(original, recipe: EditRecipe(scale: .half), screenScale: 2))
        let decoded = try #require(decode(encoded.data))
        #expect(pixel(decoded.image, x: 180, y: 60)[3] == 0)
        #expect(decoded.image.colorSpace?.name == CGColorSpace.displayP3)
    }

    @Test func jpegPutsTransparencyOnWhite() throws {
        let encoded = try #require(ImageEncoder.encode(original, recipe: EditRecipe(format: .jpeg), screenScale: 2))
        let decoded = try #require(decode(encoded.data))
        #expect(decoded.type == "public.jpeg")
        #expect(pixel(decoded.image, x: 360, y: 120).allSatisfy { $0 >= 250 })
        let red = pixel(decoded.image, x: 50, y: 120)
        #expect(red[0] >= 245 && red[1] <= 20 && red[2] <= 20)
    }

    @Test func sameRecipeAlwaysProducesSameBytes() throws {
        let target = EditRecipe(scale: .half, format: .jpeg)
        let direct = try #require(ImageEncoder.encode(original, recipe: target, screenScale: 2))
        _ = ImageEncoder.encode(original, recipe: EditRecipe(), screenScale: 2)
        _ = ImageEncoder.encode(original, recipe: EditRecipe(scale: .threeQuarters), screenScale: 2)
        let again = try #require(ImageEncoder.encode(original, recipe: target, screenScale: 2))
        #expect(direct.data == again.data)
    }
}
