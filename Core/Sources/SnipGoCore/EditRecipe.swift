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
    public var layers: [AnnotationLayer]
    /// 交換過底圖時取代原圖；nil 代表原圖。
    public var base: Backdrop?
    /// 裁剪範圍（目前底圖的像素座標，原點左上，整數對齊）；nil 代表完整底圖。
    public var crop: CGRect?

    public init(
        scale: OutputScale = .full, format: ImageFormat = .png, layers: [AnnotationLayer] = [],
        base: Backdrop? = nil, crop: CGRect? = nil
    ) {
        self.scale = scale
        self.format = format
        self.layers = layers
        self.base = base
        self.crop = crop
    }
}
