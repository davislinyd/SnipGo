import UniformTypeIdentifiers

public enum OutputScale: Int, CaseIterable, Sendable {
    case full = 100
    case threeQuarters = 75
    case half = 50
}

public enum ImageFormat: CaseIterable, Sendable {
    case png, jpeg

    public var type: UTType { self == .png ? .png : .jpeg }
    public var fileExtension: String { self == .png ? "png" : "jpg" }
}

/// 如何由原圖產生輸出。
public struct EditRecipe: Equatable, Sendable {
    public var scale: OutputScale
    public var format: ImageFormat
    public var annotations: [Annotation]

    public init(scale: OutputScale = .full, format: ImageFormat = .png, annotations: [Annotation] = []) {
        self.scale = scale
        self.format = format
        self.annotations = annotations
    }
}
