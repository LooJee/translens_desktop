import Foundation
import Observation

@MainActor
@Observable
final class HistoryStore {
    private let fileURL: URL
    private let maxUnstarred = 500
    private(set) var items: [HistoryItem] = []

    init(fileURL: URL = AppStoragePaths.historyFile) {
        self.fileURL = fileURL
        load()
    }

    func add(
        sourceText: String,
        translatedText: String,
        targetLanguage: TargetLanguage,
        providerName: String,
        wordCard: WordCard?
    ) {
        let cleanSource = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTrans = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSource.isEmpty, !cleanTrans.isEmpty else { return }

        let existingStarred = items.first(where: { $0.sourceText == cleanSource && $0.isStarred })?.isStarred ?? false

        // Remove duplicate exact source+target entry so newest bubbles to top while preserving star state
        items.removeAll { $0.sourceText == cleanSource && $0.targetLanguage == targetLanguage }

        let item = HistoryItem(
            sourceText: cleanSource,
            translatedText: cleanTrans,
            targetLanguage: targetLanguage,
            providerName: providerName,
            wordCard: wordCard,
            isStarred: existingStarred,
            createdAt: Date()
        )
        items.insert(item, at: 0)
        trimUnstarred()
        persist()
    }

    func isStarred(sourceText: String) -> Bool {
        let clean = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        return items.contains { $0.sourceText == clean && $0.isStarred }
    }

    func toggleStar(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isStarred.toggle()
        persist()
    }

    func toggleStar(
        sourceText: String,
        translatedText: String,
        targetLanguage: TargetLanguage,
        providerName: String,
        wordCard: WordCard?
    ) {
        let clean = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if let idx = items.firstIndex(where: { $0.sourceText == clean }) {
            let newState = !items[idx].isStarred
            for i in items.indices where items[i].sourceText == clean {
                items[i].isStarred = newState
            }
            persist()
        } else {
            let item = HistoryItem(
                sourceText: clean,
                translatedText: translatedText,
                targetLanguage: targetLanguage,
                providerName: providerName,
                wordCard: wordCard,
                isStarred: true,
                createdAt: Date()
            )
            items.insert(item, at: 0)
            persist()
        }
    }

    func delete(id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    func clearUnstarred() {
        items.removeAll { !$0.isStarred }
        persist()
    }

    func clearAll() {
        items.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func trimUnstarred() {
        let starred = items.filter { $0.isStarred }
        let unstarred = items.filter { !$0.isStarred }
        if unstarred.count > maxUnstarred {
            let keptIds = Set(starred.map(\.id) + unstarred.prefix(maxUnstarred).map(\.id))
            items.removeAll { !keptIds.contains($0.id) }
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([HistoryItem].self, from: data) else {
            items = []
            return
        }
        items = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    private func persist() {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(items)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Ignore write error
        }
    }
}
