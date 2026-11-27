import Foundation

public enum FileNaming {
    /// `SnipGo_yyyy-MM-dd_HH-mm-ss.ext`；已存在時依序加上 `_2`、`_3`。
    public static func availableURL(
        in folder: URL, date: Date, format: ImageFormat, timeZone: TimeZone = .current,
        exists: (URL) -> Bool
    ) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let base = "SnipGo_\(formatter.string(from: date))"

        func url(_ name: String) -> URL {
            folder.appending(path: "\(name).\(format.fileExtension)", directoryHint: .notDirectory)
        }
        var candidate = url(base)
        var sequence = 2
        while exists(candidate) {
            candidate = url("\(base)_\(sequence)")
            sequence += 1
        }
        return candidate
    }
}
