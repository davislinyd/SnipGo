import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import SnipGoCore

struct SplineTests {
    @Test func passesThroughEveryNode() {
        let nodes = [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 80), CGPoint(x: 120, y: 20), CGPoint(x: 180, y: 60)]
        let path = Spline.polyline(through: nodes)
        for node in nodes {
            #expect(path.contains { hypot($0.x - node.x, $0.y - node.y) < 0.001 })
        }
        #expect(path.first == nodes.first && path.last == nodes.last)
    }

    @Test func twoNodesMakeAStraightLine() {
        let path = Spline.polyline(through: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 100)])
        #expect(path.allSatisfy { abs($0.x - $0.y) < 0.001 })
    }

    @Test func middleNodeBendsWithoutCorners() {
        let path = Spline.polyline(through: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 80), CGPoint(x: 200, y: 0)])
        #expect(path.contains { (40...60).contains($0.x) && $0.y > 30 })
        // 相鄰線段的方向變化小，看起來是平滑曲線。
        for i in 1..<(path.count - 1) {
            let a = atan2(path[i].y - path[i - 1].y, path[i].x - path[i - 1].x)
            let b = atan2(path[i + 1].y - path[i].y, path[i + 1].x - path[i].x)
            #expect(abs(a - b) < 0.3)
        }
    }
}

struct AnnotationEditingTests {
    let line = Annotation.line(
        points: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)],
        style: LineStyle(color: .red), hasArrow: false)
    let rect = CGRect(x: 10, y: 10, width: 40, height: 20)

    func hits(_ annotation: Annotation, _ x: CGFloat, _ y: CGFloat, interior: Bool = false) -> Bool {
        annotation.hits(CGPoint(x: x, y: y), tolerance: 4, unit: 1, includingInterior: interior)
    }

    @Test func lineIsHitNearItsCurveOnly() {
        let straight = arrow(CGPoint(x: 0, y: 50), CGPoint(x: 100, y: 50), .red)
        #expect(hits(straight, 50, 53))
        #expect(!hits(straight, 50, 60))
        #expect(!hits(straight, 120, 50))
    }

    @Test func wideStrokesAreHitAcrossTheirWidth() {
        let wide = Annotation.highlight(
            points: [CGPoint(x: 0, y: 50), CGPoint(x: 100, y: 50)], color: .yellow, width: 30)
        #expect(hits(wide, 50, 63))
        #expect(!hits(wide, 50, 75))
    }

    @Test func areasAreHitOnTheirBorderOrInteriorOnRequest() {
        for area in [box(rect), .mosaic(rect), .spotlight(rect)] {
            #expect(hits(area, 11, 20))
            #expect(!hits(area, 30, 20))
            #expect(hits(area, 30, 20, interior: true))
            #expect(!hits(area, 70, 20, interior: true))
        }
    }

    @Test func stepAndTextAreHitInsideTheirBounds() {
        let step = Annotation.step(at: CGPoint(x: 50, y: 50), color: .red, size: 28)
        #expect(hits(step, 60, 55))
        #expect(!hits(step, 75, 50))
        let text = label("ABC", CGPoint(x: 20, y: 20), .red)
        #expect(hits(text, 25, 30))
        #expect(!hits(text, 25, 80))
    }

    @Test func emojiIsASquareAroundItsCenter() {
        let emoji = Annotation.emoji("✅", at: CGPoint(x: 50, y: 50), size: 32)
        #expect(emoji.bounds(unit: 2) == CGRect(x: 18, y: 18, width: 64, height: 64))
        // 角落也算，不像編號章是圓形。
        #expect(emoji.hits(CGPoint(x: 80, y: 80), tolerance: 0, unit: 2, includingInterior: false))
        #expect(!hits(emoji, 75, 50))
        #expect(emoji.handles(unit: 2) == [
            CGPoint(x: 18, y: 18), CGPoint(x: 82, y: 18), CGPoint(x: 82, y: 82), CGPoint(x: 18, y: 82),
        ])
        #expect(emoji.moved(by: CGVector(dx: 7, dy: 8)) == .emoji("✅", at: CGPoint(x: 57, y: 58), size: 32))
    }

    @Test func draggingAnEmojiCornerResizesTheSquareFromTheOppositeCorner() {
        let emoji = Annotation.emoji("✅", at: CGPoint(x: 50, y: 50), size: 32)
        // 拖右下角，左上角 (18, 18) 不動；拉得較多的一邊決定邊長（100px = 50pt）。
        #expect(emoji.movingHandle(2, to: CGPoint(x: 118, y: 90), unit: 2)
            == .emoji("✅", at: CGPoint(x: 68, y: 68), size: 50))
        // 拖過對角時往另一側長。
        #expect(emoji.movingHandle(2, to: CGPoint(x: -22, y: 0), unit: 2)
            == .emoji("✅", at: CGPoint(x: -2, y: -2), size: 20))
        // 限制在滑桿範圍。
        #expect(emoji.movingHandle(2, to: CGPoint(x: 20, y: 20), unit: 2)
            == .emoji("✅", at: CGPoint(x: 34, y: 34), size: Annotation.emojiSizes.lowerBound))
        #expect(emoji.movingHandle(0, to: CGPoint(x: -500, y: 0), unit: 2)
            == .emoji("✅", at: CGPoint(x: -158, y: -158), size: Annotation.emojiSizes.upperBound))
    }

    @Test func movingShiftsEveryPoint() {
        let moved = line.moved(by: CGVector(dx: 5, dy: -3))
        #expect(moved.handles(unit: 1) == [CGPoint(x: 5, y: -3), CGPoint(x: 105, y: -3), CGPoint(x: 105, y: 97)])
        #expect(box(rect).moved(by: CGVector(dx: 1, dy: 2)) == box(rect.offsetBy(dx: 1, dy: 2)))
        let step = Annotation.step(at: .zero, color: .red, size: 28)
        #expect(step.moved(by: CGVector(dx: 7, dy: 8)) == .step(at: CGPoint(x: 7, y: 8), color: .red, size: 28))
    }

    @Test func draggingACornerKeepsTheOppositeCorner() {
        // 角點順序：左上、右上、右下、左下。
        #expect(box(rect).movingHandle(2, to: CGPoint(x: 100, y: 90), unit: 1)
            == box(CGRect(x: 10, y: 10, width: 90, height: 80)))
        // 拖過對角時仍是正向矩形。
        #expect(Annotation.mosaic(rect).movingHandle(0, to: CGPoint(x: 60, y: 50), unit: 1)
            == .mosaic(CGRect(x: 50, y: 30, width: 10, height: 20)))
    }

    @Test func draggingANodeChangesOnlyThatNode() {
        let changed = line.movingHandle(1, to: CGPoint(x: 50, y: 50), unit: 1)
        #expect(changed.handles(unit: 1) == [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50), CGPoint(x: 100, y: 100)])
    }

    @Test func newNodeJoinsTheNearestSegment() throws {
        let first = try #require(line.insertingNode(at: CGPoint(x: 50, y: 2)))
        #expect(first.index == 1 && first.annotation.handles(unit: 1).count == 4)
        #expect(first.annotation.handles(unit: 1)[1] == CGPoint(x: 50, y: 2))
        #expect(try #require(line.insertingNode(at: CGPoint(x: 101, y: 60))).index == 2)
        #expect(box(rect).insertingNode(at: .zero) == nil)
    }

    @Test func removingNodesKeepsAtLeastTwo() throws {
        let shorter = try #require(line.removingNode(1))
        #expect(shorter.handles(unit: 1) == [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 100)])
        #expect(shorter.removingNode(0) == nil)
    }
}

/// 座標原點在左上；unit = 1。
struct StyledRenderingTests {
    let white = makeCanvas(width: 200, height: 120) { _ in .init(gray: 1, alpha: 1) }

    func render(_ annotations: [Annotation], over image: CGImage? = nil) throws -> CGImage {
        try #require(Renderer.annotated(image ?? white, annotations.layers, unit: 1))
    }
    func isRed(_ p: [UInt8]) -> Bool { p[0] > 200 && p[1] < 110 && p[2] < 110 }

    func straight(_ style: LineStyle) -> Annotation {
        .line(points: [CGPoint(x: 10, y: 60), CGPoint(x: 190, y: 60)], style: style, hasArrow: false)
    }

    /// 沿著線中央取樣：上色比例與斷開次數。
    func coverage(_ image: CGImage, y: Int = 60) -> (ratio: Double, runs: Int) {
        let inked = (12..<188).map { isRed(pixel(image, x: $0, y: y)) }
        let runs = inked.indices.filter { inked[$0] && ($0 == 0 || !inked[$0 - 1]) }.count
        return (Double(inked.filter { $0 }.count) / Double(inked.count), runs)
    }

    @Test func dashStylesLeaveGaps() throws {
        let solid = coverage(try render([straight(LineStyle(color: .red, width: 6))]))
        #expect(solid.ratio == 1 && solid.runs == 1)
        let dashed = coverage(try render([straight(LineStyle(color: .red, width: 6, dash: .dashed))]))
        #expect((0.45...0.75).contains(dashed.ratio) && dashed.runs >= 5)
        let dotted = coverage(try render([straight(LineStyle(color: .red, width: 6, dash: .dotted))]))
        #expect((0.3...0.65).contains(dotted.ratio) && dotted.runs > dashed.runs)
        let edge = coverage(
            try render([.rectangle(
                CGRect(x: 10, y: 60, width: 180, height: 40), style: LineStyle(color: .red, width: 4, dash: .dashed))]),
            y: 60)
        #expect(edge.runs >= 5)
    }

    @Test func widthThickensTheStroke() throws {
        let thin = try render([straight(LineStyle(color: .red, width: 3))])
        let thick = try render([straight(LineStyle(color: .red, width: 16))])
        #expect(!isRed(pixel(thin, x: 60, y: 66)))
        #expect(isRed(pixel(thick, x: 60, y: 66)))
    }

    @Test func curveGoesThroughItsMiddleNode() throws {
        let image = try render([.line(
            points: [CGPoint(x: 20, y: 90), CGPoint(x: 100, y: 30), CGPoint(x: 180, y: 90)],
            style: LineStyle(color: .red, width: 4), hasArrow: false)])
        #expect(isRed(pixel(image, x: 100, y: 30)))
        #expect(!isRed(pixel(image, x: 100, y: 90)))
    }

    @Test func highlighterTintsWithoutHidingAndDoesNotStack() throws {
        let bar = makeCanvas(width: 200, height: 120) {
            .init(gray: (90..<110).contains($0.x) ? 0 : 1, alpha: 1)
        }
        // 來回重疊的一筆。
        let image = try render([.highlight(
            points: [CGPoint(x: 20, y: 60), CGPoint(x: 180, y: 60), CGPoint(x: 120, y: 60)],
            color: .yellow, width: 24)], over: bar)
        let paper = pixel(image, x: 40, y: 60)
        #expect(paper[0] > 240 && paper[2] > 90 && paper[2] < 200)
        #expect(pixel(image, x: 100, y: 60)[0] < 130)
        #expect(pixel(image, x: 150, y: 60) == paper)
    }

    @Test func spotlightDimsOnlyOutsideTheUnionOfAreas() throws {
        let image = try render([
            .spotlight(CGRect(x: 20, y: 20, width: 80, height: 60)),
            .spotlight(CGRect(x: 60, y: 40, width: 80, height: 60)),
        ])
        for point in [(40, 40), (80, 60), (120, 80)] {
            #expect(pixel(image, x: point.0, y: point.1)[0] > 250)
        }
        #expect((90...140).contains(pixel(image, x: 170, y: 20)[0]))
    }

    @Test func spotlightLeavesTransparentPixelsAlone() throws {
        let half = makeImage(width: 200, height: 120)
        let image = try render([.spotlight(CGRect(x: 0, y: 0, width: 20, height: 20))], over: half)
        #expect(pixel(image, x: 160, y: 60)[3] == 0)
        #expect(pixel(image, x: 60, y: 60)[0] < 180)
    }

    @Test func stepsAreNumberedInOrder() throws {
        let first = Annotation.step(at: CGPoint(x: 40, y: 60), color: .red, size: 40)
        let second = Annotation.step(at: CGPoint(x: 140, y: 60), color: .red, size: 40)
        func crop(_ image: CGImage, x: Int) -> [[UInt8]] {
            (x - 12..<x + 12).flatMap { px in (48..<72).map { pixel(image, x: px, y: $0) } }
        }
        let both = try render([first, second])
        #expect(isRed(pixel(both, x: 25, y: 60)))
        // 第一個章維持 1；第二個章在前一個刪除後由 2 變回 1。
        #expect(crop(both, x: 40) == crop(try render([first]), x: 40))
        #expect(crop(both, x: 140) != crop(try render([second]), x: 140))
    }

    @Test func textUsesTheChosenFamilyAndFallsBackToSystem() {
        func family(_ name: String?) -> String {
            CTFontCopyFamilyName(Renderer.font(TextStyle(color: .red, fontFamily: name), size: 18)) as String
        }
        #expect(family("Menlo") == "Menlo")
        #expect(family("No Such Font") == family(nil))
    }

    @Test func textRectCoversTheInk() throws {
        let style = TextStyle(color: .red, fontFamily: "Menlo", size: 30)
        let origin = CGPoint(x: 20, y: 30)
        let rect = Renderer.textRect("Wg標", at: origin, style: style, unit: 1)
        let image = try render([.text("Wg標", at: origin, style: style)])
        var inked = 0
        for y in 0..<120 {
            for x in 0..<200 where pixel(image, x: x, y: y)[1] < 200 {
                inked += 1
                #expect(rect.insetBy(dx: -1, dy: -1).contains(CGPoint(x: x, y: y)))
            }
        }
        #expect(inked > 80 && rect.minX == 20 && rect.minY == 30)
    }
}
