import CoreGraphics
import Testing

@testable import SnipGoCore

/// 座標原點在左上。
struct OCRTextAssemblerTests {
    func line(_ text: String, x: Double, y: Double, width: Double = 0.2, height: Double = 0.08) -> TextLine {
        TextLine(text: text, box: CGRect(x: x, y: y, width: width, height: height))
    }

    @Test func ordersRowsTopToBottom() {
        let lines = [line("third", x: 0, y: 0.5), line("first", x: 0, y: 0.1), line("second", x: 0, y: 0.3)]
        #expect(OCRTextAssembler.assemble(lines) == "first\nsecond\nthird")
    }

    @Test func joinsSameRowLeftToRightDespiteVerticalJitter() {
        let lines = [line("A-2026-1127", x: 0.4, y: 0.72, height: 0.065), line("訂單編號", x: 0.03, y: 0.719)]
        #expect(OCRTextAssembler.assemble(lines) == "訂單編號 A-2026-1127")
    }

    @Test func keepsTightlySpacedRowsApart() {
        let lines = [line("upper", x: 0.5, y: 0.10), line("lower", x: 0, y: 0.16)]
        #expect(OCRTextAssembler.assemble(lines) == "upper\nlower")
    }

    @Test func joinsSmallTextBesideLargeHeading() {
        let lines = [line("標題", x: 0, y: 0.1, height: 0.2), line("副註", x: 0.5, y: 0.2, height: 0.06)]
        #expect(OCRTextAssembler.assemble(lines) == "標題 副註")
    }

    @Test func emptyInputGivesEmptyString() {
        #expect(OCRTextAssembler.assemble([]) == "")
    }
}
