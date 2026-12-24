import CoreGraphics

/// 裁剪框的 8 個拖曳控制點：四角與四邊。
public enum CropHandle: CaseIterable, Sendable {
    case topLeft, topRight, bottomRight, bottomLeft
    case top, right, bottom, left

    public static let corners: [CropHandle] = [.topLeft, .topRight, .bottomRight, .bottomLeft]
    public static let edges: [CropHandle] = [.top, .right, .bottom, .left]
}

/// 裁剪範圍的幾何計算（底圖像素座標，原點左上，結果一律對齊整數像素）。
public enum CropGeometry {
    /// 四邊取整並夾在影像範圍內；涵蓋整張影像時回傳 nil（表示未裁剪）。
    public static func normalized(_ rect: CGRect, in imageSize: CGSize) -> CGRect? {
        guard imageSize.width >= 1, imageSize.height >= 1, !rect.isNull, !rect.isEmpty else { return nil }
        let full = CGRect(origin: .zero, size: imageSize)
        let r = rect.standardized
        let minX = min(max(r.minX.rounded(), 0), imageSize.width - 1)
        let minY = min(max(r.minY.rounded(), 0), imageSize.height - 1)
        let maxX = min(max(r.maxX.rounded(), minX + 1), imageSize.width)
        let maxY = min(max(r.maxY.rounded(), minY + 1), imageSize.height)
        let result = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        return result == full ? nil : result
    }

    /// 切換比例預設時，以目前框中心為準調整範圍並完全留在 `bounds` 內。
    public static func fitted(_ rect: CGRect, ratio: CGFloat?, within bounds: CGRect) -> CGRect {
        guard bounds.width >= 1, bounds.height >= 1 else { return rect }
        let fitted = RecordingGeometry.fitted(rect, ratio: ratio, within: bounds)
        let width = min(max(1, fitted.width.rounded()), bounds.width)
        let height = min(max(1, fitted.height.rounded()), bounds.height)
        let origin = CGPoint(x: (fitted.midX - width / 2).rounded(), y: (fitted.midY - height / 2).rounded())
        return Geometry.clamped(CGRect(origin: origin, size: CGSize(width: width, height: height)), in: bounds)
    }

    /// 整數像素平移，維持大小不變並留在 `bounds` 內。
    public static func moved(_ rect: CGRect, by offset: CGVector, within bounds: CGRect) -> CGRect {
        let shifted = CGRect(
            x: (rect.minX + offset.dx).rounded(), y: (rect.minY + offset.dy).rounded(),
            width: rect.width, height: rect.height)
        return Geometry.clamped(shifted, in: bounds)
    }

    /// 拖曳控制點調整範圍。`ratio` 非 nil 時維持固定寬高比。
    public static func resized(
        _ rect: CGRect, handle: CropHandle, to point: CGPoint, ratio: CGFloat?,
        within bounds: CGRect, minSide: CGFloat = 1
    ) -> CGRect {
        let minW = min(max(1, minSide), bounds.width)
        let minH = min(max(1, minSide), bounds.height)
        let px = min(max(point.x.rounded(), bounds.minX), bounds.maxX)
        let py = min(max(point.y.rounded(), bounds.minY), bounds.maxY)

        guard let ratio, ratio > 0 else {
            var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
            switch handle {
            case .topLeft:
                minX = min(px, maxX - minW)
                minY = min(py, maxY - minH)
            case .topRight:
                maxX = max(px, minX + minW)
                minY = min(py, maxY - minH)
            case .bottomRight:
                maxX = max(px, minX + minW)
                maxY = max(py, minY + minH)
            case .bottomLeft:
                minX = min(px, maxX - minW)
                maxY = max(py, minY + minH)
            case .top:
                minY = min(py, maxY - minH)
            case .bottom:
                maxY = max(py, minY + minH)
            case .left:
                minX = min(px, maxX - minW)
            case .right:
                maxX = max(px, minX + minW)
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }

        switch handle {
        case .topLeft:
            return anchoredCorner(
                anchor: CGPoint(x: rect.maxX, y: rect.maxY), signX: -1, signY: -1,
                dx: rect.maxX - px, dy: rect.maxY - py, ratio: ratio, within: bounds, minW: minW, minH: minH)
        case .topRight:
            return anchoredCorner(
                anchor: CGPoint(x: rect.minX, y: rect.maxY), signX: 1, signY: -1,
                dx: px - rect.minX, dy: rect.maxY - py, ratio: ratio, within: bounds, minW: minW, minH: minH)
        case .bottomRight:
            return anchoredCorner(
                anchor: CGPoint(x: rect.minX, y: rect.minY), signX: 1, signY: 1,
                dx: px - rect.minX, dy: py - rect.minY, ratio: ratio, within: bounds, minW: minW, minH: minH)
        case .bottomLeft:
            return anchoredCorner(
                anchor: CGPoint(x: rect.maxX, y: rect.minY), signX: -1, signY: 1,
                dx: rect.maxX - px, dy: py - rect.minY, ratio: ratio, within: bounds, minW: minW, minH: minH)
        case .left, .right:
            let isLeft = handle == .left
            let anchorX = isLeft ? rect.maxX : rect.minX
            let maxW = isLeft ? anchorX - bounds.minX : bounds.maxX - anchorX
            let maxH = bounds.height
            let desiredW = max(minW, isLeft ? anchorX - px : px - anchorX)
            let size = proportionalSize(
                desiredWidth: desiredW, maxWidth: maxW, maxHeight: maxH, ratio: ratio, minW: minW, minH: minH)
            let x = isLeft ? anchorX - size.width : anchorX
            let y = min(max((rect.midY - size.height / 2).rounded(), bounds.minY), bounds.maxY - size.height)
            return CGRect(x: x, y: y, width: size.width, height: size.height)
        case .top, .bottom:
            let isTop = handle == .top
            let anchorY = isTop ? rect.maxY : rect.minY
            let maxH = isTop ? anchorY - bounds.minY : bounds.maxY - anchorY
            let maxW = bounds.width
            let desiredH = max(minH, isTop ? anchorY - py : py - anchorY)
            let size = proportionalSize(
                desiredWidth: desiredH * ratio, maxWidth: maxW, maxHeight: maxH, ratio: ratio, minW: minW, minH: minH)
            let y = isTop ? anchorY - size.height : anchorY
            let x = min(max((rect.midX - size.width / 2).rounded(), bounds.minX), bounds.maxX - size.width)
            return CGRect(x: x, y: y, width: size.width, height: size.height)
        }
    }

    /// 在裁剪框外重新拖曳建立新框；`ratio` 非 nil 時從 `start` 往游標方向等比延伸。
    public static func created(
        from start: CGPoint, to end: CGPoint, ratio: CGFloat?,
        within bounds: CGRect, minSide: CGFloat = 1
    ) -> CGRect {
        let minW = min(max(1, minSide), bounds.width)
        let minH = min(max(1, minSide), bounds.height)
        let sx = min(max(start.x.rounded(), bounds.minX), bounds.maxX)
        let sy = min(max(start.y.rounded(), bounds.minY), bounds.maxY)
        let ex = min(max(end.x.rounded(), bounds.minX), bounds.maxX)
        let ey = min(max(end.y.rounded(), bounds.minY), bounds.maxY)

        guard let ratio, ratio > 0 else {
            var rect = CGRect(x: min(sx, ex), y: min(sy, ey), width: abs(ex - sx), height: abs(ey - sy))
            if rect.width < minW {
                rect.size.width = minW
                if ex < sx { rect.origin.x = sx - minW }
            }
            if rect.height < minH {
                rect.size.height = minH
                if ey < sy { rect.origin.y = sy - minH }
            }
            return Geometry.clamped(rect, in: bounds)
        }

        var signX: CGFloat = ex < sx ? -1 : 1
        var signY: CGFloat = ey < sy ? -1 : 1
        if (signX < 0 ? sx - bounds.minX : bounds.maxX - sx) < 1 { signX = -signX }
        if (signY < 0 ? sy - bounds.minY : bounds.maxY - sy) < 1 { signY = -signY }
        return anchoredCorner(
            anchor: CGPoint(x: sx, y: sy), signX: signX, signY: signY,
            dx: abs(ex - sx), dy: abs(ey - sy), ratio: ratio, within: bounds, minW: minW, minH: minH)
    }

    private static func anchoredCorner(
        anchor: CGPoint, signX: CGFloat, signY: CGFloat, dx: CGFloat, dy: CGFloat,
        ratio: CGFloat, within bounds: CGRect, minW: CGFloat, minH: CGFloat
    ) -> CGRect {
        let maxW = max(1, signX < 0 ? anchor.x - bounds.minX : bounds.maxX - anchor.x)
        let maxH = max(1, signY < 0 ? anchor.y - bounds.minY : bounds.maxY - anchor.y)
        let desiredW = max(dx, dy * ratio)
        let size = proportionalSize(
            desiredWidth: desiredW, maxWidth: maxW, maxHeight: maxH, ratio: ratio, minW: minW, minH: minH)
        let x = signX < 0 ? anchor.x - size.width : anchor.x
        let y = signY < 0 ? anchor.y - size.height : anchor.y
        return Geometry.clamped(CGRect(x: x, y: y, width: size.width, height: size.height), in: bounds)
    }

    private static func proportionalSize(
        desiredWidth: CGFloat, maxWidth: CGFloat, maxHeight: CGFloat, ratio: CGFloat,
        minW: CGFloat, minH: CGFloat
    ) -> CGSize {
        var w = max(desiredWidth, minW, minH * ratio)
        var h = w / ratio
        if w > maxWidth {
            w = maxWidth
            h = w / ratio
        }
        if h > maxHeight {
            h = maxHeight
            w = h * ratio
        }
        let rw = min(max(1, w.rounded()), maxWidth)
        let rh = min(max(1, h.rounded()), maxHeight)
        return CGSize(width: rw, height: rh)
    }
}
