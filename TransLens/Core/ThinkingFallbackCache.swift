import Foundation

enum GeminiThinkingVariant: Equatable, Hashable, Sendable {
    case thinkingBudgetZero
    case thinkingLevelMinimal
    case none

    var thinkingConfigDictionary: [String: Any]? {
        switch self {
        case .thinkingBudgetZero:
            return ["thinkingBudget": 0]
        case .thinkingLevelMinimal:
            return ["thinkingLevel": "minimal"]
        case .none:
            return nil
        }
    }
}

enum OpenAIThinkingVariant: Equatable, Hashable, Sendable {
    case none
    case reasoningDisabled
    case reasoningEffortNone
    case reasoningEffortMinimal
    case reasoningEffortLow
    case thinkingDisabled
    case enableThinkingFalse
    case chatTemplateEnableThinkingFalse
    case thinkFalse

    var extraFields: [String: Any] {
        switch self {
        case .none:
            return [:]
        case .reasoningDisabled:
            return ["reasoning": ["enabled": false]]
        case .reasoningEffortNone:
            return ["reasoning_effort": "none"]
        case .reasoningEffortMinimal:
            return ["reasoning_effort": "minimal"]
        case .reasoningEffortLow:
            return ["reasoning_effort": "low"]
        case .thinkingDisabled:
            return ["thinking": ["type": "disabled"]]
        case .enableThinkingFalse:
            return ["enable_thinking": false]
        case .chatTemplateEnableThinkingFalse:
            return ["chat_template_kwargs": ["enable_thinking": false]]
        case .thinkFalse:
            return ["think": false]
        }
    }
}

actor ThinkingFallbackCache {
    private var geminiCache: [String: GeminiThinkingVariant] = [:]
    private var geminiOrder: [String] = []
    private var openAICache: [String: OpenAIThinkingVariant] = [:]
    private var openAIOrder: [String] = []

    static func geminiVariants(model: String) -> [GeminiThinkingVariant] {
        let m = model.lowercased()
        if m.contains("gemini-3") {
            return [.thinkingLevelMinimal, .thinkingBudgetZero, .none]
        }
        return [.thinkingBudgetZero, .thinkingLevelMinimal, .none]
    }

    static func openAIVariants(baseUrl: String, model: String) -> [OpenAIThinkingVariant] {
        let b = baseUrl.lowercased()
        let m = model.lowercased()
        let hay = "\(b) \(m)"

        if m.range(of: #"(^|/)(gpt-4o|gpt-4\.1|gpt-4-turbo|gpt-3\.5|text-davinci)"#, options: [.regularExpression, .caseInsensitive]) != nil
            && !b.contains("openrouter") {
            return [.none]
        }
        if b.contains("openrouter.ai") {
            return [.reasoningDisabled, .reasoningEffortNone, .none]
        }
        if b.contains("volces.com") || b.contains("ark.") || m.contains("doubao") || m.contains("seed") {
            return [.thinkingDisabled, .enableThinkingFalse, .none]
        }
        if b.contains("bigmodel.cn") || b.contains("z.ai") || m.range(of: #"\bglm"#, options: .regularExpression) != nil {
            return [.thinkingDisabled, .enableThinkingFalse, .none]
        }
        if b.contains("deepseek.com") || m.contains("deepseek") {
            return [.thinkingDisabled, .enableThinkingFalse, .reasoningEffortNone, .none]
        }
        if b.contains("dashscope") || b.contains("aliyuncs.com") || b.contains("siliconflow") || b.contains("modelscope") || m.contains("qwen") || m.contains("qwq") {
            return [.enableThinkingFalse, .chatTemplateEnableThinkingFalse, .reasoningEffortNone, .none]
        }
        if b.contains(":11434") || hay.contains("ollama") {
            return [.thinkFalse, .reasoningEffortNone, .enableThinkingFalse, .none]
        }
        if b.hasPrefix("http://localhost") || b.hasPrefix("http://127.0.0.1") {
            return [.chatTemplateEnableThinkingFalse, .enableThinkingFalse, .reasoningEffortNone, .none]
        }
        if b.contains("groq.com") {
            return [.reasoningEffortNone, .reasoningEffortLow, .none]
        }
        if m.contains("claude") {
            return [.thinkingDisabled, .reasoningEffortNone, .none]
        }
        if m.range(of: #"(^|/)o[134](-|$)"#, options: .regularExpression) != nil {
            return [.reasoningEffortLow, .none]
        }
        if m.contains("gpt-5") || m.contains("gemini-2.5") || m.contains("gemini-3") {
            return [.reasoningEffortNone, .reasoningEffortMinimal, .none]
        }
        if hay.contains("moonshot") || hay.contains("kimi") || hay.contains("minimax") || hay.contains("hunyuan") || hay.contains("step") || hay.contains("grok") || b.contains("x.ai") {
            return [.thinkingDisabled, .enableThinkingFalse, .reasoningEffortNone, .none]
        }
        return [.reasoningEffortNone, .enableThinkingFalse, .thinkingDisabled, .none]
    }

    func orderedGeminiVariants(key: String, model: String) -> [GeminiThinkingVariant] {
        var variants = Self.geminiVariants(model: model)
        if let cached = geminiCache[key] {
            variants.removeAll { $0 == cached }
            variants.insert(cached, at: 0)
        }
        return variants
    }

    func recordGeminiSuccess(key: String, variant: GeminiThinkingVariant) {
        if geminiCache[key] == nil, geminiCache.count >= 50, let oldest = geminiOrder.first {
            geminiOrder.removeFirst()
            geminiCache.removeValue(forKey: oldest)
        }
        if !geminiOrder.contains(key) {
            geminiOrder.append(key)
        }
        geminiCache[key] = variant
    }

    func orderedOpenAIVariants(key: String, baseUrl: String, model: String) -> [OpenAIThinkingVariant] {
        var variants = Self.openAIVariants(baseUrl: baseUrl, model: model)
        if let cached = openAICache[key] {
            variants.removeAll { $0 == cached }
            variants.insert(cached, at: 0)
        }
        return variants
    }

    func recordOpenAISuccess(key: String, variant: OpenAIThinkingVariant) {
        if openAICache[key] == nil, openAICache.count >= 80, let oldest = openAIOrder.first {
            openAIOrder.removeFirst()
            openAICache.removeValue(forKey: oldest)
        }
        if !openAIOrder.contains(key) {
            openAIOrder.append(key)
        }
        openAICache[key] = variant
    }
}
