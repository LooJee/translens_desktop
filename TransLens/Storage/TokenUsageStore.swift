import Foundation

actor TokenUsageStore {
    private let fileURL: URL
    private var cachedStats: TokenUsageStats?

    init(fileURL: URL = AppStoragePaths.tokenUsageFile) {
        self.fileURL = fileURL
    }

    func loadStats(now: Date = Date()) -> TokenUsageStats {
        let todayKey = TokenUsageStats.currentDateKey(for: now)
        var stats: TokenUsageStats
        if let cachedStats {
            stats = cachedStats
        } else if let data = try? Data(contentsOf: fileURL),
                  let decoded = try? JSONDecoder().decode(TokenUsageStats.self, from: data) {
            stats = decoded
        } else {
            stats = TokenUsageStats.empty(todayDate: todayKey)
        }

        if stats.todayDate != todayKey {
            stats.todayDate = todayKey
            stats.today = TokenBucket()
        }
        cachedStats = stats
        return stats
    }

    @discardableResult
    func record(
        _ delta: TokenUsageDelta?,
        providerKey: String,
        providerName: String,
        now: Date = Date()
    ) -> TokenUsageStats {
        var current = loadStats(now: now)
        guard let delta, !delta.isZero else { return current }

        current.today.add(delta)
        current.total.add(delta)

        let safeKey = providerKey.isEmpty ? (providerName.isEmpty ? "default" : providerName) : providerKey
        var entry = current.byProvider[safeKey] ?? TokenProviderEntry(
            key: safeKey,
            name: providerName.isEmpty ? safeKey : providerName,
            bucket: TokenBucket()
        )
        if !providerName.isEmpty {
            entry.name = providerName
        }
        entry.bucket.add(delta)
        current.byProvider[safeKey] = entry

        cachedStats = current
        persist(current)
        return current
    }

    @discardableResult
    func clear(now: Date = Date()) -> TokenUsageStats {
        let empty = TokenUsageStats.empty(todayDate: TokenUsageStats.currentDateKey(for: now))
        cachedStats = empty
        try? FileManager.default.removeItem(at: fileURL)
        return empty
    }

    private func persist(_ stats: TokenUsageStats) {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(stats)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Ignore persistence failure
        }
    }
}
