import CoreGraphics
import Foundation
import ImageIO

/// 左半紅色不透明、右半全透明。
func makeImage(width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.displayP3)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(colorSpace: context.colorSpace!, components: [1, 0, 0, 1])!)
    context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    return context.makeImage()!
}

/// 逐像素上色的不透明影像；座標原點在左上。
func makeCanvas(width: Int, height: Int, color: (CGPoint) -> CGColor) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    for y in 0..<height {
        for x in 0..<width {
            context.setFillColor(color(CGPoint(x: x, y: y)))
            context.fill(CGRect(x: x, y: height - 1 - y, width: 1, height: 1))
        }
    }
    return context.makeImage()!
}

func decode(_ data: Data) -> (image: CGImage, type: String, properties: [CFString: Any])? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let type = CGImageSourceGetType(source) as String?,
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    else { return nil }
    return (image, type, properties)
}

/// 以 sRGB 讀取單一像素 [r, g, b, a]。
func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: 4)
    bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(
            data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(
            image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!,
            in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    return bytes
}
