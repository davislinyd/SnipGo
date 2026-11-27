import CoreGraphics

public enum Geometry {
    /// 小於此距離（point）視為單擊。
    static let dragThreshold: CGFloat = 4

    public static func isDrag(from start: CGPoint, to end: CGPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) >= dragThreshold
    }

    public static func selectionRect(from start: CGPoint, to end: CGPoint, within bounds: CGRect) -> CGRect {
        CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y),
            width: abs(end.x - start.x), height: abs(end.y - start.y)
        ).intersection(bounds)
    }

    /// 將 view 座標（point，原點左上）轉為影像像素座標。四邊各自取整，避免寬高累積誤差。
    public static func pixelRect(for selection: CGRect, viewSize: CGSize, imageSize: CGSize) -> CGRect {
        let sx = imageSize.width / viewSize.width
        let sy = imageSize.height / viewSize.height
        let minX = (selection.minX * sx).rounded()
        let minY = (selection.minY * sy).rounded()
        let maxX = (selection.maxX * sx).rounded()
        let maxY = (selection.maxY * sy).rounded()
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            .intersection(CGRect(origin: .zero, size: imageSize))
    }

    /// 影像置中放進 `bounds`；`maxScale` 為每個像素最多佔幾個 point。
    public static func fitRect(_ imageSize: CGSize, in bounds: CGRect, maxScale: CGFloat) -> CGRect {
        let scale = min(maxScale, bounds.width / imageSize.width, bounds.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(origin: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), size: size)
    }

    /// 顯示範圍內的點（原點左上）轉為影像像素座標，超出時夾在邊緣。
    public static func imagePoint(_ point: CGPoint, in displayed: CGRect, imageSize: CGSize) -> CGPoint {
        CGPoint(
            x: min(max((point.x - displayed.minX) * imageSize.width / displayed.width, 0), imageSize.width),
            y: min(max((point.y - displayed.minY) * imageSize.height / displayed.height, 0), imageSize.height))
    }

    /// AppKit 座標（原點左下）：靠 `visibleFrame` 右下角，放不下時仍留在螢幕內。
    public static func cornerOrigin(size: CGSize, in visibleFrame: CGRect, margin: CGFloat) -> CGPoint {
        CGPoint(
            x: max(visibleFrame.maxX - size.width - margin, visibleFrame.minX),
            y: max(min(visibleFrame.minY + margin, visibleFrame.maxY - size.height), visibleFrame.minY))
    }
}
