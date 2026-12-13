import Foundation

enum TranslationError: LocalizedError {
    case missingConfiguration(String)
    case httpError(statusCode: Int, message: String)
    case invalidResponse(String)

    var errorDescription: String? {
        switch self {
        case .missingConfiguration(let msg):
            return msg
        case .httpError(_, let msg):
            return msg
        case .invalidResponse(let msg):
            return msg
        }
    }

    var isConfigurationOrAuthError: Bool {
        switch self {
        case .missingConfiguration:
            return true
        case .httpError(let code, _):
            return code == 401 || code == 403
        case .invalidResponse:
            return false
        }
    }
}

struct ProviderClients: Sendable {
    private let session: URLSession
    private let thinkingCache: ThinkingFallbackCache

    init(session: URLSession = .shared, thinkingCache: ThinkingFallbackCache = ThinkingFallbackCache()) {
        self.session = session
        self.thinkingCache = thinkingCache
    }

    // MARK: - Fetch Models

    func fetchModels(providerType: ProviderType, baseUrl: String, apiKey: String) async throws -> [String] {
        switch providerType {
        case .gemini:
            let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedKey.isEmpty else {
                throw TranslationError.missingConfiguration("请先填写 Gemini API Key 再拉取可用模型列表。")
            }
            var raw = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            while raw.hasSuffix("/") { raw.removeLast() }
            let base = raw.isEmpty ? "https://generativelanguage.googleapis.com/v1beta" : raw
            let modelsBase = base.hasSuffix("/models") ? base : "\(base)/models"
            guard var comps = URLComponents(string: modelsBase) else {
                throw TranslationError.missingConfiguration("Gemini Base URL 格式无效。")
            }
            var items = comps.queryItems ?? []
            if !items.contains(where: { $0.name == "pageSize" }) {
                items.append(URLQueryItem(name: "pageSize", value: "100"))
            }
            comps.queryItems = items
            guard let url = comps.url else {
                throw TranslationError.missingConfiguration("无法构造 Gemini 模型列表 URL。")
            }

            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")

            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw TranslationError.invalidResponse("Gemini 接口未返回有效 HTTP 响应")
            }
            guard (200..<300).contains(http.statusCode) else {
                let err = String(data: data, encoding: .utf8)?.prefix(120) ?? ""
                throw TranslationError.httpError(statusCode: http.statusCode, message: "拉取 Gemini 模型失败 (\(http.statusCode)): \(err)")
            }

            let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            let rawList = (obj["models"] as? [[String: Any]]) ?? (obj["data"] as? [[String: Any]]) ?? []
            let models = Set(
                rawList.compactMap { item -> String? in
                    if let methods = item["supportedGenerationMethods"] as? [String],
                       !methods.contains("generateContent") {
                        return nil
                    }
                    let id = (item["name"] as? String ?? item["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let stripped = id.hasPrefix("models/") ? String(id.dropFirst("models/".count)) : id
                    return stripped.isEmpty ? nil : stripped
                }
            ).sorted()

            guard !models.isEmpty else {
                throw TranslationError.invalidResponse("Gemini 接口未返回支持文本生成的模型列表")
            }
            return models

        case .openAICompatible:
            var raw = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            while raw.hasSuffix("/") { raw.removeLast() }
            guard !raw.isEmpty else {
                throw TranslationError.missingConfiguration("请先填写兼容接口的 Base URL。")
            }
            if raw.hasSuffix("/chat/completions") {
                raw = String(raw.dropLast("/chat/completions".count))
            }
            let modelsUrlStr = raw.hasSuffix("/models") ? raw : "\(raw)/models"
            guard let url = URL(string: modelsUrlStr) else {
                throw TranslationError.missingConfiguration("Base URL 格式无效。")
            }

            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedKey.isEmpty {
                req.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
            }

            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw TranslationError.invalidResponse("接口未返回有效 HTTP 响应")
            }
            guard (200..<300).contains(http.statusCode) else {
                let err = String(data: data, encoding: .utf8)?.prefix(100) ?? ""
                throw TranslationError.httpError(statusCode: http.statusCode, message: "拉取模型失败 (\(http.statusCode)): \(err)")
            }

            let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            let rawList = (obj["data"] as? [[String: Any]]) ?? (obj["models"] as? [[String: Any]]) ?? []
            let models = Set(
                rawList.compactMap { item -> String? in
                    let id = (item["id"] as? String ?? item["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    return id.isEmpty ? nil : id
                }
            ).sorted()

            guard !models.isEmpty else {
                throw TranslationError.invalidResponse("接口未返回可用的模型列表")
            }
            return models

        default:
            throw TranslationError.missingConfiguration("当前协议不支持自动拉取模型列表。")
        }
    }

    // MARK: - Word Card Lookup

    func lookupWordCard(
        word: String,
        targetLanguage: TargetLanguage,
        provider: ProviderProfile,
        apiKey: String,
        disableThinking: Bool,
        options: WordCardOptions
    ) async throws -> (translated: String, wordCard: WordCard, usage: TokenUsageDelta?)? {
        switch provider.type {
        case .gemini:
            return try await lookupWordGemini(
                word: word,
                targetLanguage: targetLanguage,
                provider: provider,
                apiKey: apiKey,
                disableThinking: disableThinking,
                options: options
            )
        case .openAICompatible:
            return try await lookupWordOpenAI(
                word: word,
                targetLanguage: targetLanguage,
                provider: provider,
                apiKey: apiKey,
                disableThinking: disableThinking,
                options: options
            )
        default:
            return nil
        }
    }

    private func lookupWordGemini(
        word: String,
        targetLanguage: TargetLanguage,
        provider: ProviderProfile,
        apiKey: String,
        disableThinking: Bool,
        options: WordCardOptions
    ) async throws -> (translated: String, wordCard: WordCard, usage: TokenUsageDelta?)? {
        guard !apiKey.isEmpty else {
            throw TranslationError.missingConfiguration("请先在设置中填写你的 Gemini API Key（仅保存在本机 Keychain）。")
        }
        let base = normalizedGeminiBase(provider.baseUrl)
        let model = provider.model.isEmpty ? "gemini-2.5-flash" : provider.model
        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        guard let url = URL(string: "\(base)/models/\(encodedModel):generateContent") else {
            throw TranslationError.missingConfiguration("Gemini Base URL 无效。")
        }

        let baseBody: [String: Any] = [
            "systemInstruction": ["parts": [["text": WordCardHelper.buildWordCardPrompt(targetLanguage: targetLanguage, options: options)]]],
            "contents": [["role": "user", "parts": [["text": word]]]],
            "generationConfig": ["responseMimeType": "application/json"],
        ]

        let (data, _) = try await postGeminiWithFallback(
            url: url,
            apiKey: apiKey,
            baseBody: baseBody,
            model: model,
            disableThinking: disableThinking
        )
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let rawText = extractGeminiText(from: json)
        let cleaned = ThinkTagStripper.strip(rawText.isEmpty ? "{}" : rawText)
        let parsed = try WordCardHelper.parseJsonObject(cleaned)
        guard let card = WordCardHelper.normalizeWordCard(word: word, parsed: parsed, options: options) else {
            return nil
        }
        return (card.meaning, card, extractGeminiUsage(json))
    }

    private func lookupWordOpenAI(
        word: String,
        targetLanguage: TargetLanguage,
        provider: ProviderProfile,
        apiKey: String,
        disableThinking: Bool,
        options: WordCardOptions
    ) async throws -> (translated: String, wordCard: WordCard, usage: TokenUsageDelta?)? {
        let (base, endpoint) = try resolveOpenAIEndpoint(provider: provider, apiKey: apiKey)
        let model = provider.model.isEmpty ? "gpt-4o-mini" : provider.model
        let baseBody: [String: Any] = [
            "model": model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": WordCardHelper.buildWordCardPrompt(targetLanguage: targetLanguage, options: options)],
                ["role": "user", "content": word],
            ],
        ]

        let data = try await postOpenAIJSONWithFallback(
            endpoint: endpoint,
            baseUrl: base,
            model: model,
            apiKey: apiKey,
            baseBody: baseBody,
            disableThinking: disableThinking,
            useJsonFormat: true
        )
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let rawContent = extractOpenAIMessageContent(from: json)
        let cleaned = ThinkTagStripper.strip(rawContent.isEmpty ? "{}" : rawContent)
        let parsed = try WordCardHelper.parseJsonObject(cleaned)
        guard let card = WordCardHelper.normalizeWordCard(word: word, parsed: parsed, options: options) else {
            return nil
        }
        return (card.meaning, card, extractOpenAIUsage(json))
    }

    // MARK: - Text Translation (with Streaming for LLM Providers)

    func translateText(
        _ text: String,
        targetLanguage: TargetLanguage,
        tone: TranslationTone,
        provider: ProviderProfile,
        apiKey: String,
        disableThinking: Bool,
        onDelta: @Sendable (String) async -> Void
    ) async throws -> (translatedText: String, usage: TokenUsageDelta?) {
        switch provider.type {
        case .googleFree:
            let translated = try await translateGoogleFree(text: text, targetLanguage: targetLanguage)
            await onDelta(translated)
            return (translated, nil)

        case .gemini:
            return try await translateGeminiStreaming(
                text: text,
                targetLanguage: targetLanguage,
                tone: tone,
                provider: provider,
                apiKey: apiKey,
                disableThinking: disableThinking,
                onDelta: onDelta
            )

        case .openAICompatible:
            return try await translateOpenAIStreaming(
                text: text,
                targetLanguage: targetLanguage,
                tone: tone,
                provider: provider,
                apiKey: apiKey,
                disableThinking: disableThinking,
                onDelta: onDelta
            )

        case .deepl:
            let translated = try await translateDeepL(
                text: text,
                targetLanguage: targetLanguage,
                provider: provider,
                apiKey: apiKey
            )
            await onDelta(translated)
            return (translated, nil)

        case .customHTTP:
            let translated = try await translateCustomHTTP(
                text: text,
                targetLanguage: targetLanguage,
                tone: tone,
                provider: provider,
                apiKey: apiKey,
                disableThinking: disableThinking
            )
            await onDelta(translated)
            return (translated, nil)
        }
    }

    // MARK: - Google Free

    private func translateGoogleFree(text: String, targetLanguage: TargetLanguage) async throws -> String {
        guard var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single") else {
            throw TranslationError.invalidResponse("Google 翻译 URL 无效")
        }
        comps.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLanguage.googleCode),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text),
        ]
        guard let url = comps.url else {
            throw TranslationError.invalidResponse("Google 翻译请求构造失败")
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw TranslationError.httpError(statusCode: code, message: "Google 翻译请求失败 (HTTP \(code))")
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = root.first as? [Any] else {
            return text
        }
        let translated = sentences.compactMap { part -> String? in
            guard let pair = part as? [Any], let piece = pair.first as? String else { return nil }
            return piece
        }.joined()
        return translated.isEmpty ? text : translated
    }

    // MARK: - Gemini Streaming + Fallback

    private func translateGeminiStreaming(
        text: String,
        targetLanguage: TargetLanguage,
        tone: TranslationTone,
        provider: ProviderProfile,
        apiKey: String,
        disableThinking: Bool,
        onDelta: @Sendable (String) async -> Void
    ) async throws -> (String, TokenUsageDelta?) {
        guard !apiKey.isEmpty else {
            throw TranslationError.missingConfiguration("请先在设置中填写你的 Gemini API Key（仅保存在本机 Keychain）。")
        }
        let base = normalizedGeminiBase(provider.baseUrl)
        let model = provider.model.isEmpty ? "gemini-2.5-flash" : provider.model
        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        guard let streamUrl = URL(string: "\(base)/models/\(encodedModel):streamGenerateContent?alt=sse") else {
            throw TranslationError.missingConfiguration("Gemini Base URL 无效。")
        }

        let prompt = [
            "Translate into \(targetLanguage.shortName).",
            tone.promptGuidance,
            "Output ONLY the translation text with no quotes, notes, or original text.",
        ].joined(separator: " ")

        let baseBody: [String: Any] = [
            "systemInstruction": ["parts": [["text": prompt]]],
            "contents": [["role": "user", "parts": [["text": text]]]],
        ]

        let variants: [GeminiThinkingVariant] = disableThinking
            ? await thinkingCache.orderedGeminiVariants(key: "\(streamUrl.absoluteString)::\(model)", model: model)
            : [.none]

        var lastStatus = 0
        var lastErrorBody = ""

        for variant in variants {
            try Task.checkCancellation()
            var body = baseBody
            if let tc = variant.thinkingConfigDictionary {
                var gen = (body["generationConfig"] as? [String: Any]) ?? [:]
                gen["thinkingConfig"] = tc
                body["generationConfig"] = gen
            }
            var req = URLRequest(url: streamUrl)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (bytes, response) = try await session.bytes(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw TranslationError.invalidResponse("Gemini 接口未返回有效 HTTP 响应")
            }

            if (200..<300).contains(http.statusCode) {
                if disableThinking {
                    await thinkingCache.recordGeminiSuccess(key: "\(streamUrl.absoluteString)::\(model)", variant: variant)
                }

                var filter = StreamingThinkTagFilter()
                var fullOutput = ""
                var latestUsage: TokenUsageDelta?

                for try await line in bytes.lines {
                    try Task.checkCancellation()
                    let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard trimmedLine.hasPrefix("data:") else { continue }
                    let jsonStr = String(trimmedLine.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if jsonStr == "[DONE]" || jsonStr.isEmpty { continue }
                    guard let jsonData = jsonStr.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                        continue
                    }
                    if let usage = extractGeminiUsage(obj) {
                        latestUsage = usage
                    }
                    let chunkText = extractGeminiText(from: obj)
                    if !chunkText.isEmpty {
                        let visible = disableThinking ? filter.process(chunk: chunkText) : chunkText
                        if !visible.isEmpty {
                            fullOutput.append(visible)
                            await onDelta(fullOutput)
                        }
                    }
                }

                if disableThinking {
                    let tail = filter.flush()
                    if !tail.isEmpty {
                        fullOutput.append(tail)
                        await onDelta(fullOutput)
                    }
                    fullOutput = ThinkTagStripper.strip(fullOutput)
                } else {
                    fullOutput = fullOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                }

                return (fullOutput, latestUsage)
            }

            lastStatus = http.statusCode
            lastErrorBody = try await readErrorSnippet(from: bytes)
            if http.statusCode != 400 && http.statusCode != 422 {
                throw TranslationError.httpError(
                    statusCode: http.statusCode,
                    message: "Gemini 接口返回错误 (\(http.statusCode)): \(lastErrorBody)"
                )
            }
        }

        throw TranslationError.httpError(
            statusCode: lastStatus,
            message: "Gemini 接口返回错误 (\(lastStatus)): \(lastErrorBody)"
        )
    }

    private func postGeminiWithFallback(
        url: URL,
        apiKey: String,
        baseBody: [String: Any],
        model: String,
        disableThinking: Bool
    ) async throws -> (Data, HTTPURLResponse) {
        let cacheKey = "\(url.absoluteString)::\(model)"
        let variants: [GeminiThinkingVariant] = disableThinking
            ? await thinkingCache.orderedGeminiVariants(key: cacheKey, model: model)
            : [.none]

        var lastStatus = 0
        var lastErr = ""

        for variant in variants {
            var body = baseBody
            if let tc = variant.thinkingConfigDictionary {
                var gen = (body["generationConfig"] as? [String: Any]) ?? [:]
                gen["thinkingConfig"] = tc
                body["generationConfig"] = gen
            }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw TranslationError.invalidResponse("Gemini 接口未返回有效 HTTP 响应")
            }
            if (200..<300).contains(http.statusCode) {
                if disableThinking {
                    await thinkingCache.recordGeminiSuccess(key: cacheKey, variant: variant)
                }
                return (data, http)
            }
            lastStatus = http.statusCode
            lastErr = String((String(data: data, encoding: .utf8) ?? "").prefix(120))
            if http.statusCode != 400 && http.statusCode != 422 {
                throw TranslationError.httpError(statusCode: http.statusCode, message: "Gemini 接口返回错误 (\(http.statusCode)): \(lastErr)")
            }
        }

        throw TranslationError.httpError(statusCode: lastStatus, message: "Gemini 接口返回错误 (\(lastStatus)): \(lastErr)")
    }

    // MARK: - OpenAI-Compatible Streaming + Fallback

    private func translateOpenAIStreaming(
        text: String,
        targetLanguage: TargetLanguage,
        tone: TranslationTone,
        provider: ProviderProfile,
        apiKey: String,
        disableThinking: Bool,
        onDelta: @Sendable (String) async -> Void
    ) async throws -> (String, TokenUsageDelta?) {
        let (base, endpoint) = try resolveOpenAIEndpoint(provider: provider, apiKey: apiKey)
        let model = provider.model.isEmpty ? "gpt-4o-mini" : provider.model
        let cacheKey = "\(base)::\(model)"

        let prompt = [
            "Translate into \(targetLanguage.shortName).",
            tone.promptGuidance,
            "Output ONLY the translation text with no quotes, notes, or original text.",
        ].joined(separator: " ")

        let baseBody: [String: Any] = [
            "model": model,
            "temperature": 0.2,
            "stream": true,
            "messages": [
                ["role": "system", "content": prompt],
                ["role": "user", "content": text],
            ],
        ]

        let variants: [OpenAIThinkingVariant] = disableThinking
            ? await thinkingCache.orderedOpenAIVariants(key: cacheKey, baseUrl: base, model: model)
            : [.none]

        struct Attempt {
            var body: [String: Any]
            var variant: OpenAIThinkingVariant
        }

        var attempts: [Attempt] = []
        var seenSignatures: Set<String> = []

        func addAttempt(_ body: [String: Any], variant: OpenAIThinkingVariant) {
            guard let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]),
                  let sig = String(data: data, encoding: .utf8),
                  !seenSignatures.contains(sig) else { return }
            seenSignatures.insert(sig)
            attempts.append(Attempt(body: body, variant: variant))
        }

        for variant in variants {
            var withUsage = baseBody
            withUsage["stream_options"] = ["include_usage": true]
            for (k, v) in variant.extraFields { withUsage[k] = v }
            addAttempt(withUsage, variant: variant)

            var withoutUsage = baseBody
            for (k, v) in variant.extraFields { withoutUsage[k] = v }
            addAttempt(withoutUsage, variant: variant)
        }

        var noTemp = baseBody
        noTemp.removeValue(forKey: "temperature")
        if let first = variants.first {
            var withFirst = noTemp
            for (k, v) in first.extraFields { withFirst[k] = v }
            addAttempt(withFirst, variant: first)
        }
        addAttempt(noTemp, variant: .none)

        var lastStatus = 0
        var lastErrorBody = ""

        for attempt in attempts {
            try Task.checkCancellation()
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !apiKey.isEmpty {
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: attempt.body)

            let (bytes, response) = try await session.bytes(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw TranslationError.invalidResponse("兼容接口未返回有效 HTTP 响应")
            }

            if (200..<300).contains(http.statusCode) {
                if disableThinking {
                    await thinkingCache.recordOpenAISuccess(key: cacheKey, variant: attempt.variant)
                }

                var filter = StreamingThinkTagFilter()
                var fullOutput = ""
                var latestUsage: TokenUsageDelta?

                for try await line in bytes.lines {
                    try Task.checkCancellation()
                    let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard trimmedLine.hasPrefix("data:") else { continue }
                    let payload = String(trimmedLine.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if payload == "[DONE]" || payload.isEmpty { continue }
                    guard let jsonData = payload.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                        continue
                    }

                    if let usage = extractOpenAIUsage(obj) {
                        latestUsage = usage
                    }

                    if let choices = obj["choices"] as? [[String: Any]],
                       let delta = choices.first?["delta"] as? [String: Any],
                       let piece = delta["content"] as? String,
                       !piece.isEmpty {
                        let visible = disableThinking ? filter.process(chunk: piece) : piece
                        if !visible.isEmpty {
                            fullOutput.append(visible)
                            await onDelta(fullOutput)
                        }
                    }
                }

                if disableThinking {
                    let tail = filter.flush()
                    if !tail.isEmpty {
                        fullOutput.append(tail)
                        await onDelta(fullOutput)
                    }
                    fullOutput = ThinkTagStripper.strip(fullOutput)
                } else {
                    fullOutput = fullOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                }

                return (fullOutput, latestUsage)
            }

            lastStatus = http.statusCode
            lastErrorBody = try await readErrorSnippet(from: bytes)
            if http.statusCode != 400 && http.statusCode != 422 {
                throw TranslationError.httpError(
                    statusCode: http.statusCode,
                    message: "兼容接口返回错误 (\(http.statusCode)): \(lastErrorBody)"
                )
            }
        }

        throw TranslationError.httpError(
            statusCode: lastStatus,
            message: "兼容接口返回错误 (\(lastStatus)): \(lastErrorBody)"
        )
    }

    private func postOpenAIJSONWithFallback(
        endpoint: URL,
        baseUrl: String,
        model: String,
        apiKey: String,
        baseBody: [String: Any],
        disableThinking: Bool,
        useJsonFormat: Bool
    ) async throws -> Data {
        let cacheKey = "\(baseUrl)::\(model)"
        let variants: [OpenAIThinkingVariant] = disableThinking
            ? await thinkingCache.orderedOpenAIVariants(key: cacheKey, baseUrl: baseUrl, model: model)
            : [.none]

        struct Attempt {
            var body: [String: Any]
            var variant: OpenAIThinkingVariant
        }

        var attempts: [Attempt] = []
        var seen: Set<String> = []
        func push(_ body: [String: Any], _ variant: OpenAIThinkingVariant) {
            guard let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]),
                  let sig = String(data: data, encoding: .utf8),
                  !seen.contains(sig) else { return }
            seen.insert(sig)
            attempts.append(Attempt(body: body, variant: variant))
        }

        if useJsonFormat {
            for v in variants {
                var body = baseBody
                body["response_format"] = ["type": "json_object"]
                for (k, val) in v.extraFields { body[k] = val }
                push(body, v)
            }
        }
        for v in variants {
            var body = baseBody
            for (k, val) in v.extraFields { body[k] = val }
            push(body, v)
        }
        var noTemp = baseBody
        noTemp.removeValue(forKey: "temperature")
        if let first = variants.first {
            var body = noTemp
            for (k, val) in first.extraFields { body[k] = val }
            push(body, first)
        }
        push(noTemp, .none)

        var lastStatus = 0
        var lastErr = ""

        for attempt in attempts {
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !apiKey.isEmpty {
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: attempt.body)

            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw TranslationError.invalidResponse("兼容接口未返回有效 HTTP 响应")
            }
            if (200..<300).contains(http.statusCode) {
                if disableThinking {
                    await thinkingCache.recordOpenAISuccess(key: cacheKey, variant: attempt.variant)
                }
                return data
            }
            lastStatus = http.statusCode
            lastErr = String((String(data: data, encoding: .utf8) ?? "").prefix(120))
            if http.statusCode != 400 && http.statusCode != 422 {
                throw TranslationError.httpError(statusCode: http.statusCode, message: "兼容接口返回错误 (\(http.statusCode)): \(lastErr)")
            }
        }

        throw TranslationError.httpError(statusCode: lastStatus, message: "兼容接口返回错误 (\(lastStatus)): \(lastErr)")
    }

    // MARK: - DeepL

    private func translateDeepL(
        text: String,
        targetLanguage: TargetLanguage,
        provider: ProviderProfile,
        apiKey: String
    ) async throws -> String {
        guard !apiKey.isEmpty else {
            throw TranslationError.missingConfiguration("请先在设置中填写 DeepL API Key。")
        }
        let urlStr = provider.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedUrl = urlStr.isEmpty ? "https://api-free.deepl.com/v2/translate" : urlStr
        guard let url = URL(string: resolvedUrl) else {
            throw TranslationError.missingConfiguration("DeepL 接口地址格式无效。")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("DeepL-Auth-Key \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "text": [text],
            "target_lang": targetLanguage.deeplCode,
        ])

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw TranslationError.invalidResponse("DeepL 未返回有效 HTTP 响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let err = String((String(data: data, encoding: .utf8) ?? "").prefix(120))
            throw TranslationError.httpError(statusCode: http.statusCode, message: "DeepL 返回错误 (\(http.statusCode)): \(err)")
        }

        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let list = json["translations"] as? [[String: Any]] ?? []
        let translated = (list.first?["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !translated.isEmpty else {
            throw TranslationError.invalidResponse("DeepL 未返回译文")
        }
        return translated
    }

    // MARK: - Custom HTTP

    private func translateCustomHTTP(
        text: String,
        targetLanguage: TargetLanguage,
        tone: TranslationTone,
        provider: ProviderProfile,
        apiKey: String,
        disableThinking: Bool
    ) async throws -> String {
        let urlStr = provider.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlStr.isEmpty, let url = URL(string: urlStr) else {
            throw TranslationError.missingConfiguration("请先在设置中填写有效的自定义翻译接口 URL。")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            let headerName = provider.customHeaderName.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedHeader = headerName.isEmpty ? "Authorization" : headerName
            if resolvedHeader.lowercased() == "authorization" && !apiKey.contains(" ") {
                req.setValue("Bearer \(apiKey)", forHTTPHeaderField: resolvedHeader)
            } else {
                req.setValue(apiKey, forHTTPHeaderField: resolvedHeader)
            }
        }

        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "segments": [["id": "sel-0", "text": text]],
            "targetLanguage": targetLanguage.rawValue,
            "tone": tone.rawValue,
            "model": provider.model,
            "disableThinking": disableThinking,
        ])

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw TranslationError.invalidResponse("自定义接口未返回有效 HTTP 响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let err = String((String(data: data, encoding: .utf8) ?? "").prefix(120))
            throw TranslationError.httpError(statusCode: http.statusCode, message: "自定义接口返回错误 (\(http.statusCode)): \(err)")
        }

        let json = try JSONSerialization.jsonObject(with: data)
        var extracted = extractCustomHTTPTranslation(from: json)
        if disableThinking {
            extracted = ThinkTagStripper.strip(extracted)
        }
        guard !extracted.isEmpty else {
            throw TranslationError.invalidResponse("自定义接口未返回可解析的译文")
        }
        return extracted
    }

    // MARK: - Helpers

    private func normalizedGeminiBase(_ raw: String) -> String {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        return base.isEmpty ? "https://generativelanguage.googleapis.com/v1beta" : base
    }

    private func resolveOpenAIEndpoint(provider: ProviderProfile, apiKey: String) throws -> (String, URL) {
        var base = provider.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty else {
            throw TranslationError.missingConfiguration("请先在设置中填写 OpenAI 兼容接口的 Base URL。")
        }
        if apiKey.isEmpty && !provider.isLocalNoKeyUrl {
            throw TranslationError.missingConfiguration("请先在设置中填写 API Key（本地 Ollama 无需密钥）。")
        }
        let endpointStr = base.hasSuffix("/chat/completions") ? base : "\(base)/chat/completions"
        guard let endpoint = URL(string: endpointStr) else {
            throw TranslationError.missingConfiguration("OpenAI 兼容接口 Base URL 格式无效。")
        }
        return (base, endpoint)
    }

    private func extractGeminiText(from json: [String: Any]) -> String {
        guard let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return ""
        }
        return parts.compactMap { $0["text"] as? String }.joined()
    }

    private func extractGeminiUsage(_ json: [String: Any]) -> TokenUsageDelta? {
        guard let meta = json["usageMetadata"] as? [String: Any] else { return nil }
        let input = (meta["promptTokenCount"] as? NSNumber)?.intValue ?? 0
        let output = (meta["candidatesTokenCount"] as? NSNumber)?.intValue ?? 0
        let thinking = (meta["thoughtsTokenCount"] as? NSNumber)?.intValue ?? 0
        let total = (meta["totalTokenCount"] as? NSNumber)?.intValue ?? (input + output + thinking)
        let delta = TokenUsageDelta(inputTokens: input, outputTokens: output, thinkingTokens: thinking, totalTokens: total)
        return delta.isZero ? nil : delta
    }

    private func extractOpenAIMessageContent(from json: [String: Any]) -> String {
        guard let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return ""
        }
        return content
    }

    private func extractOpenAIUsage(_ json: [String: Any]) -> TokenUsageDelta? {
        guard let raw = json["usage"] as? [String: Any] else { return nil }
        let input = (raw["prompt_tokens"] as? NSNumber)?.intValue ?? 0
        let output = (raw["completion_tokens"] as? NSNumber)?.intValue ?? 0
        let details = raw["completion_tokens_details"] as? [String: Any]
        let thinking = (details?["reasoning_tokens"] as? NSNumber)?.intValue
            ?? (raw["reasoning_tokens"] as? NSNumber)?.intValue
            ?? 0
        let total = (raw["total_tokens"] as? NSNumber)?.intValue ?? (input + output)
        let delta = TokenUsageDelta(inputTokens: input, outputTokens: output, thinkingTokens: thinking, totalTokens: total)
        return delta.isZero ? nil : delta
    }

    private func extractCustomHTTPTranslation(from json: Any) -> String {
        if let arr = json as? [String], let first = arr.first {
            return first.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let dict = json as? [String: Any] {
            if let t = dict["t"] as? [String], let first = t.first {
                return first.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let list = dict["translations"] as? [[String: Any]], let first = list.first {
                for key in ["translatedText", "translated_text", "translation", "text"] {
                    if let s = first[key] as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return s.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
            }
            if let transMap = dict["translations"] as? [String: String], let val = transMap["sel-0"] ?? transMap.values.first {
                return val.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let s = dict["sel-0"] as? String ?? dict["translation"] as? String ?? dict["text"] as? String {
                return s.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    private func readErrorSnippet(from bytes: URLSession.AsyncBytes) async throws -> String {
        var collected = ""
        for try await line in bytes.lines {
            collected.append(line)
            if collected.count >= 160 { break }
        }
        return String(collected.prefix(120))
    }
}
