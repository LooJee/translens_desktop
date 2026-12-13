import Foundation

actor TranslationService {
    private let keychainStore: KeychainStore
    private let cacheStore: LRUCacheStore
    private let tokenUsageStore: TokenUsageStore
    private let clients: ProviderClients
    private let dictionaryClient: FreeDictionaryClient

    init(
        keychainStore: KeychainStore,
        cacheStore: LRUCacheStore,
        tokenUsageStore: TokenUsageStore,
        clients: ProviderClients = ProviderClients(),
        dictionaryClient: FreeDictionaryClient = FreeDictionaryClient()
    ) {
        self.keychainStore = keychainStore
        self.cacheStore = cacheStore
        self.tokenUsageStore = tokenUsageStore
        self.clients = clients
        self.dictionaryClient = dictionaryClient
    }

    func translate(
        text: String,
        settings: AppSettings,
        overrideTargetLanguage: TargetLanguage? = nil,
        overrideProvider: ProviderProfile? = nil,
        bypassCache: Bool = false,
        onDelta: @Sendable @escaping (String) async -> Void
    ) async throws -> TranslationResult {
        let normalizedText = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedText.isEmpty else {
            throw TranslationError.invalidResponse("请输入需要翻译的文本")
        }

        let provider = overrideProvider ?? settings.activeProvider
        let resolvedTarget: TargetLanguage
        if let overrideTargetLanguage {
            resolvedTarget = overrideTargetLanguage
        } else {
            resolvedTarget = LanguageDetector.resolveTargetLanguage(
                for: normalizedText,
                primary: settings.primaryTargetLanguage,
                secondary: settings.secondaryTargetLanguage,
                autoSwap: settings.enableAutoSwap
            )
        }

        let singleWord = settings.wordCard.hasAnyDetail ? WordCardHelper.extractSingleWord(normalizedText) : nil
        let effectiveTone = singleWord != nil
            ? "\(settings.tone.rawValue)::\(settings.wordCard.signature)"
            : settings.tone.rawValue

        let cacheKey = LRUCacheStore.buildKey(
            text: normalizedText,
            targetLanguage: resolvedTarget,
            effectiveTone: effectiveTone,
            provider: provider
        )

        if settings.enableCache && !bypassCache {
            if let hit = await cacheStore.lookup(key: cacheKey) {
                await onDelta(hit.value)
                return TranslationResult(
                    translatedText: hit.value,
                    wordCard: singleWord != nil ? hit.wordCard : nil,
                    cached: true,
                    providerUsed: provider.name,
                    targetLanguage: resolvedTarget,
                    usage: nil
                )
            }
        }

        let apiKey = provider.type == .googleFree ? "" : await keychainStore.getKey(for: provider.id)

        var resolvedWordCard: WordCard?
        var translatedText = ""
        var usage: TokenUsageDelta?

        if let word = singleWord {
            do {
                if let lookup = try await clients.lookupWordCard(
                    word: word,
                    targetLanguage: resolvedTarget,
                    provider: provider,
                    apiKey: apiKey,
                    disableThinking: settings.disableThinking,
                    options: settings.wordCard
                ) {
                    resolvedWordCard = lookup.wordCard
                    translatedText = lookup.translated
                    usage = lookup.usage
                    await onDelta(translatedText)
                }
            } catch let err as TranslationError where err.isConfigurationOrAuthError {
                throw err
            } catch {
                // Fallback to normal translation if structured JSON word card parsing fails
            }
        }

        if translatedText.isEmpty {
            let fresh = try await clients.translateText(
                normalizedText,
                targetLanguage: resolvedTarget,
                tone: settings.tone,
                provider: provider,
                apiKey: apiKey,
                disableThinking: settings.disableThinking,
                onDelta: onDelta
            )
            translatedText = fresh.translatedText
            usage = fresh.usage
        }

        guard !translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.invalidResponse("翻译服务未返回结果，请检查引擎配置")
        }

        if let word = singleWord, resolvedWordCard == nil {
            resolvedWordCard = await dictionaryClient.fetchWordCard(
                word: word,
                meaning: translatedText,
                options: settings.wordCard
            )
        }

        if let usage {
            let providerKey = provider.id.isEmpty ? "\(provider.type.rawValue):\(provider.model)" : provider.id
            await tokenUsageStore.record(usage, providerKey: providerKey, providerName: provider.name)
        }

        if settings.enableCache {
            await cacheStore.store(key: cacheKey, value: translatedText, wordCard: resolvedWordCard)
        }

        return TranslationResult(
            translatedText: translatedText,
            wordCard: resolvedWordCard,
            cached: false,
            providerUsed: provider.name,
            targetLanguage: resolvedTarget,
            usage: usage
        )
    }

    func fetchModels(
        providerType: ProviderType,
        baseUrl: String,
        profileId: String,
        apiKeyOverride: String?
    ) async throws -> [String] {
        let trimmedOverride = apiKeyOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedKey: String
        if !trimmedOverride.isEmpty {
            resolvedKey = trimmedOverride
        } else {
            resolvedKey = await keychainStore.getKey(for: profileId)
        }
        return try await clients.fetchModels(providerType: providerType, baseUrl: baseUrl, apiKey: resolvedKey)
    }

    func testConnection(
        profile: ProviderProfile,
        apiKeyOverride: String?,
        settings: AppSettings
    ) async throws -> String {
        let trimmedOverride = apiKeyOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedKey: String
        if profile.type == .googleFree {
            resolvedKey = ""
        } else if !trimmedOverride.isEmpty {
            resolvedKey = trimmedOverride
        } else {
            resolvedKey = await keychainStore.getKey(for: profile.id)
        }

        let pingText = "Direct client-side translation works without a backend."
        let res = try await clients.translateText(
            pingText,
            targetLanguage: settings.primaryTargetLanguage,
            tone: settings.tone,
            provider: profile,
            apiKey: resolvedKey,
            disableThinking: settings.disableThinking,
            onDelta: { _ in }
        )

        if let usage = res.usage {
            await tokenUsageStore.record(usage, providerKey: profile.id, providerName: profile.name)
        }

        guard !res.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.invalidResponse("测试失败：接口未返回有效译文")
        }
        return res.translatedText
    }
}
