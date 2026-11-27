import CoreGraphics

public enum AnnotationColor: CaseIterable, Sendable {
    case red, yellow, green, blue

    public var cgColor: CGColor {
        switch self {
        case .red: CGColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1)
        case .yellow: CGColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 1)
        case .green: CGColor(srgbRed: 0.2, green: 0.78, blue: 0.35, alpha: 1)
        case .blue: CGColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
        }
    }
}

/// 座標一律是原圖像素，原點左上。
public enum Annotation: Equatable, Sendable {
    case arrow(from: CGPoint, to: CGPoint, color: AnnotationColor)
    case rectangle(CGRect, color: AnnotationColor)
    /// `at` 是文字左上角。
    case text(String, at: CGPoint, color: AnnotationColor)
    case mosaic(CGRect)
}

public struct AnnotationHistory: Equatable, Sendable {
    public private(set) var items: [Annotation]
    private var undone: [Annotation] = []

    public init(items: [Annotation] = []) {
        self.items = items
    }

    public var canUndo: Bool { !items.isEmpty }
    public var canRedo: Bool { !undone.isEmpty }

    public mutating func add(_ annotation: Annotation) {
        items.append(annotation)
        undone = []
    }

    public mutating func undo() {
        if let last = items.popLast() { undone.append(last) }
    }

    public mutating func redo() {
        if let next = undone.popLast() { items.append(next) }
    }
}
