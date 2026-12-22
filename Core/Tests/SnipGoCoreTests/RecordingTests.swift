import CoreGraphics
import Foundation
import Testing

@testable import SnipGoCore

struct RecordingTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test func freeRatioKeepsRect() {
        let rect = CGRect(x: 100, y: 100, width: 300, height: 200)
        #expect(RecordingGeometry.fitted(rect, ratio: nil, within: screen) == rect)
    }

    @Test func ratioKeepsWidthAndCenter() {
        let rect = CGRect(x: 100, y: 100, width: 320, height: 100)
        let fitted = RecordingGeometry.fitted(rect, ratio: AspectRatio.wide.value, within: screen)
        #expect(fitted == CGRect(x: 100, y: 60, width: 320, height: 180))
        #expect(fitted.midX == rect.midX && fitted.midY == rect.midY)
    }

    @Test func ratioShrinksToFitScreen() {
        let rect = CGRect(x: 0, y: 0, width: 1440, height: 100)
        let fitted = RecordingGeometry.fitted(rect, ratio: AspectRatio.square.value, within: screen)
        #expect(fitted.size == CGSize(width: 900, height: 900))
        #expect(screen.contains(fitted))
    }

    @Test func ratioPushesBackInsideScreen() {
        let rect = CGRect(x: 1200, y: 850, width: 240, height: 50)
        let fitted = RecordingGeometry.fitted(rect, ratio: AspectRatio.standard.value, within: screen)
        #expect(fitted.size == CGSize(width: 240, height: 180))
        #expect(fitted.maxX == 1440 && fitted.maxY == 900)
    }

    @Test func outputSizeIsEven() {
        let size = RecordingGeometry.outputSize(points: CGSize(width: 333.5, height: 201), scale: 2, maxSide: 4096)
        #expect(size == CGSize(width: 666, height: 402))
    }

    @Test func outputSizeCapsLongSide() {
        let size = RecordingGeometry.outputSize(points: CGSize(width: 2560, height: 1440), scale: 2, maxSide: 4096)
        #expect(size == CGSize(width: 4096, height: 2304))
    }

    @Test func tinyOutputSizeStaysValid() {
        #expect(RecordingGeometry.outputSize(points: CGSize(width: 0.4, height: 1), scale: 1, maxSide: 960)
            == CGSize(width: 2, height: 2))
    }

    @Test func gifUsesOneX() {
        let size = RecordingGeometry.outputSize(points: CGSize(width: 1200, height: 600), scale: 2, format: .gif)
        #expect(size == CGSize(width: 960, height: 480))
        let video = RecordingGeometry.outputSize(points: CGSize(width: 1200, height: 600), scale: 2, format: .mp4)
        #expect(video == CGSize(width: 2400, height: 1200))
    }

    @Test func frameTimesAreEvenlySpaced() {
        let times = RecordingGeometry.frameTimes(duration: 2.5, fps: 12)
        #expect(times.count == 30)
        #expect(times.first == 0)
        #expect(abs(times[1] - 1.0 / 12) < 1e-9)
        #expect(times.last! < 2.5)
        #expect(RecordingGeometry.frameTimes(duration: 0.01, fps: 12) == [0])
    }

    @Test func alignedRectIsOnPixelGrid() {
        let rect = CGRect(x: 701, y: 136.125, width: 413, height: 309.75)
        let aligned = RecordingGeometry.pixelAligned(rect, scale: 2, within: screen)
        #expect(aligned == CGRect(x: 701, y: 136, width: 413, height: 310))
        let pixels = RecordingGeometry.outputSize(points: aligned.size, scale: 2, maxSide: 4096)
        #expect(pixels == CGSize(width: 826, height: 620))
    }

    @Test func alignedRectHasEvenPixelsAtOneX() {
        let aligned = RecordingGeometry.pixelAligned(
            CGRect(x: 10.6, y: 3.2, width: 301, height: 99.4), scale: 1, within: screen)
        #expect(aligned == CGRect(x: 10, y: 3, width: 300, height: 98))
    }

    @Test func alignedRectStaysOnScreen() {
        let aligned = RecordingGeometry.pixelAligned(
            CGRect(x: 1139.75, y: 599.75, width: 300.25, height: 300.25), scale: 2, within: screen)
        #expect(aligned.maxX <= 1440 && aligned.maxY <= 900)
        #expect((aligned.minX * 2).rounded() == aligned.minX * 2)
    }

    @Test func watermarkTilesCoverRotatedCanvas() {
        let canvas = CGSize(width: 800, height: 450), tile = CGSize(width: 120, height: 30)
        let points = RecordingGeometry.watermarkTiles(canvas: canvas, tile: tile, gap: CGSize(width: 60, height: 60))
        let radius = hypot(canvas.width, canvas.height) / 2
        #expect(points.map(\.x).min()! <= -radius && points.map { $0.x + tile.width }.max()! >= radius)
        #expect(points.map(\.y).min()! <= -radius && points.map { $0.y + tile.height }.max()! >= radius)
        // 相鄰兩列錯開半格。
        let rows = Dictionary(grouping: points, by: \.y).sorted { $0.key < $1.key }
        let first = rows[0].value.map(\.x).sorted(), second = rows[1].value.map(\.x).sorted()
        #expect(abs(abs(second[0] - first[0]).truncatingRemainder(dividingBy: 180) - 90) < 1e-9)
    }

    @Test func panelGoesBelowThenAbove() {
        let size = CGSize(width: 200, height: 100)
        let below = RecordingGeometry.panelOrigin(
            size: size, around: CGRect(x: 100, y: 100, width: 400, height: 300), in: screen, gap: 10)
        #expect(below == CGPoint(x: 200, y: 410))
        let above = RecordingGeometry.panelOrigin(
            size: size, around: CGRect(x: 0, y: 700, width: 100, height: 180), in: screen, gap: 10)
        #expect(above == CGPoint(x: 0, y: 590))
        let inside = RecordingGeometry.panelOrigin(size: size, around: screen, in: screen, gap: 10)
        #expect(inside == CGPoint(x: 620, y: 790))
    }

    @Test func frameRateIsRememberedPerFormat() {
        var options = RecordingOptions()
        #expect(options.frameRate == 30)
        options.frameRate = 60
        options.format = .gif
        #expect(options.frameRate == 12)
        options.frameRate = 8
        options.format = .mp4
        #expect(options.frameRate == 60)
    }

    @Test func invalidSavedFrameRateFallsBack() throws {
        let json = #"{"format":"gif","aspectRatio":"free","watermark":{"isEnabled":false,"text":"","direction":"rising","opacity":0.3},"mp4FrameRate":30,"gifFrameRate":999}"#
        let options = try JSONDecoder().decode(RecordingOptions.self, from: Data(json.utf8))
        #expect(options.frameRate == 12)
    }

    @Test func watermarkNeedsText() {
        var watermark = Watermark()
        watermark.isEnabled = true
        watermark.text = "  "
        #expect(!watermark.isVisible)
        watermark.text = "SnipGo"
        #expect(watermark.isVisible)
    }
}
