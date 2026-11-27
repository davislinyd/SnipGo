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
}
