import CoreGraphics
import SnipGoCore
import Vision

enum TextRecognizer {
    @concurrent
    nonisolated static func recognize(_ image: CGImage) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [Locale.Language(identifier: "zh-Hant"), Locale.Language(identifier: "en-US")]
        request.usesLanguageCorrection = true
        let observations = try await request.perform(on: image)
        return OCRTextAssembler.assemble(observations.compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            let box = observation.boundingBox.cgRect
            // Vision 原點在左下。
            return TextLine(
                text: text,
                box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
        })
    }
}
