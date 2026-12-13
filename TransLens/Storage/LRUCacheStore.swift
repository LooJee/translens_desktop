import CryptoKit
import Foundation

struct CacheEntry: Codable, Equatable, Sendable {
    var value: String
    var timestamp: TimeInterval
    var wordCard: WordCard?
}

actor LRUCacheStore {
    private let fileURL: URL
    private let maxEntries: Int
    private let ttlSeconds: TimeInterval
    private var entries: [String: CacheEntry] = [:]
    private var isLoaded = false
    private var persistTask: Task<Void, Never>?

    init(
        fileURL: URL = AppStoragePaths.cacheFile,
        maxEntries: Int = 1500,
        ttlSeconds: TimeInterval = 7 * 24 * 60 * 60
    ) {
        self.fileURL = fileURL
        self.maxEntries = maxEntries
        self.ttlSeconds = ttlSeconds
    }

    static func buildKey(
        text: String,
        targetLanguage: TargetLanguage,
        effectiveTone: String,
        provider: ProviderProfile
    ) -> String {
        let normalized = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let modelKey = provider.model.isEmpty ? "default" : provider.model
        let raw = [
            targetLanguage.rawValue,
            effectiveTone,
            provider.type.rawValue,
            modelKey,
            normalized,
        ].joined(separator: "\u{1F}")
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func lookup(key: String, now: Date = Date()) -> CacheEntry? {
        ensureLoaded(now: now)
        guard var hit = entries[key] else { return nil }
        let nowTs = now.timeIntervalSince1970
        guard !hit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              nowTs - hit.timestamp <= ttlSeconds else {
            entries.removeValue(forKey: key)
            schedulePersist()
            return nil
        }
        hit.timestamp = nowTs
        entries[key] = hit
        schedulePersist()
        return hit
    }

    func store(key: String, value: String, wordCard: WordCard? = nil, now: Date = Date()) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ensureLoaded(now: now)
        entries[key] = CacheEntry(
            value: trimmed,
            timestamp: now.timeIntervalSince1970,
            wordCard: wordCard
        )
        trimIfNeeded(now: now)
        schedulePersist()
    }

    func count(now: Date = Date()) -> Int {
        ensureLoaded(now: now)
        pruneExpired(now: now)
        return entries.count
    }

    func clear() {
        persistTask?.cancel()
        entries.removeAll()
        isLoaded = true
        try? FileManager.default.removeItem(at: fileURL)
    }

    func flushNow() {
        persistTask?.cancel()
        persistNow()
    }

    private func ensureLoaded(now: Date) {
        guard !isLoaded else { return }
        isLoaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: CacheEntry].self, from: data) else {
            entries = [:]
            return
        }
        let nowTs = now.timeIntervalSince1970
        entries = decoded.filter { _, entry in
            !entry.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && nowTs - entry.timestamp <= ttlSeconds
        }
        trimIfNeeded(now: now)
    }

    private func pruneExpired(now: Date) {
        let nowTs = now.timeIntervalSince1970
        entries = entries.filter { nowTs - $0.value.timestamp <= ttlSeconds }
    }

    private func trimIfNeeded(now: Date) {
        pruneExpired(now: now)
        guard entries.count > maxEntries else { return }
        let sorted = entries.sorted { $0.value.timestamp > $1.value.timestamp }
        var kept: [String: CacheEntry] = [:]
        kept.reserveCapacity(maxEntries)
        for pair in sorted.prefix(maxEntries) {
            kept[pair.key] = pair.value
        }
        entries = kept
    }

    private func schedulePersist() {
        persistTask?.cancel()
        persistTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await self?.persistNow()
        }
    }

    private func persistNow() {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(entries)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Ignore cache disk write error
        }
    }
}
