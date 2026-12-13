import Foundation
import Testing
@testable import TransLens

@Suite("TransLens Core Logic Tests")
struct CoreLogicTests {
    // MARK: - ThinkTagStripper & StreamingThinkTagFilter

    @Test("ThinkTagStripper strips closed and unclosed reasoning tags")
    func testThinkTagStripper() {
        let input1 = "<think>internal reasoning</think>\n你好世界"
        #expect(ThinkTagStripper.strip(input1) == "你好世界")

        let input2 = "<THOUGHT>step 1\nstep 2</thought>Hello"
        #expect(ThinkTagStripper.strip(input2) == "Hello")

        let input3 = "译文正文<reasoning>unfinished reasoning..."
        #expect(ThinkTagStripper.strip(input3) == "译文正文")
    }

    @Test("StreamingThinkTagFilter suppresses split tag boundaries")
    func testStreamingThinkTagFilter() {
        var filter = StreamingThinkTagFilter()
        let chunks = ["<thi", "nk>secret ", "reasoning</th", "ink>\n\nHello ", "world!"]
        var output = ""
        for chunk in chunks {
            output.append(filter.process(chunk: chunk))
        }
        output.append(filter.flush())
        #expect(output == "Hello world!")
    }

    @Test("StreamingThinkTagFilter handles partial '<' in normal text")
    func testStreamingThinkTagFilterNormalAngleBracket() {
        var filter = StreamingThinkTagFilter()
        var output = ""
        output.append(filter.process(chunk: "a <"))
        output.append(filter.process(chunk: " b"))
        output.append(filter.flush())
        #expect(output == "a < b")
    }

    // MARK: - WordCardHelper

    @Test("WordCardHelper.extractSingleWord accepts valid words and rejects code identifiers")
    func testExtractSingleWord() {
        #expect(WordCardHelper.extractSingleWord("ephemeral") == "ephemeral")
        #expect(WordCardHelper.extractSingleWord("  \"well-known.\" ") == "well-known")
        #expect(WordCardHelper.extractSingleWord("don't") == "don't")

        #expect(WordCardHelper.extractSingleWord("camelCase") == nil)
        #expect(WordCardHelper.extractSingleWord("snake_case") == nil)
        #expect(WordCardHelper.extractSingleWord("v2") == nil)
        #expect(WordCardHelper.extractSingleWord("two words") == nil)
        #expect(WordCardHelper.extractSingleWord("a") == nil)
        #expect(WordCardHelper.extractSingleWord(String(repeating: "a", count: 37)) == nil)
    }

    @Test("WordCardHelper.buildWordCardPrompt omits disabled fields")
    func testBuildWordCardPromptSelectiveFields() {
        var opts = WordCardOptions()
        opts.showEtymology = false
        opts.showAntonyms = false
        opts.showExamples = false

        let prompt = WordCardHelper.buildWordCardPrompt(targetLanguage: .zhHans, options: opts)
        #expect(prompt.contains("\"ph\""))
        #expect(prompt.contains("\"syn\""))
        #expect(!prompt.contains("\"et\""))
        #expect(!prompt.contains("\"ant\""))
        #expect(!prompt.contains("\"ex\""))
    }

    @Test("WordCardHelper.normalizeWordCard parses JSON and filters self-referential synonyms")
    func testNormalizeWordCard() throws {
        let raw = """
        ```json
        {"m":"短暂的","pos":"adj.","ph":"/ɪˈfɛmərəl/","syn":["Ephemeral","transient","fleeting"],"ant":["permanent"],"ex":[{"s":"Fame is ephemeral.","t":"名声转瞬即逝。"}]}
        ```
        """
        let obj = try WordCardHelper.parseJsonObject(raw)
        let card = WordCardHelper.normalizeWordCard(word: "ephemeral", parsed: obj, options: WordCardOptions())
        #expect(card != nil)
        #expect(card?.meaning == "短暂的")
        #expect(card?.partOfSpeech == "adj.")
        #expect(card?.phonetic == "/ɪˈfɛmərəl/")
        #expect(card?.synonyms == ["transient", "fleeting"])
        #expect(card?.antonyms == ["permanent"])
        #expect(card?.examples?.count == 1)
    }

    // MARK: - LanguageDetector

    @Test("LanguageDetector auto-swaps Chinese <-> English")
    func testLanguageDetectorAutoSwap() {
        #expect(LanguageDetector.isAlreadyTargetLanguage("这是一段中文测试文本", target: .zhHans) == true)
        #expect(LanguageDetector.isAlreadyTargetLanguage("This is an English test", target: .zhHans) == false)

        let targetForChinese = LanguageDetector.resolveTargetLanguage(
            for: "这是一段中文测试文本",
            primary: .zhHans,
            secondary: .en,
            autoSwap: true
        )
        #expect(targetForChinese == .en)

        let targetForEnglish = LanguageDetector.resolveTargetLanguage(
            for: "Hello world from Swift",
            primary: .zhHans,
            secondary: .en,
            autoSwap: true
        )
        #expect(targetForEnglish == .zhHans)

        let noSwap = LanguageDetector.resolveTargetLanguage(
            for: "这是一段中文测试文本",
            primary: .zhHans,
            secondary: .en,
            autoSwap: false
        )
        #expect(noSwap == .zhHans)
    }

    // MARK: - ThinkingFallbackCache

    @Test("ThinkingFallbackCache orders platform variants and promotes successful variant")
    func testThinkingFallbackCache() async {
        let cache = ThinkingFallbackCache()

        let gemini3 = ThinkingFallbackCache.geminiVariants(model: "gemini-3-flash")
        #expect(gemini3.first == .thinkingLevelMinimal)

        let openRouter = ThinkingFallbackCache.openAIVariants(baseUrl: "https://openrouter.ai/api/v1", model: "deepseek/deepseek-r1")
        #expect(openRouter.first == .reasoningDisabled)

        let ollamaLlama = ThinkingFallbackCache.openAIVariants(baseUrl: "http://localhost:11434/v1", model: "llama3.2")
        #expect(ollamaLlama.first == .thinkFalse)

        let ollamaQwen = ThinkingFallbackCache.openAIVariants(baseUrl: "http://localhost:11434/v1", model: "qwen2.5:7b")
        #expect(ollamaQwen.first == .enableThinkingFalse)

        await cache.recordOpenAISuccess(key: "https://api.deepseek.com/v1::deepseek-chat", variant: .enableThinkingFalse)
        let ordered = await cache.orderedOpenAIVariants(
            key: "https://api.deepseek.com/v1::deepseek-chat",
            baseUrl: "https://api.deepseek.com/v1",
            model: "deepseek-chat"
        )
        #expect(ordered.first == .enableThinkingFalse)
    }

    // MARK: - LRUCacheStore

    @Test("LRUCacheStore supports store, lookup, LRU eviction, TTL expiry, and clear")
    func testLRUCacheStore() async {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("translens-cache-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let store = LRUCacheStore(fileURL: tempFile, maxEntries: 2, ttlSeconds: 60)
        let now = Date()

        let k1 = LRUCacheStore.buildKey(text: "one", targetLanguage: .zhHans, effectiveTone: "natural", provider: ProviderProfile.defaults[0])
        let k2 = LRUCacheStore.buildKey(text: "two", targetLanguage: .zhHans, effectiveTone: "natural", provider: ProviderProfile.defaults[0])
        let k3 = LRUCacheStore.buildKey(text: "three", targetLanguage: .zhHans, effectiveTone: "natural", provider: ProviderProfile.defaults[0])

        await store.store(key: k1, value: "一", now: now)
        await store.store(key: k2, value: "二", now: now.addingTimeInterval(1))
        // Touch k1 so k2 becomes LRU
        let hit1 = await store.lookup(key: k1, now: now.addingTimeInterval(2))
        #expect(hit1?.value == "一")

        // Adding k3 should evict k2
        await store.store(key: k3, value: "三", now: now.addingTimeInterval(3))
        #expect(await store.count(now: now.addingTimeInterval(3)) == 2)
        #expect(await store.lookup(key: k2, now: now.addingTimeInterval(4)) == nil)
        #expect(await store.lookup(key: k1, now: now.addingTimeInterval(4))?.value == "一")

        // TTL expiration
        #expect(await store.lookup(key: k3, now: now.addingTimeInterval(120)) == nil)

        await store.clear()
        #expect(await store.count() == 0)
    }

    // MARK: - TokenUsageStore

    @Test("TokenUsageStore accumulates per-provider stats and rolls over daily")
    func testTokenUsageStore() async {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("translens-usage-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let store = TokenUsageStore(fileURL: tempFile)
        let day1 = Date(timeIntervalSince1970: 1_700_000_000)
        let day2 = day1.addingTimeInterval(86_400)

        let s1 = await store.record(
            TokenUsageDelta(inputTokens: 100, outputTokens: 50, thinkingTokens: 10),
            providerKey: "profile-gemini",
            providerName: "Google Gemini",
            now: day1
        )
        #expect(s1.today.totalTokens == 160)
        #expect(s1.total.totalTokens == 160)
        #expect(s1.byProvider["profile-gemini"]?.bucket.requests == 1)

        // Next day: today resets while total keeps accumulating
        let s2 = await store.record(
            TokenUsageDelta(inputTokens: 40, outputTokens: 20),
            providerKey: "profile-deepseek",
            providerName: "DeepSeek",
            now: day2
        )
        #expect(s2.today.totalTokens == 60)
        #expect(s2.total.totalTokens == 220)
        #expect(s2.byProvider.count == 2)

        let cleared = await store.clear(now: day2)
        #expect(cleared.total.totalTokens == 0)
    }

    // MARK: - Hover Selection Helpers

    @MainActor
    @Test("AccessibilitySelectionReader.isIgnoredControlRole filters UI chrome and allows text roles")
    func testIgnoredControlRole() {
        #expect(AccessibilitySelectionReader.isIgnoredControlRole("AXButton") == true)
        #expect(AccessibilitySelectionReader.isIgnoredControlRole("AXScrollBar") == true)
        #expect(AccessibilitySelectionReader.isIgnoredControlRole("AXTitleBar") == true)
        #expect(AccessibilitySelectionReader.isIgnoredControlRole("AXTabButton") == true)

        #expect(AccessibilitySelectionReader.isIgnoredControlRole("AXStaticText") == false)
        #expect(AccessibilitySelectionReader.isIgnoredControlRole("AXTextArea") == false)
        #expect(AccessibilitySelectionReader.isIgnoredControlRole("AXWebArea") == false)
    }

    @MainActor
    @Test("GlobalMouseSelectionMonitor.shouldCheckSelection detects drag, double click, and shift click")
    func testShouldCheckSelection() {
        #expect(GlobalMouseSelectionMonitor.shouldCheckSelection(dragDistance: 0, clickCount: 1, shiftHeld: false) == false)
        #expect(GlobalMouseSelectionMonitor.shouldCheckSelection(dragDistance: 4.9, clickCount: 1, shiftHeld: false) == false)
        #expect(GlobalMouseSelectionMonitor.shouldCheckSelection(dragDistance: 5.0, clickCount: 1, shiftHeld: false) == true)
        #expect(GlobalMouseSelectionMonitor.shouldCheckSelection(dragDistance: 0, clickCount: 2, shiftHeld: false) == true)
        #expect(GlobalMouseSelectionMonitor.shouldCheckSelection(dragDistance: 0, clickCount: 1, shiftHeld: true) == true)
    }
}
