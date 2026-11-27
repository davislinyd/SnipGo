import Observation
import SnipGoCore

enum AnnotationTool: CaseIterable {
    case arrow, rectangle, text, mosaic

    var title: String {
        switch self {
        case .arrow: "箭頭"
        case .rectangle: "框線"
        case .text: "文字"
        case .mosaic: "馬賽克"
        }
    }
}

@Observable
final class EditorModel {
    var tool = AnnotationTool.arrow
    var color = AnnotationColor.red { didSet { onChange() } }
    var history: AnnotationHistory { didSet { onChange() } }
    var status = ""

    /// 畫布重繪。
    @ObservationIgnored var onChange: () -> Void = {}

    init(annotations: [Annotation]) {
        history = AnnotationHistory(items: annotations)
    }
}
