import AppKit
import SnipGoCore

enum FileSaver {
    static let folderKey = "saveFolder"
    #if APP_STORE
    /// 沙盒只能透過使用者選取時建立的書籤再次存取該資料夾。
    static let bookmarkKey = "saveFolderBookmark"
    #endif

    static var folder: URL {
        if let path = UserDefaults.standard.string(forKey: folderKey) {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        #if APP_STORE
        // 沙盒內 picturesDirectory 指向容器；改用真正的家目錄，assets.pictures 授權涵蓋它，設定畫面也顯示正確路徑。
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(filePath: home, directoryHint: .isDirectory).appending(path: "Pictures/SnipGo", directoryHint: .isDirectory)
        #else
        return URL.picturesDirectory.appending(path: "SnipGo", directoryHint: .isDirectory)
        #endif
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
        #if APP_STORE
        guard let bookmark = try? url.bookmarkData(options: .withSecurityScope) else { return }
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        #endif
        UserDefaults.standard.set(url.path(percentEncoded: false), forKey: folderKey)
    }

    static func save(_ original: CGImage, recipe: EditRecipe, screenScale: CGFloat) async throws -> URL {
        let encoded = try await ImageEncoder.encodeInBackground(original, recipe: recipe, screenScale: screenScale)
        let folder = folder
        #if APP_STORE
        var isStale = false
        let scoped = (UserDefaults.standard.data(forKey: bookmarkKey)).flatMap {
            try? URL(resolvingBookmarkData: $0, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
        }
        let accessing = scoped?.startAccessingSecurityScopedResource() ?? false
        defer { if accessing { scoped?.stopAccessingSecurityScopedResource() } }
        #endif
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = FileNaming.availableURL(in: folder, date: .now, format: recipe.format) {
            FileManager.default.fileExists(atPath: $0.path(percentEncoded: false))
        }
        try encoded.data.write(to: url, options: .withoutOverwriting)
        return url
    }
}
