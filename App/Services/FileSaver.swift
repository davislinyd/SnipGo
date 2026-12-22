import AppKit
import SnipGoCore

enum FileSaver {
    static let folderKey = "saveFolder"

    static var folder: URL {
        if let path = UserDefaults.standard.string(forKey: folderKey) {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        return URL.picturesDirectory.appending(path: "SnipGo", directoryHint: .isDirectory)
    }

    static func chooseFolder() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = String(localized: "選擇")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path(percentEncoded: false), forKey: folderKey)
    }

    static func save(_ original: CGImage, recipe: EditRecipe, screenScale: CGFloat) async throws -> URL {
        let encoded = try await ImageEncoder.encodeInBackground(original, recipe: recipe, screenScale: screenScale)
        let folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = FileNaming.availableURL(in: folder, date: .now, fileExtension: recipe.format.fileExtension) {
            FileManager.default.fileExists(atPath: $0.path(percentEncoded: false))
        }
        try encoded.data.write(to: url, options: .withoutOverwriting)
        return url
    }

    /// 把錄好的暫存檔移到存檔資料夾。
    static func save(recording file: URL) throws -> URL {
        let folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = FileNaming.availableURL(in: folder, date: .now, fileExtension: file.pathExtension) {
            FileManager.default.fileExists(atPath: $0.path(percentEncoded: false))
        }
        try FileManager.default.moveItem(at: file, to: url)
        return url
    }
}
