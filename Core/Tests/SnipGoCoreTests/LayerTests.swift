import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import SnipGoCore

struct LayerOrderTests {
    let area = CGRect(x: 0, y: 0, width: 100, height: 100)
    var line: Annotation { arrow(CGPoint(x: 0, y: 50), CGPoint(x: 100, y: 50), .red) }
    var step: Annotation { .step(at: CGPoint(x: 50, y: 50), color: .red, size: 28) }

    @Test func newLayersGetTheDefaultPositionOfTheirKind() {
        var layers: [AnnotationLayer] = []
        layers.insert(line)
        layers.insert(.spotlight(area))
        #expect(layers.insert(.mosaic(area)) == 0)
        layers.insert(.mosaic(area.insetBy(dx: 1, dy: 1)))
        layers.insert(step)
        // 由下到上：馬賽克（依新增順序）、聚光燈、其他。
        #expect(layers.map(\.annotation) == [
            .mosaic(area), .mosaic(area.insetBy(dx: 1, dy: 1)), .spotlight(area), line, step,
        ])
        #expect(Set(layers.map(\.id)).count == 5)
    }

    /// 使用者調整過順序後，新聚光燈仍蓋在既有馬賽克上面。
    @Test func defaultPositionFollowsReorderedLayers() {
        var layers = [line, .mosaic(area), step].layers
        #expect(layers.insert(.spotlight(area)) == 2)
    }

    @Test func stepNumbersFollowCreationNotStackingOrder() {
        var layers: [AnnotationLayer] = []
        for _ in 0..<3 { layers.insert(step) }
        let ids = layers.map(\.id)
        layers.swapAt(0, 2)
        layers[0].isHidden = true
        #expect(ids.map { layers.stepNumbers[$0] } == [1, 2, 3])
        layers.removeAll { $0.id == ids[1] }
        #expect(layers.stepNumbers[ids[2]] == 2)
    }

    @Test func topmostFollowsStackingOrderAndSkipsHidden() {
        var layers = [line, .spotlight(area), .mosaic(area)].layers
        func top() -> Int? {
            layers.topmost(at: CGPoint(x: 50, y: 50), tolerance: 4, unit: 1, includingInterior: true)
        }
        #expect(top() == 2)
        layers[2].isHidden = true
        #expect(top() == 1)
        layers[1].isHidden = true
        #expect(top() == 0)
        layers[0].isHidden = true
        #expect(top() == nil)
    }

    /// 再次開啟時依建立順序復原，與疊放順序無關。
    @Test func reopenedHistoryUndoesNewestFirst() {
        let layers = [
            AnnotationLayer(id: 3, annotation: .mosaic(area)), AnnotationLayer(id: 1, annotation: line),
            AnnotationLayer(id: 2, annotation: step),
        ]
        var history = AnnotationHistory(items: layers)
        history.undo()
        #expect(history.items.map(\.id) == [1, 2])
        history.undo()
        #expect(history.items.map(\.id) == [1])
    }

    @Test func addReturnsTheInsertedIndex() {
        var history = AnnotationHistory()
        #expect(history.add(line) == 0)
        #expect(history.add(.mosaic(area)) == 0)
        #expect(history.add(step) == 2)
        history.undo()
        #expect(history.annotations == [.mosaic(area), line])
    }
}

struct LayerGroupTests {
    let area = CGRect(x: 0, y: 0, width: 100, height: 100)
    var step: Annotation { .step(at: CGPoint(x: 50, y: 50), color: .red, size: 28) }
    /// 由下到上 id 1…4。
    var four: [AnnotationLayer] { Array(repeating: step, count: 4).layers }

    @Test func joiningUngroupedLayersMakesANewGroupAboveTheTarget() {
        var layers = four
        layers.join(4, onto: 1)
        #expect(layers.map(\.id) == [1, 4, 2, 3])
        #expect(layers.map(\.group) == [1, 1, nil, nil])
        layers.join(3, onto: 2)
        #expect(layers.map(\.group) == [1, 1, 2, 2])
    }

    @Test func joiningAGroupedTargetAddsToItsGroup() {
        var layers = four
        layers.join(2, onto: 1)
        layers.join(4, onto: 2)
        #expect(layers.map(\.id) == [1, 2, 4, 3])
        #expect(layers.map(\.group) == [1, 1, 1, nil])
    }

    @Test func movingSetsGroupAndKeepsOrder() {
        var layers = four
        layers.join(2, onto: 1)
        // 移出群組到最上層。
        layers.move([2], above: 4, group: nil)
        #expect(layers.map(\.id) == [1, 3, 4, 2])
        #expect(layers.map(\.group) == [1, nil, nil, nil])
        layers.dissolveLoneGroups()
        #expect(layers.allSatisfy { $0.group == nil })
        // 整組移動。
        layers.join(4, onto: 3)
        layers.move([3, 4], above: nil, group: 2)
        #expect(layers.map(\.id) == [3, 4, 1, 2])
        #expect(layers.map(\.group) == [2, 2, nil, nil])
    }

    @Test func movingOntoItselfDoesNothing() {
        var layers = four
        layers.move([2], above: 2, group: nil)
        layers.join(3, onto: 3)
        #expect(layers == four)
    }

    @Test func newLayersDoNotSplitAGroup() {
        var layers = [Annotation.mosaic(area), step, .mosaic(area)].layers
        layers.join(3, onto: 1)
        layers.join(2, onto: 3)
        // 由下到上：馬賽克 1、馬賽克 3、編號章 2，同一群組。
        #expect(layers.insert(.mosaic(area)) == 3)
        #expect(layers.map(\.group) == [1, 1, 1, nil])
    }

    /// Shift 點選加入：貼著群組放在原本那一側。
    @Test func gatheringKeepsTheSideItCameFrom() {
        var layers = Array(repeating: step, count: 5).layers
        layers.gather(4, with: 2)
        // 4 在 2 上方：放到群組最上面，3 不動。
        #expect(layers.map(\.id) == [1, 2, 4, 3, 5])
        #expect(layers.map(\.group) == [nil, 1, 1, nil, nil])
        layers.gather(1, with: 4)
        // 1 在群組下方：放到群組最下面。
        #expect(layers.map(\.id) == [1, 2, 4, 3, 5])
        #expect(layers.map(\.group) == [1, 1, 1, nil, nil])
        layers.gather(5, with: 2)
        #expect(layers.map(\.id) == [1, 2, 4, 5, 3])
        #expect(layers.map(\.group) == [1, 1, 1, 1, nil])
        // 已在群組中不變。
        let before = layers
        layers.gather(2, with: 4)
        #expect(layers == before)
    }

    @Test func gatheringMovesALayerOutOfItsOldGroup() {
        var layers = four
        layers.gather(2, with: 1)
        layers.gather(4, with: 3)
        layers.gather(3, with: 1)
        #expect(layers.map(\.id) == [1, 2, 3, 4])
        #expect(layers.map(\.group) == [1, 1, 1, 2])
        layers.dissolveLoneGroups()
        #expect(layers.map(\.group) == [1, 1, 1, nil])
    }

    @Test func leavingFromTheMiddleMovesAboveTheGroup() {
        var layers = four
        layers.gather(2, with: 1)
        layers.gather(3, with: 2)
        layers.leaveGroup(2)
        #expect(layers.map(\.id) == [1, 3, 2, 4])
        #expect(layers.map(\.group) == [1, 1, nil, nil])
        // 在邊緣只清掉群組。
        layers.leaveGroup(1)
        #expect(layers.map(\.id) == [1, 3, 2, 4])
        #expect(layers.map(\.group) == [nil, 1, nil, nil])
    }

    @Test func undoRestoresGroups() {
        var history = AnnotationHistory(items: four)
        var grouped = history.items
        grouped.join(3, onto: 1)
        history.apply(grouped)
        history.undo()
        #expect(history.items == four)
        history.redo()
        #expect(history.items.map(\.group) == [1, 1, nil, nil])
    }
}

/// 座標原點在左上；unit = 1。
struct LayerRenderingTests {
    let white = makeCanvas(width: 200, height: 120) { _ in .init(gray: 1, alpha: 1) }
    let line = Annotation.line(
        points: [CGPoint(x: 10, y: 60), CGPoint(x: 190, y: 60)], style: LineStyle(color: .red, width: 8),
        hasArrow: false)

    func isRed(_ p: [UInt8]) -> Bool { p[0] > 200 && p[1] < 110 && p[2] < 110 }
    func render(_ layers: [AnnotationLayer], over image: CGImage? = nil) throws -> CGImage {
        try #require(Renderer.annotated(image ?? white, layers, unit: 1))
    }

    @Test func mosaicCoversTheLayersBelowIt() throws {
        let area = CGRect(x: 0, y: 0, width: 96, height: 120)
        let below = try render([.mosaic(area), line].layers)
        #expect(isRed(pixel(below, x: 50, y: 60)))
        let above = try render([line, .mosaic(area)].layers)
        #expect(pixel(above, x: 50, y: 60)[1] > 250)
        #expect(isRed(pixel(above, x: 150, y: 60)))
    }

    @Test func spotlightDimsOnlyTheLayersBelowIt() throws {
        let corner = Annotation.spotlight(CGRect(x: 0, y: 0, width: 10, height: 10))
        #expect(isRed(pixel(try render([corner, line].layers), x: 100, y: 60)))
        let dimmed = pixel(try render([line, corner].layers), x: 100, y: 60)
        #expect(dimmed[0] < 160 && dimmed[0] > 60)
    }

    /// 多個聚光燈共用一層暗場，位置在最上面的聚光燈；彼此的亮區不會被壓暗。
    @Test func spotlightsShareOneDimAtTheTopmostPosition() throws {
        let image = try render([
            .spotlight(CGRect(x: 0, y: 0, width: 40, height: 40)), line,
            .spotlight(CGRect(x: 160, y: 40, width: 40, height: 40)),
        ].layers)
        #expect(pixel(image, x: 10, y: 10)[0] > 250)
        #expect(isRed(pixel(image, x: 180, y: 60)))
        #expect(pixel(image, x: 100, y: 60)[0] < 160)
        #expect((90...140).contains(pixel(image, x: 100, y: 10)[0]))
    }

    @Test func hiddenLayersAreNotDrawn() throws {
        var layers = [line, .spotlight(CGRect(x: 0, y: 0, width: 10, height: 10))].layers
        layers[0].isHidden = true
        layers[1].isHidden = true
        let image = try render(layers)
        #expect(pixel(image, x: 100, y: 60) == pixel(white, x: 100, y: 60))
    }

    /// 隱藏的馬賽克不輸出，辨識用影像也一樣。
    @Test func redactionIgnoresHiddenMosaic() {
        var layers = [Annotation.mosaic(CGRect(x: 0, y: 0, width: 24, height: 24))].layers
        layers[0].isHidden = true
        #expect(Renderer.redacted(white, layers, unit: 1) === white)
    }
}

struct MultilineTextTests {
    let white = makeCanvas(width: 240, height: 160) { _ in .init(gray: 1, alpha: 1) }
    let style = TextStyle(color: .red, fontFamily: "Menlo", size: 24)
    let origin = CGPoint(x: 20, y: 20)

    func rect(_ string: String) -> CGRect {
        Renderer.textRect(string, at: origin, style: style, unit: 1)
    }

    @Test func eachLineAddsHeightAndWidthIsTheLongestLine() {
        let one = rect("WWWW"), two = rect("WW\nWWWW"), three = rect("WW\n\nWWWW")
        #expect(abs(two.height - one.height * 2) < 3)
        #expect(abs(three.height - one.height * 3) < 4)
        #expect(two.width == one.width)
    }

    @Test func trailingEmptyLineStillTakesSpace() {
        #expect(rect("A\n").height > rect("A").height * 1.7)
    }

    @Test func secondLineIsDrawnBelowTheFirst() throws {
        let text = "WW\n標註WW"
        let image = try #require(Renderer.annotated(
            white, [Annotation.text(text, at: origin, style: style)].layers, unit: 1))
        let bounds = rect(text), firstLine = rect("WW").height
        var upper = 0, lower = 0
        for y in 0..<160 {
            for x in 0..<240 where pixel(image, x: x, y: y)[1] < 200 {
                #expect(bounds.insetBy(dx: -1, dy: -1).contains(CGPoint(x: x, y: y)))
                if CGFloat(y) < origin.y + firstLine { upper += 1 } else { lower += 1 }
            }
        }
        #expect(upper > 40 && lower > 40)
    }
}
