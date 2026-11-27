import Foundation
import Testing

@testable import SnipGoCore

struct FileNamingTests {
    let folder = URL(filePath: "/tmp/截圖 資料夾", directoryHint: .isDirectory)
    let date = Date(timeIntervalSince1970: 0)
    let utc = TimeZone(identifier: "UTC")!

    @Test(arguments: [(ImageFormat.png, "png"), (.jpeg, "jpg")])
    func nameContainsTimestamp(format: ImageFormat, ext: String) {
        let url = FileNaming.availableURL(
            in: folder, date: date, format: format, timeZone: utc, exists: { _ in false })
        #expect(url.lastPathComponent == "SnipGo_1970-01-01_00-00-00.\(ext)")
        #expect(url.deletingLastPathComponent().path(percentEncoded: false) == folder.path(percentEncoded: false))
    }

    @Test func addsSequenceNumberWhenNameIsTaken() {
        let taken: Set = ["SnipGo_1970-01-01_00-00-00.png", "SnipGo_1970-01-01_00-00-00_2.png"]
        let url = FileNaming.availableURL(
            in: folder, date: date, format: .png, timeZone: utc,
            exists: { taken.contains($0.lastPathComponent) })
        #expect(url.lastPathComponent == "SnipGo_1970-01-01_00-00-00_3.png")
    }
}
