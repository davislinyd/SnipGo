import AppKit
import AVFoundation
import CoreImage
@preconcurrency import ScreenCaptureKit
import SnipGoCore

/// 錄下一個螢幕上的一塊範圍，寫成 MP4 暫存檔。SnipGo 自己的視窗（紅框、控制條）不入鏡。
final class ScreenRecorder {
    private let stream: SCStream
    private let writer: FrameWriter

    private init(stream: SCStream, writer: FrameWriter) {
        self.stream = stream
        self.writer = writer
    }

    /// `rect` 為螢幕內座標（point，原點左上）。
    static func start(
        on screen: NSScreen, rect: CGRect, scale: CGFloat, options: RecordingOptions
    ) async throws -> ScreenRecorder {
        let content = try await ScreenCaptureService.shareableContent()
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID })
        else { throw CaptureError.displayNotFound }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        if me.isEmpty { Log.app.error("record: SnipGo not in shareable content, HUD may be captured") }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])

        let size = RecordingGeometry.outputSize(points: rect.size, scale: scale, format: options.format)
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = rect
        configuration.width = Int(size.width)
        configuration.height = Int(size.height)
        // 輸出尺寸取偶數後比例差不到 1 像素，拉伸即可，不要補黑邊。
        configuration.preservesAspectRatio = false
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.frameRate))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.showsCursor = true

        let watermark = options.watermark.isVisible ? WatermarkRenderer.image(options.watermark, canvas: size) : nil
        let writer = try FrameWriter(size: size, frameRate: options.frameRate, watermark: watermark)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        try stream.addStreamOutput(writer, type: .screen, sampleHandlerQueue: writer.queue)
        try await stream.startCapture()
        Log.app.notice("record: start \(Int(size.width), privacy: .public)x\(Int(size.height), privacy: .public) fps=\(options.frameRate, privacy: .public) format=\(options.format.rawValue, privacy: .public)")
        return ScreenRecorder(stream: stream, writer: writer)
    }

    /// 停止並完成檔案，回傳暫存 MP4。
    func finish() async throws -> URL {
        try? await stream.stopCapture()
        return try await writer.finish()
    }
}

/// 所有可變狀態只在 `queue` 上存取。
nonisolated private final class FrameWriter: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "local.snipgo.recorder")
    private let url = FileManager.default.temporaryDirectory
        .appending(path: "SnipGo-\(UUID().uuidString).mp4", directoryHint: .notDirectory)
    private let size: CGSize
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    /// 不做色彩轉換，畫面位元組原樣寫入。
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    private let watermark: CIImage?
    private var started = false
    private var finished = false
    /// 最後寫入的畫面，停止時再寫一次，讓結尾的靜止畫面也算進長度。
    private var last: (buffer: CVPixelBuffer, time: CMTime)?

    init(size: CGSize, frameRate: Int, watermark: CIImage?) throws {
        self.size = size
        self.watermark = watermark
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                // 預設位元率對螢幕文字太低，畫面變動時會糊；每像素每格約 0.2 bit，至少 4Mbps。
                AVVideoAverageBitRateKey: max(4_000_000, Int(size.width * size.height) * frameRate / 5),
                AVVideoExpectedSourceFrameRateKey: frameRate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(input)
        super.init()
        guard writer.startWriting() else { throw writer.error ?? CaptureError.encoding }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // 畫面沒變時 SCK 送出 idle 狀態、不含影像。
        guard type == .screen, !finished, sampleBuffer.isValid, Self.isComplete(sampleBuffer),
              let source = sampleBuffer.imageBuffer, let frame = render(source) else { return }
        append(frame, at: sampleBuffer.presentationTimeStamp)
    }

    func finish() async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            queue.async { [self] in
                finished = true
                guard let last else {
                    writer.cancelWriting()
                    return continuation.resume(throwing: RecordingError.noFrames)
                }
                // SCK 的時間戳記與主機時鐘相同。
                let end = CMClockGetTime(CMClockGetHostTimeClock())
                if end > last.time, input.isReadyForMoreMediaData { adaptor.append(last.buffer, withPresentationTime: end) }
                input.markAsFinished()
                writer.endSession(atSourceTime: max(end, last.time))
                writer.finishWriting { [self] in
                    if writer.status == .completed {
                        continuation.resume(returning: url)
                    } else {
                        continuation.resume(throwing: writer.error ?? CaptureError.encoding)
                    }
                }
            }
        }
    }

    private func append(_ frame: CVPixelBuffer, at time: CMTime) {
        if !started {
            writer.startSession(atSourceTime: time)
            started = true
        }
        guard input.isReadyForMoreMediaData, time > (last?.time ?? .negativeInfinity) else { return }
        if adaptor.append(frame, withPresentationTime: time) { last = (frame, time) }
    }

    /// 複製到自己的緩衝區：SCK 的緩衝區會重複使用，不能留著。
    private func render(_ source: CVPixelBuffer) -> CVPixelBuffer? {
        guard let pool = adaptor.pixelBufferPool else { return nil }
        var output: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &output)
        guard let output else { return nil }
        var image = CIImage(cvPixelBuffer: source)
        if let watermark { image = watermark.composited(over: image) }
        context.render(image, to: output, bounds: CGRect(origin: .zero, size: size), colorSpace: nil)
        CVBufferPropagateAttachments(source, output)
        return output
    }

    private static func isComplete(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
            as? [[SCStreamFrameInfo: Any]],
            let raw = attachments.first?[.status] as? Int,
            let status = SCFrameStatus(rawValue: raw)
        else { return false }
        return status == .complete
    }
}

enum RecordingError: LocalizedError {
    case noFrames

    var errorDescription: String? {
        switch self {
        case .noFrames: String(localized: "沒有錄到畫面")
        }
    }
}

/// 浮水印文字依設定的方向傾斜、交錯重複鋪滿整個畫面，畫成與影片同尺寸的影像。字級隨影片短邊調整。
enum WatermarkRenderer {
    static func image(_ watermark: Watermark, canvas: CGSize) -> CIImage? {
        let fontSize = max(14, (min(canvas.width, canvas.height) * 0.05).rounded())
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
        shadow.shadowBlurRadius = fontSize / 8
        let text = NSAttributedString(string: watermark.text, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor.white,
            .shadow: shadow,
        ])
        let tile = text.size()
        guard let context = CGContext(
            data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setAlpha(watermark.opacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.translateBy(x: canvas.width / 2, y: canvas.height / 2)
        context.rotate(by: watermark.direction.angle)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let gap = CGSize(width: fontSize * 3, height: fontSize * 3)
        for point in RecordingGeometry.watermarkTiles(canvas: canvas, tile: tile, gap: gap) { text.draw(at: point) }
        NSGraphicsContext.restoreGraphicsState()
        context.endTransparencyLayer()
        return context.makeImage().map(CIImage.init(cgImage:))
    }
}
