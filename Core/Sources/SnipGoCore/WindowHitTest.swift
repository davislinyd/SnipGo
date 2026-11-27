import CoreGraphics

/// `frame` 為 CG 全域座標（原點在主螢幕左上，y 向下）。
public struct WindowInfo: Equatable, Sendable {
    public let id: UInt32
    public let frame: CGRect
    public let layer: Int
    public let ownerPID: Int32
    public let alpha: Double

    public init(id: UInt32, frame: CGRect, layer: Int, ownerPID: Int32, alpha: Double) {
        self.id = id
        self.frame = frame
        self.layer = layer
        self.ownerPID = ownerPID
        self.alpha = alpha
    }
}

public enum WindowHitTest {
    static let minimumSide: CGFloat = 40

    /// 保留原順序（由前到後）。
    public static func selectable(_ windows: [WindowInfo], excludingPID: Int32) -> [WindowInfo] {
        windows.filter {
            $0.layer == 0 && $0.ownerPID != excludingPID && $0.alpha > 0
                && $0.frame.width >= minimumSide && $0.frame.height >= minimumSide
        }
    }

    public static func topmost(at point: CGPoint, in windows: [WindowInfo]) -> WindowInfo? {
        windows.first { $0.frame.contains(point) }
    }
}
