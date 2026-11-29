import SnipGoCore
import SwiftUI

/// 筆盒裡的一支工具（像素道具）。下段會被筆盒前緣蓋住。
struct PenView: View {
    static let size = CGSize(width: 16 * pixelUnit, height: 35 * pixelUnit)

    let tool: AnnotationTool
    /// 道具主色；nil 代表未選取，呈現石灰色。
    let accent: Color?

    var body: some View {
        var palette = PixelPalette()
        if let accent { palette.accent = accent }
        return PixelSprite(rows: tool.sprite, palette: palette)
            .frame(width: Self.size.width, height: Self.size.height, alignment: .bottom)
    }
}

private extension AnnotationTool {
    var sprite: [String] {
        switch self {
        case .select: Self.gloveSprite
        case .arrow: Self.arrowSprite
        case .line: Self.rulerSprite
        case .rectangle, .image: Self.frameSprite
        case .highlight: Self.brushSprite
        case .spotlight: Self.lanternSprite
        case .step: Self.stampSprite
        case .text: Self.quillSprite
        case .emoji: Self.smileSprite
        case .mosaic: Self.cubeSprite
        }
    }

    /// 插在木柄上的笑臉圓牌：表情工具。
    static let smileSprite: [String] = [
        ".....kkkkkk.....",
        "...kkhhhhaakk...",
        "..khhhaaaaaask..",
        ".khhaaaaaaaaask.",
        ".khaakkaakkaask.",
        "khaaakkaakkaaask",
        "khaaaaaaaaaaaask",
        "khaaaaaaaaaaaask",
        "khakaaaaaaaakask",
        "kaaakaaaaaakassk",
        ".kaaakkkkkkaask.",
        ".kaaaaaaaaaassk.",
        "..kaaaaaaaassk..",
        "...kkassssskk...",
        ".....kkkkkk.....",
        "......kyYk......",
        ".....kyyYYk.....",
        ".....kkkkkk.....",
    ] + Array(repeating: "......ktbk......", count: 17)

    /// 指示手套：選取工具。
    static let gloveSprite: [String] = [
        "......kk........",
        ".....kwwk.......",
        ".....kwlk.......",
        ".....kwlk.......",
        ".....kwlk.......",
        ".....kwlkkk.....",
        ".....kwlkwlkk...",
        ".....kwlkwlkwk..",
        "..kk.kwwwwwwwlk.",
        ".kwwkkwwwwwwwlk.",
        ".kwwwkwwwwwwwlk.",
        "..kwwwwwwwwwwlk.",
        "...kwwwwwwwwlk..",
        "....kwwwwwwwlk..",
        "...kkkkkkkkkkk..",
        "...khhaaaaaask..",
        "...khaaaaaaask..",
        "...kkkkkkkkkkk..",
    ] + Array(repeating: "....knnnnnnNk...", count: 15)

    /// 刻度直尺：直線工具。
    static let rulerSprite: [String] = [
        "....kkkkkkkk....",
        "....khhaaask....",
        "....khaaaask....",
        "....kaaaassk....",
        "....kkkkkkkk....",
    ] + Array(repeating: [
        "....kkkkttbk....",
        "....kttttbbk....",
        "....kttttbbk....",
        "....kkkttbbk....",
        "....kttttbbk....",
        "....kttttbbk....",
    ], count: 5).flatMap { $0 }

    /// 沾滿顏料的刷子：螢光筆。
    static let brushSprite: [String] = [
        ".......kk.......",
        "......khhk......",
        ".....khhaak.....",
        "....khhaaask....",
        "...khhaaaaask...",
        "...khaaaaaask...",
        "...khaaaaaask...",
        "...khaaaaaask...",
        "...khaaaaassk...",
        "....kaaaasssk...",
        "....kkkkkkkkk...",
        "....kwlllllgk...",
        "....kwwwwwwlk...",
        "....kwllllggk...",
        "....kkkkkkkkk...",
    ] + Array(repeating: "......kttbk.....", count: 18)

    /// 提燈：聚光燈。
    static let lanternSprite: [String] = [
        "......kkkk......",
        ".....kk..kk.....",
        ".....k....k.....",
        "....kkkkkkkk....",
        "...kyyyyyyYYk...",
        "..kyyyyyyyyYYk..",
        "..kkkkkkkkkkkk..",
        "..kYkhhhhhhkYk..",
        "..kYkhwwhaakYk..",
        "..kYkhwwaaakYk..",
        "..kYkhhaaaakYk..",
        "..kYkhaaaaskYk..",
        "..kYkaaaasskYk..",
        "..kYkaasssskYk..",
        "..kkkkkkkkkkkk..",
        "..kyyyyyyyyYYk..",
        "...kkkkkkkkkk...",
    ] + Array(repeating: "......kYYk......", count: 16)

    /// 號碼印章。
    static let stampSprite: [String] = [
        ".....kkkkkk.....",
        "....kttttttk....",
        "....kttttbbk....",
        "....ktbbbbBk....",
        ".....kbbbBk.....",
        "......kbBk......",
        "......kbBk......",
        "..kkkkkkkkkkkk..",
        "..kyyyyyyyyYYk..",
        "..kkkkkkkkkkkk..",
        "..khhaaaaaaask..",
        "..khaaawwaaask..",
        "..khaawwwaaask..",
        "..khaaawwaaask..",
        "..khaaawwaaask..",
        "..khaaawwaaask..",
        "..khaawwwwaask..",
        "..kaaaaaaaassk..",
        "..kkkkkkkkkkkk..",
    ] + Array(repeating: "..kbbbbbbbbBBk..", count: 14)

    /// 箭矢：主色箭簇、金色束環、羽尾。
    static let arrowSprite: [String] = [
        ".......kk.......",
        "......khhk......",
        "......khak......",
        ".....khhaak.....",
        ".....khaaak.....",
        "....khhaaask....",
        "....khaaaask....",
        "...khhaaaaask...",
        "...khaaaaaask...",
        "..khaaaaaaaask..",
        "..khakkaakkask..",
        "..kkk.kaak.kkk..",
        ".....kyyYYk.....",
        ".....kkkkkk.....",
    ] + Array(repeating: "......ktbk......", count: 9) + [
        "...kk.ktbk.kk...",
        "..kwakktbkkask..",
        "..kwaaktbkaask..",
        "..kwaaktbkaask..",
    ] + Array(repeating: "..kwaaktbkaask..", count: 8)

    /// 方框法杖：框線工具。
    static let frameSprite: [String] = [
        "..kkkkkkkkkkkk..",
        "..khhhhhhhhhak..",
        "..khaaaaaaaask..",
        "..khakkkkkkask..",
        "..khak....kask..",
        "..khak....kask..",
        "..khak....kask..",
        "..khak....kask..",
        "..khakkkkkkask..",
        "..khaaaaaaaask..",
        "..kassssssssk...",
        "..kkkkkkkkkkkk..",
        "......kyYk......",
        "....kkyyYYkk....",
        "....kyyyyYYk....",
        "....kkkkkkkk....",
    ] + Array(repeating: ".....kldggk.....", count: 3) + [
        ".....kyyYYk.....",
    ] + Array(repeating: ".....knnNNk.....", count: 15)

    /// 羽毛筆插在墨水瓶：文字工具。
    static let quillSprite: [String] = [
        "..........kkk...",
        "........kkhhhk..",
        ".......khhwask..",
        "......khhwaask..",
        ".....khhwaaask..",
        "....khwaaakk....",
        "...khhwaaaask...",
        "..khhwaaassk....",
        "..khwaaaakk.....",
        "..kawaassk......",
        "...kwask........",
        "....kwk.........",
        ".....kwk........",
        "......kwk.......",
        ".....kyyYk......",
        "....kkyYYkk.....",
        "...kkkkkkkkk....",
        "..kllnnnnnNNk...",
        ".klnnnwwnnnNNk..",
        ".klnnwnnwnnNNk..",
        ".klnnwwwwnnNNk..",
        ".klnnwnnwnnNNk..",
    ] + Array(repeating: ".klnnnnnnnnNNk..", count: 13)

    /// 馬賽克方塊。
    static let cubeSprite: [String] = {
        // 每格 3×3 像素的明暗排列。
        let tones = ["wlgl", "gwdw", "lglg", "dlwd"]
        let checker = tones.flatMap { row in
            Array(repeating: "..k" + row.map { String(repeating: String($0), count: 3) }.joined() + "k", count: 3)
        }
        return ["..kkkkkkkkkkkkkk"] + checker + [
            "..kkkkkkkkkkkkkk",
            "...kyyyyyyyyYYk.",
            "...kkkkkkkkkkkk.",
        ] + Array(repeating: "....knnnnnnNNk..", count: 13)
    }().map { String(($0 + "................").prefix(16)) }
}
