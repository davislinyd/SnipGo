import CoreGraphics
import Testing

@testable import SnipGoCore

struct GeometryTests {
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)

    @Test func selectionRectNormalizesAnyDragDirection() {
        let rect = Geometry.selectionRect(from: CGPoint(x: 300, y: 200), to: CGPoint(x: 100, y: 50), within: bounds)
        #expect(rect == CGRect(x: 100, y: 50, width: 200, height: 150))
    }

    @Test func selectionRectClampsToStartingDisplay() {
        let rect = Geometry.selectionRect(from: CGPoint(x: 900, y: 700), to: CGPoint(x: 1500, y: -40), within: bounds)
        #expect(rect == CGRect(x: 900, y: 0, width: 100, height: 700))
    }

    @Test(arguments: [(3.0, 0.0, false), (0.0, 3.9, false), (4.0, 0.0, true), (-3.0, -3.0, true)])
    func dragThreshold(dx: Double, dy: Double, expected: Bool) {
        #expect(Geometry.isDrag(from: .zero, to: CGPoint(x: dx, y: dy)) == expected)
    }

    @Test func pixelRectScalesToRetinaImage() {
        let rect = Geometry.pixelRect(
            for: CGRect(x: 10, y: 20, width: 100, height: 50),
            viewSize: CGSize(width: 1000, height: 800),
            imageSize: CGSize(width: 2000, height: 1600))
        #expect(rect == CGRect(x: 20, y: 40, width: 200, height: 100))
    }

    @Test func pixelRectRoundsEdgesAndClampsToImage() {
        let rect = Geometry.pixelRect(
            for: CGRect(x: 0.3, y: 0, width: 2000, height: 10.2),
            viewSize: CGSize(width: 1000, height: 800),
            imageSize: CGSize(width: 2000, height: 1600))
        #expect(rect == CGRect(x: 1, y: 0, width: 1999, height: 20))
    }

    @Test func pixelPointMatchesPixelRectEdges() {
        let view = CGSize(width: 1000, height: 800), image = CGSize(width: 2000, height: 1600)
        let start = CGPoint(x: 10.3, y: 20.8), end = CGPoint(x: 110.6, y: 70.2)
        let rect = Geometry.pixelRect(
            for: Geometry.selectionRect(from: start, to: end, within: bounds), viewSize: view, imageSize: image)
        #expect(Geometry.pixelPoint(start, viewSize: view, imageSize: image) == CGPoint(x: rect.minX, y: rect.minY))
        #expect(Geometry.pixelPoint(end, viewSize: view, imageSize: image) == CGPoint(x: rect.maxX, y: rect.maxY))
    }

    @Test func pixelPointClampsToImage() {
        let point = Geometry.pixelPoint(
            CGPoint(x: -5, y: 900), viewSize: CGSize(width: 1000, height: 800), imageSize: CGSize(width: 2000, height: 1600))
        #expect(point == CGPoint(x: 0, y: 1600))
    }

    @Test func calloutSitsBottomRightWhenItFits() {
        let origin = Geometry.calloutOrigin(
            size: CGSize(width: 100, height: 50), near: CGPoint(x: 300, y: 200), offset: 14, in: bounds)
        #expect(origin == CGPoint(x: 314, y: 214))
    }

    @Test func calloutFlipsAwayFromEdges() {
        let origin = Geometry.calloutOrigin(
            size: CGSize(width: 100, height: 50), near: CGPoint(x: 950, y: 780), offset: 14, in: bounds)
        #expect(origin == CGPoint(x: 836, y: 716))
    }

    // AppKit 座標：原點在左下，y 向上。
    @Test func cornerOriginSitsAtBottomRightWithMargin() {
        let origin = Geometry.cornerOrigin(
            size: CGSize(width: 280, height: 300), in: CGRect(x: 0, y: 70, width: 1710, height: 1000), margin: 16)
        #expect(origin == CGPoint(x: 1414, y: 86))
    }

    @Test func cornerOriginFollowsOffsetScreen() {
        let origin = Geometry.cornerOrigin(
            size: CGSize(width: 280, height: 300), in: CGRect(x: -1920, y: -200, width: 1920, height: 1080), margin: 16)
        #expect(origin == CGPoint(x: -296, y: -184))
    }

    @Test func cornerOriginKeepsOversizedPanelAnchoredInsideScreen() {
        let origin = Geometry.cornerOrigin(
            size: CGSize(width: 280, height: 300), in: CGRect(x: 0, y: 0, width: 200, height: 200), margin: 16)
        #expect(origin == .zero)
    }

    @Test func fitRectCentersWithoutExceedingMaxScale() {
        let rect = Geometry.fitRect(
            CGSize(width: 200, height: 120), in: CGRect(x: 10, y: 20, width: 600, height: 400), maxScale: 0.5)
        #expect(rect == CGRect(x: 260, y: 190, width: 100, height: 60))
    }

    @Test func fitRectShrinksLargeImage() {
        let rect = Geometry.fitRect(
            CGSize(width: 2000, height: 1000), in: CGRect(x: 0, y: 0, width: 500, height: 400), maxScale: 0.5)
        #expect(rect == CGRect(x: 0, y: 75, width: 500, height: 250))
    }

    @Test func imagePointMapsFromDisplayedRectAndClamps() {
        let displayed = CGRect(x: 100, y: 50, width: 200, height: 100)
        let size = CGSize(width: 800, height: 400)
        #expect(Geometry.imagePoint(CGPoint(x: 150, y: 75), in: displayed, imageSize: size) == CGPoint(x: 200, y: 100))
        #expect(Geometry.imagePoint(CGPoint(x: 0, y: 500), in: displayed, imageSize: size) == CGPoint(x: 0, y: 400))
    }

    @Test func zoomKeepsAnchorOverSameImagePoint() {
        let frame = CGRect(x: 100, y: 50, width: 200, height: 100)
        let zoomed = Geometry.zoomed(frame, to: CGSize(width: 400, height: 200), around: CGPoint(x: 150, y: 75))
        #expect(zoomed == CGRect(x: 50, y: 25, width: 400, height: 200))
    }

    @Test func clampFillsAreaWhenLargerAndStaysInsideWhenSmaller() {
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        // 寬比區域大：右緣不可露白；高比區域小：不可超出上緣。
        #expect(Geometry.clamped(CGRect(x: -900, y: -50, width: 1500, height: 300), in: area)
            == CGRect(x: -500, y: 0, width: 1500, height: 300))
        #expect(Geometry.clamped(CGRect(x: 100, y: 700, width: 1500, height: 300), in: area)
            == CGRect(x: 0, y: 500, width: 1500, height: 300))
    }
}

struct StageLayoutTests {
    let screen = CGSize(width: 1470, height: 956)
    let dock = CGSize(width: 600, height: 150)

    func layout(_ size: CGSize, at source: CGPoint?) -> StageLayout {
        Geometry.stageLayout(imageSize: size, source: source, dockSize: dock, screen: screen, topInset: 33)
    }

    @Test func keepsImageInPlaceWithDockBelow() {
        let result = layout(CGSize(width: 400, height: 240), at: CGPoint(x: 500, y: 100))
        #expect(result.image == CGRect(x: 500, y: 100, width: 400, height: 240))
        #expect(result.dock == CGRect(x: 400, y: 352, width: 600, height: 150))
    }

    @Test func dockStaysInsideScreenHorizontally() {
        #expect(layout(CGSize(width: 100, height: 100), at: CGPoint(x: 0, y: 100)).dock.minX == 16)
        #expect(layout(CGSize(width: 100, height: 100), at: CGPoint(x: 1370, y: 100)).dock.maxX == 1454)
    }

    @Test func putsDockAboveWhenNoRoomBelow() {
        let result = layout(CGSize(width: 400, height: 200), at: CGPoint(x: 500, y: 700))
        #expect(result.image.origin == CGPoint(x: 500, y: 700))
        #expect(result.dock.minY == 538)
    }

    @Test func movesImageUpOnlyWhenDockFitsNeitherSide() {
        let result = layout(CGSize(width: 400, height: 700), at: CGPoint(x: 500, y: 150))
        #expect(result.image.origin == CGPoint(x: 500, y: 78))
        #expect(result.dock.minY == 790)
    }

    @Test func scalesOversizedImageAboveDock() {
        let result = layout(screen, at: .zero)
        #expect(result.image.minY >= 49 && result.image.maxY + 12 <= result.dock.minY + 0.001)
        #expect(result.dock.maxY <= 940.001)
        #expect(abs(result.image.width / result.image.height - screen.width / screen.height) < 0.001)
        #expect(abs(result.image.midX - 735) < 0.001)
    }

    @Test func clampsPartiallyOffscreenSource() {
        let result = layout(CGSize(width: 400, height: 300), at: CGPoint(x: -100, y: 50))
        #expect(result.image.origin == CGPoint(x: 0, y: 50))
    }

    @Test func centersWhenSourceUnknown() {
        let result = layout(CGSize(width: 400, height: 200), at: nil)
        #expect(result.image.origin == CGPoint(x: 535, y: 378))
    }
}

struct AngleSnappingTests {
    func angle(_ p: CGPoint, _ anchor: CGPoint) -> CGFloat {
        atan2(p.y - anchor.y, p.x - anchor.x) * 180 / .pi
    }

    @Test(arguments: [(5.0, 0.0), (10.0, 15.0), (-52.0, -45.0), (88.0, 90.0), (-179.0, -180.0), (127.0, 120.0)])
    func directionSnapsToFifteenDegreesKeepingLength(input: Double, expected: Double) {
        let anchor = CGPoint(x: 40, y: 30)
        let radians = input * .pi / 180
        let point = CGPoint(x: anchor.x + 200 * cos(radians), y: anchor.y + 200 * sin(radians))
        let snapped = Geometry.snapped(point, around: anchor)
        #expect(abs(hypot(snapped.x - anchor.x, snapped.y - anchor.y) - 200) < 0.001)
        // ±180° 是同一方向。
        let difference = (angle(snapped, anchor) - expected).truncatingRemainder(dividingBy: 360)
        #expect(min(abs(difference), 360 - abs(difference)) < 0.001)
    }

    @Test func samePointStaysPut() {
        let point = CGPoint(x: 3, y: 4)
        #expect(Geometry.snapped(point, around: point) == point)
    }
}

struct SidePanelTests {
    let screen = CGSize(width: 1470, height: 956)
    let size = CGSize(width: 220, height: 360)

    func place(_ obstacles: [CGRect]) -> (frame: CGRect, isClear: Bool) {
        Geometry.sidePanel(size: size, avoiding: obstacles, screen: screen, topInset: 33)
    }

    @Test func prefersTopRightCorner() {
        let result = place([CGRect(x: 400, y: 300, width: 500, height: 200)])
        #expect(result.frame == CGRect(x: 1470 - 16 - 220, y: 33 + 16, width: 220, height: 360))
        #expect(result.isClear)
    }

    @Test func movesLeftWhenRightIsCovered() {
        let result = place([CGRect(x: 690, y: 130, width: 760, height: 270)])
        #expect(result.frame.origin == CGPoint(x: 16, y: 49) && result.isClear)
    }

    @Test func reportsWhenNeitherSideIsFree() {
        let result = place([CGRect(x: 0, y: 40, width: 1470, height: 800)])
        #expect(result.frame.origin == CGPoint(x: 1234, y: 49) && !result.isClear)
    }
}


struct AlignmentTests {
    let target = CGRect(x: 100, y: 100, width: 200, height: 100)

    @Test func snapsLeftEdgeWithinThreshold() {
        let result = Geometry.alignment(
            of: CGRect(x: 104, y: 400, width: 50, height: 30), to: [target], threshold: 6)
        #expect(result.offset == CGVector(dx: -4, dy: 0))
        #expect(result.guides == [AlignmentGuide(axis: .vertical, position: 100, span: 100...430)])
    }

    @Test func ignoresLinesBeyondThreshold() {
        let result = Geometry.alignment(
            of: CGRect(x: 110, y: 400, width: 50, height: 30), to: [target], threshold: 6)
        #expect(result.offset == .zero && result.guides.isEmpty)
    }

    @Test func snapsCentersOnBothAxesIndependently() {
        // 中心 (203, 147) 對到目標中心 (200, 150)。
        let result = Geometry.alignment(
            of: CGRect(x: 183, y: 137, width: 40, height: 20), to: [target], threshold: 6)
        #expect(result.offset == CGVector(dx: -3, dy: 3))
        #expect(result.guides == [
            AlignmentGuide(axis: .vertical, position: 200, span: 100...200),
            AlignmentGuide(axis: .horizontal, position: 150, span: 100...300),
        ])
    }

    @Test func picksNearestCandidate() {
        let other = CGRect(x: 498, y: 0, width: 10, height: 10)
        // 右緣 503：離 other 左緣 498 差 5，離 other 中心 503 差 0。
        let result = Geometry.alignment(
            of: CGRect(x: 403, y: 300, width: 100, height: 40), to: [target, other], threshold: 6)
        #expect(result.offset == .zero)
        #expect(result.guides == [AlignmentGuide(axis: .vertical, position: 503, span: 0...340)])
    }

    @Test func flatLineAlignsWithBoxTop() {
        // 水平直線的外接框高度為 0，上中下三條線重合。
        let result = Geometry.alignment(
            of: CGRect(x: 500, y: 97, width: 300, height: 0), to: [target], threshold: 6)
        #expect(result.offset == CGVector(dx: 0, dy: 3))
        #expect(result.guides == [AlignmentGuide(axis: .horizontal, position: 100, span: 100...800)])
    }
}
