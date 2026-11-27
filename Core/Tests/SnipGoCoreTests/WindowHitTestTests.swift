import CoreGraphics
import Testing

@testable import SnipGoCore

struct WindowHitTestTests {
    func window(_ id: UInt32, _ frame: CGRect, layer: Int = 0, pid: Int32 = 1, alpha: Double = 1) -> WindowInfo {
        WindowInfo(id: id, frame: frame, layer: layer, ownerPID: pid, alpha: alpha)
    }

    let big = CGRect(x: 0, y: 0, width: 500, height: 500)

    @Test func picksFrontmostWindowUnderPoint() {
        let windows = [window(1, CGRect(x: 0, y: 0, width: 100, height: 100)), window(2, big)]
        #expect(WindowHitTest.topmost(at: CGPoint(x: 50, y: 50), in: windows)?.id == 1)
        #expect(WindowHitTest.topmost(at: CGPoint(x: 200, y: 200), in: windows)?.id == 2)
        #expect(WindowHitTest.topmost(at: CGPoint(x: 900, y: 900), in: windows) == nil)
    }

    @Test func keepsOnlySelectableWindowsInOrder() {
        let windows = [
            window(1, big, layer: 25),
            window(2, big, pid: 99),
            window(3, big, alpha: 0),
            window(4, CGRect(x: 0, y: 0, width: 20, height: 20)),
            window(5, big),
            window(6, big),
        ]
        #expect(WindowHitTest.selectable(windows, excludingPID: 99).map(\.id) == [5, 6])
    }
}
