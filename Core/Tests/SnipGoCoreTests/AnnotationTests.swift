import CoreGraphics
import Foundation
import Testing

@testable import SnipGoCore

// 測試用的簡寫：預設樣式的箭頭、框線與文字。
func arrow(_ a: CGPoint, _ b: CGPoint, _ color: AnnotationColor) -> Annotation {
    .line(points: [a, b], style: LineStyle(color: color), hasArrow: true)
}
func box(_ rect: CGRect, _ color: AnnotationColor = .red) -> Annotation {
    .rectangle(rect, style: LineStyle(color: color))
}
func label(_ string: String, _ origin: CGPoint, _ color: AnnotationColor) -> Annotation {
    .text(string, at: origin, style: TextStyle(color: color))
}

extension [Annotation] {
    /// 依陣列順序由下到上疊成圖層。
    var layers: [AnnotationLayer] { enumerated().map { AnnotationLayer(id: $0.offset + 1, annotation: $0.element) } }
}
extension AnnotationHistory {
    var annotations: [Annotation] { items.map(\.annotation) }
}

struct AnnotationHistoryTests {
    let a = Annotation.mosaic(CGRect(x: 0, y: 0, width: 1, height: 1))
    let b = Annotation.mosaic(CGRect(x: 0, y: 0, width: 2, height: 2))

    @Test func undoAndRedoRestoreInOrder() {
        var history = AnnotationHistory()
        history.add(a)
        history.add(b)
        history.undo()
        history.undo()
        #expect(history.items.isEmpty && !history.canUndo && history.canRedo)
        history.redo()
        #expect(history.annotations == [a])
        history.redo()
        #expect(history.annotations == [a, b] && !history.canRedo)
    }

    @Test func addingDiscardsRedo() {
        var history = AnnotationHistory(items: [a].layers)
        history.undo()
        history.add(b)
        #expect(history.annotations == [b] && !history.canRedo)
    }

    @Test func undoRestoresModificationAndRemoval() {
        var history = AnnotationHistory()
        history.add(a)
        history.apply([b].layers)
        history.apply([])
        history.undo()
        #expect(history.annotations == [b])
        history.undo()
        #expect(history.annotations == [a])
        history.redo()
        history.redo()
        #expect(history.items.isEmpty && !history.canRedo)
    }

    @Test func applyingUnchangedItemsAddsNoStep() {
        var history = AnnotationHistory()
        history.add(a)
        history.apply([a].layers)
        history.undo()
        #expect(history.items.isEmpty && !history.canUndo)
    }

    /// 再次開啟標註時仍可逐一移除舊標註。
    @Test func existingItemsCanBeUndoneOneByOne() {
        var history = AnnotationHistory(items: [a, b].layers)
        history.undo()
        #expect(history.annotations == [a])
        history.undo()
        #expect(history.items.isEmpty && !history.canUndo)
    }

    @Test func undoAndRedoOnEmptyHistoryDoNothing() {
        var history = AnnotationHistory()
        history.undo()
        history.redo()
        #expect(history.items.isEmpty)
    }
}

/// 座標原點在左上；unit = 1 時線寬 3px、馬賽克格 12px、字級 18px。
struct AnnotationRenderingTests {
    let white = makeCanvas(width: 200, height: 120) { _ in .init(gray: 1, alpha: 1) }

    func isRed(_ p: [UInt8]) -> Bool { p[0] > 200 && p[1] < 110 && p[2] < 110 }
    func isBlue(_ p: [UInt8]) -> Bool { p[2] > 200 && p[0] < 110 }
    func isWhite(_ p: [UInt8]) -> Bool { p[0] > 250 && p[1] > 250 && p[2] > 250 }

    func render(_ annotations: [Annotation], over image: CGImage? = nil) throws -> CGImage {
        try #require(Renderer.annotated(image ?? white, annotations.layers, unit: 1))
    }

    @Test func rectangleStrokesOnlyItsEdgesAtTopLeftCoordinates() throws {
        let image = try render([box(CGRect(x: 20, y: 10, width: 80, height: 40))])
        #expect(isRed(pixel(image, x: 20, y: 30)))
        #expect(isRed(pixel(image, x: 60, y: 10)))
        #expect(isWhite(pixel(image, x: 60, y: 30)))
        // 若上下顛倒，矩形會出現在下方。
        #expect(isWhite(pixel(image, x: 20, y: 90)))
    }

    @Test func arrowHasShaftAndWiderHeadAtEnd() throws {
        let image = try render([arrow(CGPoint(x: 20, y: 60), CGPoint(x: 160, y: 60), .blue)])
        #expect(isBlue(pixel(image, x: 60, y: 60)))
        #expect(isWhite(pixel(image, x: 60, y: 66)))
        #expect(isBlue(pixel(image, x: 149, y: 65)))
        #expect(isWhite(pixel(image, x: 175, y: 60)))
    }

    @Test(arguments: ["ABC 123", "標註測試"])
    func textIsDrawnBelowAndRightOfItsOrigin(text: String) throws {
        let image = try render([label(text, CGPoint(x: 30, y: 40), .red)])
        func inked(_ rect: CGRect) -> Int {
            var count = 0
            for y in Int(rect.minY)..<Int(rect.maxY) {
                for x in Int(rect.minX)..<Int(rect.maxX) where !isWhite(pixel(image, x: x, y: y)) { count += 1 }
            }
            return count
        }
        #expect(inked(CGRect(x: 30, y: 40, width: 90, height: 24)) > 50)
        #expect(inked(CGRect(x: 0, y: 0, width: 200, height: 38)) == 0)
        #expect(inked(CGRect(x: 0, y: 70, width: 200, height: 50)) == 0)
    }

    @Test func emojiIsDrawnInColorCenteredOnItsPoint() throws {
        let image = try render([.emoji("✅", at: CGPoint(x: 100, y: 60), size: 40)])
        func isGreen(_ p: [UInt8]) -> Bool { p[1] > 150 && p[0] < 140 && p[2] < 140 }
        let square = CGRect(x: 80, y: 40, width: 40, height: 40)
        #expect(count(image, square, isGreen) > 600)
        // 上下左右各偏不到一像素：四邊外側全白。
        let outside = [
            CGRect(x: 0, y: 0, width: 200, height: 39), CGRect(x: 0, y: 81, width: 200, height: 39),
            CGRect(x: 0, y: 0, width: 79, height: 120), CGRect(x: 121, y: 0, width: 79, height: 120),
        ]
        #expect(outside.allSatisfy { count(image, $0) { !isWhite($0) } == 0 })
    }

    /// 範圍內符合條件的像素數。
    func count(_ image: CGImage, _ rect: CGRect, _ match: ([UInt8]) -> Bool) -> Int {
        var count = 0
        for y in Int(rect.minY)..<Int(rect.maxY) {
            for x in Int(rect.minX)..<Int(rect.maxX) where match(pixel(image, x: x, y: y)) { count += 1 }
        }
        return count
    }

    @Test func colorRunsRecolorOnlyTheirCharacters() throws {
        let origin = CGPoint(x: 10, y: 40)
        let style = TextStyle(color: .red, size: 24)
        let split = Renderer.textRect("HHHH ", at: origin, style: style, unit: 1).maxX
        let image = try render([.text(
            "HHHH HHHH", at: origin, style: style, colors: [TextColorRun(range: 5..<9, color: .blue)])])
        let left = CGRect(x: 10, y: 40, width: split - 10, height: 30)
        let right = CGRect(x: split, y: 40, width: 190 - split, height: 30)
        #expect(count(image, left, isRed) > 30)
        #expect(count(image, left, isBlue) == 0)
        #expect(count(image, right, isBlue) > 30)
        #expect(count(image, right, isRed) == 0)
    }

    @Test(arguments: [(TextAlign.left, 0.0), (.center, 0.5), (.right, 1.0)])
    func shortLineFollowsAlignment(alignment: TextAlign, shift: Double) throws {
        let origin = CGPoint(x: 20, y: 10)
        let style = TextStyle(color: .red, size: 24, alignment: alignment)
        let block = Renderer.textRect("H\nHHHHHH", at: origin, style: style, unit: 1)
        let short = Renderer.textRect("H", at: origin, style: style, unit: 1)
        let image = try render([.text("H\nHHHHHH", at: origin, style: style)])
        // 第一行（短行）實際有墨的最左欄。
        let firstInk = (Int(block.minX)..<Int(block.maxX)).first { x in
            count(image, CGRect(x: CGFloat(x), y: origin.y, width: 1, height: short.height), isRed) > 0
        }
        let expected = origin.x + (block.width - short.width) * shift
        #expect(abs(CGFloat(try #require(firstInk)) - expected) < 4)
    }

    @Test func backgroundAndBorderSurroundTheText() throws {
        let gray = makeCanvas(width: 200, height: 120) { _ in .init(gray: 0.5, alpha: 1) }
        let origin = CGPoint(x: 40, y: 40)
        let plain = TextStyle(color: .red, size: 24)
        let boxed = TextStyle(color: .red, size: 24, hasBackground: true, hasBorder: true)
        let block = Renderer.textRect("HH", at: origin, style: plain, unit: 1)
        let box = Renderer.textRect("HH", at: origin, style: boxed, unit: 1)
        #expect(box == block.insetBy(dx: -6, dy: -6))

        let image = try render([.text("HH", at: origin, style: boxed)], over: gray)
        // 內距區是白底，框邊是文字色，框外不變。
        #expect(isWhite(pixel(image, x: Int(block.minX) - 3, y: Int(block.midY))))
        #expect(isRed(pixel(image, x: Int(box.minX) + 1, y: Int(box.midY))))
        #expect(isRed(pixel(image, x: Int(box.midX), y: Int(box.maxY) - 1)))
        #expect(pixel(image, x: Int(box.minX) - 2, y: Int(box.midY)) == pixel(image, x: 5, y: 5))

        let bare = try render([.text("HH", at: origin, style: plain)], over: gray)
        #expect(!isWhite(pixel(bare, x: Int(block.minX) - 3, y: Int(block.midY))))
    }

    @Test func mosaicAveragesEachBlockAndLeavesTheRestUntouched() throws {
        // 2px 黑白棋盤格。
        let checker = makeCanvas(width: 96, height: 96) { point in
            .init(gray: (Int(point.x) / 2 + Int(point.y) / 2) % 2 == 0 ? 0 : 1, alpha: 1)
        }
        let image = try render([.mosaic(CGRect(x: 0, y: 0, width: 48, height: 48))], over: checker)
        let first = pixel(image, x: 1, y: 1)
        // 同一格內顏色一致，且是平均後的中間色（原始細節不可辨）。
        #expect(pixel(image, x: 10, y: 10) == first && pixel(image, x: 4, y: 7) == first)
        #expect(first[0] > 80 && first[0] < 200)
        #expect([UInt8(0), 255].contains(pixel(image, x: 80, y: 80)[0]))
    }

    /// 每格只能是自己範圍內像素的平均：不取樣到鄰格，邊緣像素也不加權。
    @Test func mosaicBlockIsExactMeanOfItsOwnPixels() throws {
        // x = 0 黑、1..<12 白、12..<24 黑、24..<48 白。
        let image = makeCanvas(width: 48, height: 12) { point in
            .init(gray: point.x == 0 || (12..<24).contains(point.x) ? 0 : 1, alpha: 1)
        }
        let result = try render([.mosaic(CGRect(x: 0, y: 0, width: 48, height: 12))], over: image)
        let mean = pixel(image, x: 0, y: 0)[0] == 0 ? 255 * 11 / 12 : 0
        #expect(abs(Int(pixel(result, x: 0, y: 5)[0]) - mean) <= 2)
        #expect(pixel(result, x: 18, y: 5)[0] <= 2)
        #expect(pixel(result, x: 30, y: 5)[0] >= 253)
        #expect(pixel(result, x: 47, y: 11)[0] >= 253)
    }

    @Test func redactionAppliesMosaicOnly() throws {
        let half = makeCanvas(width: 96, height: 48) { .init(gray: $0.x < 6 ? 0 : 1, alpha: 1) }
        let image = try #require(Renderer.redacted(half, [
            .mosaic(CGRect(x: 0, y: 0, width: 24, height: 24)),
            box(CGRect(x: 40, y: 10, width: 30, height: 20)),
        ].layers, unit: 1))
        #expect(pixel(image, x: 1, y: 1)[0] > 20)
        #expect(isWhite(pixel(image, x: 40, y: 20)))
    }

    @Test func redactionWithoutMosaicReturnsOriginal() throws {
        let image = Renderer.redacted(white, [box(.zero)].layers, unit: 1)
        #expect(image === white)
    }

    @Test func annotationsAreAppliedBeforeScaling() throws {
        let recipe = EditRecipe(
            scale: .half, layers: [box(CGRect(x: 40, y: 20, width: 100, height: 60))].layers)
        let encoded = try #require(ImageEncoder.encode(white, recipe: recipe, screenScale: 2))
        let image = try #require(decode(encoded.data)).image
        #expect(image.width == 100 && image.height == 60)
        #expect(isRed(pixel(image, x: 20, y: 25)))
        #expect(isWhite(pixel(image, x: 45, y: 25)))
    }

    /// 編輯器預覽（翻轉座標的 context）與匯出走同一段繪製程式。
    @Test func previewDrawingMatchesExport() throws {
        let annotations: [Annotation] = [
            .mosaic(CGRect(x: 10, y: 10, width: 50, height: 40)),
            .spotlight(CGRect(x: 40, y: 10, width: 100, height: 90)),
            arrow(CGPoint(x: 10, y: 100), CGPoint(x: 180, y: 20), .green),
            .line(
                points: [CGPoint(x: 10, y: 20), CGPoint(x: 80, y: 90), CGPoint(x: 190, y: 90)],
                style: LineStyle(color: .blue, width: 5, dash: .dashed), hasArrow: false),
            .highlight(points: [CGPoint(x: 20, y: 40), CGPoint(x: 150, y: 50)], color: .yellow, width: 14),
            .step(at: CGPoint(x: 170, y: 60), color: .red, size: 28),
            label("同一個\nrenderer", CGPoint(x: 60, y: 60), .yellow),
        ]
        let context = try #require(CGContext(
            data: nil, width: 200, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: white.colorSpace!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.translateBy(x: 0, y: 120)
        context.scaleBy(x: 1, y: -1)
        Renderer.drawImage(white, in: CGRect(x: 0, y: 0, width: 200, height: 120), context: context)
        Renderer.draw(annotations.layers, over: white, unit: 1, in: context)
        let preview = try #require(context.makeImage())
        let export = try render(annotations)
        #expect(preview.dataProvider?.data as Data? == export.dataProvider?.data as Data?)
    }
}

struct ThumbnailTests {
    /// 週期 8px 的黑白直條紋。
    let stripes = makeCanvas(width: 800, height: 400) { .init(gray: (Int($0.x) / 4) % 2 == 0 ? 0 : 1, alpha: 1) }

    func thumbnail(_ annotations: [Annotation], fitting limit: CGSize) throws -> CGImage {
        try #require(Renderer.thumbnail(stripes, annotations.layers, unit: 1, fitting: limit))
    }

    @Test func shrinksToFitKeepingAspectRatio() throws {
        let wide = try thumbnail([], fitting: CGSize(width: 200, height: 150))
        #expect(wide.width == 200 && wide.height == 100)
        let tall = try thumbnail([], fitting: CGSize(width: 400, height: 50))
        #expect(tall.width == 100 && tall.height == 50)
    }

    @Test func neverUpscales() throws {
        let image = try thumbnail([], fitting: CGSize(width: 2000, height: 2000))
        #expect(image.width == 800 && image.height == 400)
    }

    /// 縮圖會顯示在畫面上，馬賽克必須先套用。
    @Test func includesMosaic() throws {
        let image = try thumbnail(
            [.mosaic(CGRect(x: 0, y: 0, width: 400, height: 400))], fitting: CGSize(width: 400, height: 200))
        func contrast(from x: Int) -> Int {
            let row = (x..<(x + 12)).map { Int(pixel(image, x: $0, y: 100)[0]) }
            return row.max()! - row.min()!
        }
        // 遮蔽的左半只剩平均色的起伏；右半的條紋仍清楚。
        #expect((60...200).contains(pixel(image, x: 40, y: 100)[0]))
        #expect(contrast(from: 40) < 110)
        #expect(contrast(from: 300) > 180)
    }
}
