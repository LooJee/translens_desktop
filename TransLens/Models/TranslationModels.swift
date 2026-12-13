import Foundation

enum TargetLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case zhHans = "简体中文"
    case zhHant = "繁體中文"
    case en = "英语"
    case ja = "日语"
    case ko = "韩语"
    case fr = "法语"
    case de = "德语"
    case es = "西班牙语"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "英语 (English)"
        case .ja: return "日语 (日本語)"
        case .ko: return "韩语 (한국어)"
        case .fr: return "法语 (Français)"
        case .de: return "德语 (Deutsch)"
        case .es: return "西班牙语 (Español)"
        }
    }

    var shortName: String { rawValue }

    var googleCode: String {
        switch self {
        case .zhHans: return "zh-CN"
        case .zhHant: return "zh-TW"
        case .en: return "en"
        case .ja: return "ja"
        case .ko: return "ko"
        case .fr: return "fr"
        case .de: return "de"
        case .es: return "es"
        }
    }

    var deeplCode: String {
        switch self {
        case .zhHans: return "ZH-HANS"
        case .zhHant: return "ZH-HANT"
        case .en: return "EN-US"
        case .ja: return "JA"
        case .ko: return "KO"
        case .fr: return "FR"
        case .de: return "DE"
        case .es: return "ES"
        }
    }
}

enum TranslationTone: String, Codable, CaseIterable, Identifiable, Sendable {
    case natural
    case technical
    case academic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .natural: return "自然流畅"
        case .technical: return "技术文档"
        case .academic: return "学术严谨"
        }
    }

    var promptGuidance: String {
        switch self {
        case .natural:
            return "Translate fluently and idiomatically for everyday web reading while preserving original meaning."
        case .technical:
            return "Translate accurately for software and engineering documentation. Preserve technical terms and identifiers."
        case .academic:
            return "Translate with formal scholarly precision and consistent terminology."
        }
    }
}

struct WordCardOptions: Codable, Equatable, Sendable {
    var enabled: Bool = true
    var showPhonetic: Bool = true
    var showEtymology: Bool = true
    var showSynonyms: Bool = true
    var showAntonyms: Bool = true
    var showExamples: Bool = true

    var hasAnyDetail: Bool {
        enabled && (showPhonetic || showEtymology || showSynonyms || showAntonyms || showExamples)
    }

    var signature: String {
        guard hasAnyDetail else { return "wc0" }
        var sig = "wc1:"
        if showPhonetic { sig += "p" }
        if showEtymology { sig += "e" }
        if showSynonyms { sig += "s" }
        if showAntonyms { sig += "a" }
        if showExamples { sig += "x" }
        return sig
    }
}

struct WordCardExample: Codable, Equatable, Identifiable, Sendable {
    var id: String { "\(source)|\(translation)" }
    var source: String
    var translation: String
}

struct WordCard: Codable, Equatable, Sendable {
    var word: String
    var meaning: String
    var partOfSpeech: String?
    var phonetic: String?
    var etymology: String?
    var synonyms: [String]?
    var antonyms: [String]?
    var examples: [WordCardExample]?
}

struct TokenUsageDelta: Codable, Equatable, Sendable {
    var inputTokens: Int
    var outputTokens: Int
    var thinkingTokens: Int
    var totalTokens: Int

    init(inputTokens: Int = 0, outputTokens: Int = 0, thinkingTokens: Int = 0, totalTokens: Int? = nil) {
        self.inputTokens = max(0, inputTokens)
        self.outputTokens = max(0, outputTokens)
        self.thinkingTokens = max(0, thinkingTokens)
        let computed = self.inputTokens + self.outputTokens + self.thinkingTokens
        self.totalTokens = max(0, totalTokens ?? computed)
    }

    var isZero: Bool {
        totalTokens == 0 && inputTokens == 0 && outputTokens == 0
    }
}

struct TokenBucket: Codable, Equatable, Sendable {
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var thinkingTokens: Int = 0
    var totalTokens: Int = 0
    var requests: Int = 0

    mutating func add(_ delta: TokenUsageDelta) {
        inputTokens += delta.inputTokens
        outputTokens += delta.outputTokens
        thinkingTokens += delta.thinkingTokens
        totalTokens += delta.totalTokens
        requests += 1
    }
}

struct TokenProviderEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String { key }
    var key: String
    var name: String
    var bucket: TokenBucket
}

struct TokenUsageStats: Codable, Equatable, Sendable {
    var todayDate: String
    var today: TokenBucket
    var total: TokenBucket
    var byProvider: [String: TokenProviderEntry]

    static func empty(todayDate: String = TokenUsageStats.currentDateKey()) -> TokenUsageStats {
        TokenUsageStats(
            todayDate: todayDate,
            today: TokenBucket(),
            total: TokenBucket(),
            byProvider: [:]
        )
    }

    static func currentDateKey(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

struct HistoryItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var sourceText: String
    var translatedText: String
    var targetLanguage: TargetLanguage
    var providerName: String
    var wordCard: WordCard?
    var isStarred: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        sourceText: String,
        translatedText: String,
        targetLanguage: TargetLanguage,
        providerName: String,
        wordCard: WordCard? = nil,
        isStarred: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.targetLanguage = targetLanguage
        self.providerName = providerName
        self.wordCard = wordCard
        self.isStarred = isStarred
        self.createdAt = createdAt
    }
}

struct AppSettings: Codable, Equatable, Sendable {
    var primaryTargetLanguage: TargetLanguage = .zhHans
    var secondaryTargetLanguage: TargetLanguage = .en
    var enableAutoSwap: Bool = true
    var tone: TranslationTone = .natural
    var enableCache: Bool = true
    var enableHoverTrigger: Bool = true
    var excludedBundleIDs: [String] = []
    var enableHistory: Bool = true
    var disableThinking: Bool = true
    var showDockIcon: Bool = false
    var wordCard: WordCardOptions = WordCardOptions()
    var activeProviderId: String = "profile-gemini"
    var savedProviders: [ProviderProfile] = ProviderProfile.defaults

    var activeProvider: ProviderProfile {
        savedProviders.first(where: { $0.id == activeProviderId })
            ?? savedProviders.first
            ?? ProviderProfile.defaults[0]
    }
}

struct TranslationResult: Sendable {
    var translatedText: String
    var wordCard: WordCard?
    var cached: Bool
    var providerUsed: String
    var targetLanguage: TargetLanguage
    var usage: TokenUsageDelta?
}
