import AVFoundation
import ImageIO
import SnipGoCore
import UniformTypeIdentifiers
import VideoToolbox

/// 把錄好的 MP4 依 fps 等距取樣成 GIF。畫面靜止期間影片沒有新 frame，取樣點沿用前一張。
enum GIFConverter {
    @concurrent
    nonisolated static func convert(_ video: URL, frameRate: Int) async throws -> URL {
        let asset = AVURLAsset(url: video)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CaptureError.noImage }
        let duration = try await asset.load(.duration).seconds
        let times = RecordingGeometry.frameTimes(duration: duration, fps: frameRate)

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CaptureError.encoding }

        let url = video.deletingPathExtension().appendingPathExtension(VideoFormat.gif.fileExtension)
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.gif.identifier as CFString, times.count, nil)
        else { throw CaptureError.encoding }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)
        let delay = 1 / Double(frameRate)
        let frameProperties = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay,
            ],
        ] as CFDictionary

        var index = 0
        var current: CGImage?
        func emit(until time: Double) {
            guard let current else { return }
            while index < times.count, times[index] < time {
                CGImageDestinationAddImage(destination, current, frameProperties)
                index += 1
            }
        }
        while let sample = output.copyNextSampleBuffer() {
            guard let buffer = sample.imageBuffer else { continue }
            emit(until: sample.presentationTimeStamp.seconds)
            var image: CGImage?
            VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
            if let image { current = image }
        }
        guard reader.status == .completed else { throw reader.error ?? CaptureError.encoding }
        emit(until: .infinity)
        guard index == times.count, CGImageDestinationFinalize(destination) else { throw CaptureError.encoding }
        return url
    }
}
