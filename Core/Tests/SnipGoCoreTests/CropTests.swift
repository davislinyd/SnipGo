import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import SnipGoCore

struct CropGeometryTests {
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 240)

    @Test func normalizedRoundsClampsAndReturnsNilForFullImage() {
        #expect(CropGeometry.normalized(CGRect(x: 0, y: 0, width: 400, height: 240), in: bounds.size) == nil)
        #expect(CropGeometry.normalized(CGRect(x: -10, y: -5, width: 450, height: 300), in: bounds.size) == nil)
        #expect(CropGeometry.normalized(CGRect(x: 10.4, y: 20.6, width: 50.2, height: 30.3), in: bounds.size)
            == CGRect(x: 10, y: 21, width: 51, height: 30))
        #expect(CropGeometry.normalized(.zero, in: bounds.size) == nil)
    }

    @Test func fittedAppliesAspectRatiosWithinBounds() {
        #expect(CropGeometry.fitted(bounds, ratio: 1, within: bounds) == CGRect(x: 80, y: 0, width: 240, height: 240))
        #expect(CropGeometry.fitted(bounds, ratio: 4.0 / 3, within: bounds) == CGRect(x: 40, y: 0, width: 320, height: 240))
        let wide = CropGeometry.fitted(bounds, ratio: 16.0 / 9, within: bounds)
        #expect(wide.width == 400 && wide.height == 225 && bounds.contains(wide))
        // 任意比例維持原大小並夾在範圍內。
        let small = CGRect(x: 50, y: 30, width: 120, height: 80)
        #expect(CropGeometry.fitted(small, ratio: nil, within: bounds) == small)
    }

    @Test func movedPreservesSizeAndClampsToBounds() {
        let rect = CGRect(x: 100, y: 60, width: 120, height: 80)
        #expect(CropGeometry.moved(rect, by: CGVector(dx: 30, dy: -20), within: bounds)
            == CGRect(x: 130, y: 40, width: 120, height: 80))
        #expect(CropGeometry.moved(rect, by: CGVector(dx: 500, dy: 500), within: bounds)
            == CGRect(x: 280, y: 160, width: 120, height: 80))
        #expect(CropGeometry.moved(rect, by: CGVector(dx: -500, dy: -500), within: bounds)
            == CGRect(x: 0, y: 0, width: 120, height: 80))
    }

    @Test func resizedFreeHandlesMoveOnlyTargetedEdges() {
        let rect = CGRect(x: 100, y: 60, width: 120, height: 80)
        #expect(CropGeometry.resized(rect, handle: .topLeft, to: CGPoint(x: 80, y: 40), ratio: nil, within: bounds)
            == CGRect(x: 80, y: 40, width: 140, height: 100))
        #expect(CropGeometry.resized(rect, handle: .bottomRight, to: CGPoint(x: 260, y: 180), ratio: nil, within: bounds)
            == CGRect(x: 100, y: 60, width: 160, height: 120))
        #expect(CropGeometry.resized(rect, handle: .left, to: CGPoint(x: 50, y: 200), ratio: nil, within: bounds)
            == CGRect(x: 50, y: 60, width: 170, height: 80))
        #expect(CropGeometry.resized(rect, handle: .bottom, to: CGPoint(x: 0, y: 220), ratio: nil, within: bounds)
            == CGRect(x: 100, y: 60, width: 120, height: 160))
        // 不翻越對邊且至少 1px。
        let collapsed = CropGeometry.resized(rect, handle: .left, to: CGPoint(x: 350, y: 100), ratio: nil, within: bounds)
        #expect(collapsed == CGRect(x: 219, y: 60, width: 1, height: 80))
    }

    @Test func resizedFixedRatioAnchorsOppositeCornerAndEdge() {
        let square = CGRect(x: 100, y: 60, width: 80, height: 80)
        // 拖右下角，固定左上角 (100, 60)，比例 1:1。
        let grown = CropGeometry.resized(square, handle: .bottomRight, to: CGPoint(x: 220, y: 120), ratio: 1, within: bounds)
        #expect(grown == CGRect(x: 100, y: 60, width: 120, height: 120))
        // 超出下界時等比受限於可用高度 180。
        let clamped = CropGeometry.resized(square, handle: .bottomRight, to: CGPoint(x: 380, y: 240), ratio: 1, within: bounds)
        #expect(clamped == CGRect(x: 100, y: 60, width: 180, height: 180))
        // 拖右邊線：固定左邊 x = 100，高跟著變為 160 並以中心擴展且留在 bounds 內。
        let edge = CropGeometry.resized(square, handle: .right, to: CGPoint(x: 260, y: 100), ratio: 1, within: bounds)
        #expect(edge.minX == 100 && edge.width == 160 && edge.height == 160 && bounds.contains(edge))
        // 拖上邊線：固定下邊 y = 140，寬依 2:1 調整並留在 bounds 內。
        let top = CropGeometry.resized(
            CGRect(x: 100, y: 60, width: 160, height: 80), handle: .top, to: CGPoint(x: 180, y: 40), ratio: 2,
            within: bounds)
        #expect(top.maxY == 140 && top.height == 100 && top.width == 200 && bounds.contains(top))
    }

    @Test func createdHandlesAllQuadrantsAndOptionalRatio() {
        #expect(CropGeometry.created(from: CGPoint(x: 200, y: 150), to: CGPoint(x: 100, y: 70), ratio: nil, within: bounds)
            == CGRect(x: 100, y: 70, width: 100, height: 80))
        // 向左上等比 1:1 拖出。
        let sq = CropGeometry.created(from: CGPoint(x: 200, y: 150), to: CGPoint(x: 120, y: 110), ratio: 1, within: bounds)
        #expect(sq == CGRect(x: 120, y: 70, width: 80, height: 80))
    }
}

struct CropHistoryAndRenderingTests {
    /// 400 × 240 四象限原圖（左上紅、右上綠、左下藍、右下透明），Display P3。
    let original = makeImage(width: 400, height: 240)
    let white = makeCanvas(width: 200, height: 120) { _ in CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1) }

    func isRed(_ p: [UInt8]) -> Bool { p[0] > 200 && p[1] < 100 && p[2] < 100 }
    func isGreen(_ p: [UInt8]) -> Bool { p[1] > 200 && p[0] < 100 && p[2] < 100 }
    func isBlue(_ p: [UInt8]) -> Bool { p[2] > 200 && p[0] < 100 && p[1] < 100 }
    func isWhite(_ p: [UInt8]) -> Bool { p[0] > 250 && p[1] > 250 && p[2] > 250 }

    @Test func historyUndoesAndRedoesCropWithAnnotationsAndBase() {
        var history = AnnotationHistory()
        let firstCrop = CGRect(x: 20, y: 10, width: 100, height: 80)
        history.add(box(CGRect(x: 30, y: 20, width: 40, height: 30)))
        history.apply(crop: firstCrop)
        #expect(history.crop == firstCrop)
        // 重複套用相同裁剪不增加步驟。
        history.apply(crop: firstCrop)
        history.undo()
        #expect(history.crop == nil && history.items.count == 1)
        history.redo()
        #expect(history.crop == firstCrop)

        // 交換底圖清除裁剪；復原時兩者一起還原。
        let swapped = Backdrop(image: white, unit: 1)
        history.apply([], base: swapped, crop: nil)
        #expect(history.base == swapped && history.crop == nil)
        history.undo()
        #expect(history.base == nil && history.crop == firstCrop && history.items.count == 1)
    }

    @Test func unannotatedCropSlicesExactPixelsAndKeepsColorSpaceAndAlpha() throws {
        // `original` 左半紅、右半透明（Display P3）；裁取跨界處 (150..250, 70..170)。
        let crop = CGRect(x: 150, y: 70, width: 100, height: 100)
        let encoded = try #require(ImageEncoder.encode(original, recipe: EditRecipe(crop: crop), screenScale: 2))
        let decoded = try #require(decode(encoded.data))
        #expect(encoded.width == 100 && encoded.height == 100)
        #expect(decoded.image.width == 100 && decoded.image.height == 100)
        #expect(decoded.image.colorSpace?.name == CGColorSpace.displayP3)
        let dpi = try #require(decoded.properties[kCGImagePropertyDPIWidth] as? Double)
        #expect(abs(dpi - 144) < 0.5)
        #expect(isRed(pixel(decoded.image, x: 20, y: 20)))
        #expect(pixel(decoded.image, x: 80, y: 80)[3] == 0)

        // 四象限確認上下左右方向一致（左上紅、右上綠、左下藍、右下白）。
        let quadrants = makeCanvas(width: 200, height: 120) { p in
            switch (p.x < 100, p.y < 60) {
            case (true, true): CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
            case (false, true): CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
            case (true, false): CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
            case (false, false): CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
            }
        }
        let sliced = try #require(ImageEncoder.encode(
            quadrants, recipe: EditRecipe(crop: CGRect(x: 60, y: 30, width: 80, height: 60)), screenScale: 1))
        let qDecoded = try #require(decode(sliced.data))
        #expect(isRed(pixel(qDecoded.image, x: 10, y: 10)))
        #expect(isGreen(pixel(qDecoded.image, x: 70, y: 10)))
        #expect(isBlue(pixel(qDecoded.image, x: 10, y: 50)))
        #expect(isWhite(pixel(qDecoded.image, x: 70, y: 50)))
    }

    @Test func cropCombinesWithScaleAndJpegWhiteBackground() throws {
        let crop = CGRect(x: 200, y: 120, width: 101, height: 61)
        let recipe = EditRecipe(scale: .half, format: .jpeg, crop: crop)
        let encoded = try #require(ImageEncoder.encode(original, recipe: recipe, screenScale: 2))
        let decoded = try #require(decode(encoded.data))
        #expect(decoded.type == "public.jpeg")
        #expect(decoded.image.width == 51 && decoded.image.height == 31)
        // 右下象限原本透明，JPEG 應鋪上白底。
        #expect(pixel(decoded.image, x: 25, y: 15).allSatisfy { $0 >= 250 })
    }

    @Test func annotatedCropAlignsAnnotationsMosaicsAndSpotlights() throws {
        let layers = [
            Annotation.rectangle(CGRect(x: 60, y: 40, width: 40, height: 30), style: LineStyle(color: .red)),
            .spotlight(CGRect(x: 120, y: 40, width: 40, height: 30)),
        ].layers
        let crop = CGRect(x: 50, y: 30, width: 120, height: 60)
        let image = try #require(Renderer.annotated(white, layers, unit: 1, crop: crop))
        #expect(image.width == 120 && image.height == 60)
        // 聚光燈亮區內（原座標 140, 55 → 裁剪後 90, 25）維持白底；外圍（原座標 55, 35 → 裁剪後 5, 5）壓暗。
        #expect(isWhite(pixel(image, x: 90, y: 25)))
        let dimmed = pixel(image, x: 5, y: 5)
        #expect(dimmed[0] < 140 && dimmed[0] > 90)
        // 紅框位在原座標 x=60, y=55 → 裁剪後 x=10, y=25（被聚光燈壓暗仍偏紅）。
        let edge = pixel(image, x: 10, y: 25)
        #expect(edge[0] > edge[1] + 50 && edge[0] > edge[2] + 50)
    }

    @Test func mosaicAndRedactedRespectCrop() throws {
        // 左半紅、右半藍 200 × 120。
        let split = makeCanvas(width: 200, height: 120) { p in
            p.x < 100 ? CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1) : CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        }
        let layers = [Annotation.mosaic(CGRect(x: 88, y: 20, width: 24, height: 24))].layers
        let crop = CGRect(x: 80, y: 10, width: 40, height: 40)
        let redacted = try #require(Renderer.redacted(split, layers, unit: 1, crop: crop))
        #expect(redacted.width == 40 && redacted.height == 40)
        // 馬賽克左格 (88..<100) 對應裁剪後 (8..<20) 全紅；右格 (100..<112) 對應 (20..<32) 全藍。
        #expect(isRed(pixel(redacted, x: 12, y: 16)))
        #expect(isBlue(pixel(redacted, x: 24, y: 16)))
        // 縮圖也依裁剪後比例縮放。
        let thumb = try #require(Renderer.thumbnail(split, layers, unit: 1, crop: crop, fitting: CGSize(width: 20, height: 40)))
        #expect(thumb.width == 20 && thumb.height == 20)
    }
}
