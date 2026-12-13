import Foundation

enum ProviderType: String, Codable, CaseIterable, Identifiable, Sendable {
    case gemini
    case googleFree = "google-free"
    case openAICompatible = "openai-compatible"
    case deepl
    case customHTTP = "custom-http"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gemini:
            return "Gemini API"
        case .googleFree:
            return "Google 免密钥"
        case .openAICompatible:
            return "OpenAI 兼容"
        case .deepl:
            return "DeepL API"
        case .customHTTP:
            return "自定义 HTTP"
        }
    }

    var pickerLabel: String {
        switch self {
        case .gemini:
            return "Google Gemini API（客户端直连）"
        case .googleFree:
            return "Google 翻译（免密钥直连）"
        case .openAICompatible:
            return "OpenAI 兼容（DeepSeek / OpenAI / OpenRouter / 本地 Ollama）"
        case .deepl:
            return "DeepL API（Free / Pro 直连）"
        case .customHTTP:
            return "自定义 HTTP 接口直连"
        }
    }
}

struct ProviderProfile: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var type: ProviderType
    var presetId: String
    var name: String
    var baseUrl: String
    var model: String
    var customHeaderName: String

    init(
        id: String,
        type: ProviderType,
        presetId: String = "",
        name: String,
        baseUrl: String = "",
        model: String = "",
        customHeaderName: String = "Authorization"
    ) {
        self.id = id
        self.type = type
        self.presetId = presetId
        self.name = name
        self.baseUrl = baseUrl
        self.model = model
        self.customHeaderName = customHeaderName
    }

    var isLocalNoKeyUrl: Bool {
        let trimmed = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.hasPrefix("http://localhost") || trimmed.hasPrefix("http://127.0.0.1")
    }

    var isKeyless: Bool {
        type == .googleFree || isLocalNoKeyUrl
    }

    var supportsModelFetch: Bool {
        type == .gemini || type == .openAICompatible
    }

    var displaySubtitle: String {
        let modelPart: String
        if type == .googleFree {
            modelPart = "免配置直连"
        } else if !model.isEmpty {
            modelPart = model
        } else if type == .deepl {
            modelPart = "DeepL 翻译"
        } else {
            modelPart = "未填模型"
        }
        return "\(type.displayName) · \(modelPart)"
    }

    static let defaults: [ProviderProfile] = [
        ProviderProfile(
            id: "profile-gemini",
            type: .gemini,
            presetId: "gemini-default",
            name: "Google Gemini",
            baseUrl: "",
            model: "gemini-2.5-flash"
        ),
        ProviderProfile(
            id: "profile-google-free",
            type: .googleFree,
            presetId: "google-free",
            name: "Google 翻译（免密钥）",
            baseUrl: "https://translate.googleapis.com/translate_a/single",
            model: "gtx"
        ),
        ProviderProfile(
            id: "profile-deepseek",
            type: .openAICompatible,
            presetId: "deepseek",
            name: "DeepSeek",
            baseUrl: "https://api.deepseek.com/v1",
            model: "deepseek-chat"
        ),
        ProviderProfile(
            id: "profile-openai",
            type: .openAICompatible,
            presetId: "openai",
            name: "OpenAI (GPT-4o mini)",
            baseUrl: "https://api.openai.com/v1",
            model: "gpt-4o-mini"
        ),
        ProviderProfile(
            id: "profile-ollama",
            type: .openAICompatible,
            presetId: "ollama-local",
            name: "Ollama 本地模型",
            baseUrl: "http://localhost:11434/v1",
            model: "qwen2.5:7b"
        ),
        ProviderProfile(
            id: "profile-deepl",
            type: .deepl,
            presetId: "deepl-free",
            name: "DeepL API",
            baseUrl: "https://api-free.deepl.com/v2/translate",
            model: "deepl-v2"
        ),
    ]
}
