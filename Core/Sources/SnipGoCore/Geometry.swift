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

    /// AppKit 座標（原點左下）。預設在游標右下方，放不下就翻到另一側，最後限制在可見範圍內。
    public static func panelOrigin(near point: CGPoint, size: CGSize, visibleFrame: CGRect, gap: CGFloat = 12) -> CGPoint {
        var x = point.x + gap
        var y = point.y - gap - size.height
        if x + size.width > visibleFrame.maxX { x = point.x - gap - size.width }
        if y < visibleFrame.minY { y = point.y + gap }
        return CGPoint(
            x: min(max(x, visibleFrame.minX), visibleFrame.maxX - size.width),
            y: min(max(y, visibleFrame.minY), visibleFrame.maxY - size.height))
    }
}
