import Foundation

enum AppStoragePaths {
    static let appSupportDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = base.appendingPathComponent("TransLens", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static var settingsFile: URL {
        appSupportDirectory.appendingPathComponent("settings.json")
    }

    static var cacheFile: URL {
        appSupportDirectory.appendingPathComponent("cache.json")
    }

    static var tokenUsageFile: URL {
        appSupportDirectory.appendingPathComponent("token_usage.json")
    }

    static var historyFile: URL {
        appSupportDirectory.appendingPathComponent("history.json")
    }
}
