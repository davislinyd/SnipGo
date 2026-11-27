// 產生 App 圖示：swift Tools/make-icon.swift
import CoreGraphics
import Foundation
import ImageIO

let folder = URL(filePath: "App/Assets.xcassets/AppIcon.appiconset", directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

/// 以 1024 為設計座標：macOS 標準圓角方形（824，四周留 100）。
func render(pixels: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    let tile = CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186,
        transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12 * CGFloat(pixels) / 1024),
                      blur: 28 * CGFloat(pixels) / 1024, color: color(0, 0, 0, 0.3))
    context.addPath(tile)
    context.setFillColor(color(0.3, 0.35, 0.95))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tile)
    context.clip()
    // 左上紫 → 右下藍。
    let gradient = CGGradient(
        colorsSpace: space, colors: [color(0.55, 0.30, 0.96), color(0.08, 0.52, 1.0)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(
        gradient, start: CGPoint(x: 220, y: 924), end: CGPoint(x: 804, y: 100),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()

    // 取景框四角。
    context.setStrokeColor(color(1, 1, 1))
    context.setLineWidth(58)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    let low: CGFloat = 292, high: CGFloat = 732, arm: CGFloat = 128, radius: CGFloat = 56
    for (x, y, dx, dy) in [(low, low, 1.0, 1.0), (high, low, -1.0, 1.0), (low, high, 1.0, -1.0), (high, high, -1.0, -1.0)] {
        context.move(to: CGPoint(x: x, y: y + CGFloat(dy) * arm))
        context.addArc(
            tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + CGFloat(dx) * arm, y: y), radius: radius)
        context.addLine(to: CGPoint(x: x + CGFloat(dx) * arm, y: y))
        context.strokePath()
    }
    context.setFillColor(color(1, 1, 1))
    context.fillEllipse(in: CGRect(x: 512 - 74, y: 512 - 74, width: 148, height: 148))
    return context.makeImage()!
}

var entries: [String] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)@\(scale)x.png"
        let destination = CGImageDestinationCreateWithURL(
            folder.appending(path: name) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, render(pixels: points * scale), nil)
        guard CGImageDestinationFinalize(destination) else { fatalError("無法寫入 \(name)") }
        entries.append("""
            { "idiom" : "mac", "size" : "\(points)x\(points)", "scale" : "\(scale)x", "filename" : "\(name)" }
        """)
    }
}
let info = #""info" : { "author" : "xcode", "version" : 1 }"#
try "{\n  \"images\" : [\n\(entries.joined(separator: ",\n"))\n  ],\n  \(info)\n}\n"
    .write(to: folder.appending(path: "Contents.json"), atomically: true, encoding: .utf8)
try "{\n  \(info)\n}\n".write(
    to: folder.deletingLastPathComponent().appending(path: "Contents.json"), atomically: true, encoding: .utf8)
print("已寫入 \(entries.count) 個圖示")
