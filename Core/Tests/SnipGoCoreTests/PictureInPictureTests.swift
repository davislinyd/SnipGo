import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import SnipGoCore

struct PictureInPictureTests {
    let white = makeCanvas(width: 100, height: 80) { _ in CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1) }
    /// 左半藍、右半綠，40 × 20。
    let picture = Backdrop(image: makeCanvas(width: 40, height: 20) { point in
        point.x < 20 ? CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1) : CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
    }, unit: 1)

    @Test func resizingKeepsAspectRatioAndAnchorsOppositeCorner() {
        let image = Annotation.image(picture, in: CGRect(x: 10, y: 10, width: 40, height: 20))
        // 拖右下角：寬拉到 80 → 高 40。
        #expect(image.movingHandle(2, to: CGPoint(x: 90, y: 15), unit: 1).bounds(unit: 1)
            == CGRect(x: 10, y: 10, width: 80, height: 40))
        // 拖左上角：高拉多時以高為準。
        #expect(image.movingHandle(0, to: CGPoint(x: 45, y: -30), unit: 1).bounds(unit: 1)
            == CGRect(x: -70, y: -30, width: 120, height: 60))
        #expect(image.moved(by: CGVector(dx: 5, dy: -5)).bounds(unit: 1) == CGRect(x: 15, y: 5, width: 40, height: 20))
    }

    @Test func interiorAlwaysHits() {
        let image = Annotation.image(picture, in: CGRect(x: 10, y: 10, width: 40, height: 20))
        #expect(image.hits(CGPoint(x: 30, y: 20), tolerance: 2, unit: 1, includingInterior: false))
        #expect(!image.hits(CGPoint(x: 60, y: 20), tolerance: 2, unit: 1, includingInterior: false))
    }

    /// 貼圖蓋在既有馬賽克上；之後的馬賽克蓋在貼圖上。
    @Test func picturesStackWithMosaics() {
        let area = CGRect(x: 0, y: 0, width: 10, height: 10)
        var layers = [Annotation.mosaic(area), .spotlight(area)].layers
        #expect(layers.insert(.image(picture, in: area)) == 1)
        #expect(layers.insert(.mosaic(area)) == 2)
    }

    @Test func pictureIsDrawnInItsRect() throws {
        let layers = [Annotation.image(picture, in: CGRect(x: 20, y: 30, width: 40, height: 20))].layers
        let image = try #require(Renderer.annotated(white, layers, unit: 1))
        #expect(pixel(image, x: 25, y: 35) == [0, 0, 255, 255])
        #expect(pixel(image, x: 55, y: 35) == [0, 255, 0, 255])
        #expect(pixel(image, x: 10, y: 35) == [255, 255, 255, 255])
    }

    /// 馬賽克蓋在子畫面上時取樣子畫面，而不是底下的原圖。
    @Test func mosaicSamplesPastedPicture() throws {
        let layers = [
            Annotation.image(picture, in: CGRect(x: 0, y: 0, width: 40, height: 20)),
            .mosaic(CGRect(x: 0, y: 0, width: 12, height: 12)),
        ].layers
        let image = try #require(Renderer.annotated(white, layers, unit: 1))
        #expect(pixel(image, x: 5, y: 5) == [0, 0, 255, 255])
        // OCR 用的影像也含子畫面。
        let redacted = try #require(Renderer.redacted(white, layers, unit: 1))
        #expect(pixel(redacted, x: 30, y: 5) == [0, 255, 0, 255])
    }

    @Test func undoRestoresSwappedBase() {
        var history = AnnotationHistory()
        history.add(.image(picture, in: CGRect(x: 0, y: 0, width: 40, height: 20)))
        let pasted = history.items
        let swapped = [Annotation.image(Backdrop(image: white, unit: 1), in: CGRect(x: 0, y: 0, width: 10, height: 8))]
            .layers
        history.apply(swapped, base: picture)
        #expect(history.base == picture)
        history.undo()
        #expect(history.base == nil)
        #expect(history.items == pasted)
        history.redo()
        #expect(history.base == picture)
        #expect(history.items == swapped)
        // 只改圖層時底圖不變。
        history.apply([])
        #expect(history.base == picture)
    }

    @Test func pasteRectKeepsOnScreenSizeWithinHalfTheBase() {
        // 1x 螢幕的 100 × 50 貼到 2x 底圖：200 × 100 像素。
        #expect(Geometry.pasteRect(
            CGSize(width: 100, height: 50), unit: 1, onto: CGSize(width: 800, height: 600), unit: 2,
            center: CGPoint(x: 400, y: 300)) == CGRect(x: 300, y: 250, width: 200, height: 100))
        // 太大時縮到底圖一半以內，並留在畫布內。
        #expect(Geometry.pasteRect(
            CGSize(width: 1000, height: 500), unit: 2, onto: CGSize(width: 400, height: 400), unit: 2,
            center: CGPoint(x: 390, y: 10)) == CGRect(x: 200, y: 0, width: 200, height: 100))
    }

    @Test func encoderUsesSwappedBaseAndItsScale() throws {
        let recipe = EditRecipe(base: picture)
        let encoded = try #require(ImageEncoder.encode(white, recipe: recipe, screenScale: 2))
        #expect(encoded.width == 40 && encoded.height == 20)
        let decoded = try #require(decode(encoded.data))
        let dpi = try #require(decoded.properties[kCGImagePropertyDPIWidth] as? Double)
        #expect(abs(dpi - 72) < 0.5)
    }
}
