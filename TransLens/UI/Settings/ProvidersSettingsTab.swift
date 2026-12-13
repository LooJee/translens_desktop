import SwiftUI

struct ProvidersSettingsTab: View {
    @Bindable var coordinator: AppCoordinator

    @State private var editingId: String = ""
    @State private var draftName: String = ""
    @State private var draftType: ProviderType = .gemini
    @State private var draftBaseUrl: String = ""
    @State private var draftModel: String = ""
    @State private var draftHeaderName: String = "Authorization"
    @State private var draftApiKey: String = ""

    @State private var fetchedModels: [String] = []
    @State private var selectedFetchedModel: String = ""
    @State private var isFetchingModels = false
    @State private var isTesting = false
    @State private var statusMessage: String?
    @State private var statusIsError = false

    private var savedProviders: [ProviderProfile] {
        coordinator.settingsStore.settings.savedProviders
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Saved Profiles Grid
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已保存的服务商配置（点击卡片立即切换）")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("每个服务商独立保存接口地址、模型与 Keychain 密钥。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("+ 新建服务商") {
                        addNewProvider()
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 195), spacing: 10)], spacing: 10) {
                    ForEach(savedProviders) { profile in
                        profileCard(profile)
                    }
                }

                Divider()

                // Active Profile Editor
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("当前服务商详情")
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        Button("删除当前配置", role: .destructive) {
                            deleteCurrentProvider()
                        }
                        .disabled(savedProviders.count <= 1)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("服务商显示名称")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("例如：Google Gemini / DeepSeek 官方", text: $draftName)
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Provider 协议类型")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: $draftType) {
                            ForEach(ProviderType.allCases) { type in
                                Text(type.pickerLabel).tag(type)
                            }
                        }
                        .labelsHidden()
                        .onChange(of: draftType) { _, newType in
                            onTypeChanged(newType)
                        }
                    }

                    if draftType == .googleFree {
                        Text("当前为免密钥 Google 翻译直连模式，无需填写 Base URL、模型或 API Key，点击保存即可直接使用。")
                            .font(.caption)
                            .foregroundStyle(Color(red: 0.09, green: 0.4, blue: 0.2))
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(baseUrlLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField(baseUrlPlaceholder, text: $draftBaseUrl)
                                .textFieldStyle(.roundedBorder)
                        }

                        if draftType != .deepl {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(modelLabel)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if draftType == .gemini || draftType == .openAICompatible {
                                        Button(isFetchingModels ? "拉取中…" : "拉取平台模型列表") {
                                            fetchModels()
                                        }
                                        .controlSize(.small)
                                        .disabled(isFetchingModels)
                                    }
                                }

                                TextField(modelPlaceholder, text: $draftModel)
                                    .textFieldStyle(.roundedBorder)

                                if !fetchedModels.isEmpty {
                                    Picker("已拉取 \(fetchedModels.count) 个模型 — 选择填入", selection: $selectedFetchedModel) {
                                        Text("选择模型以填入…").tag("")
                                        ForEach(fetchedModels, id: \.self) { m in
                                            Text(m).tag(m)
                                        }
                                    }
                                    .onChange(of: selectedFetchedModel) { _, picked in
                                        if !picked.isEmpty {
                                            draftModel = picked
                                        }
                                    }
                                }
                            }
                        }

                        if draftType == .customHTTP {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("自定义鉴权请求头名称")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                TextField("Authorization", text: $draftHeaderName)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(apiKeyLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            SecureField(apiKeyPlaceholder, text: $draftApiKey)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    Toggle(
                        "关闭深度思考 / 去除 <think> 标签（省 Token 提速，自动适配主流模型并降级兼容）",
                        isOn: Binding(
                            get: { coordinator.settingsStore.settings.disableThinking },
                            set: { coordinator.settingsStore.settings.disableThinking = $0 }
                        )
                    )
                    .font(.system(size: 12.5))

                    HStack {
                        if let statusMessage {
                            Text(statusMessage)
                                .font(.caption)
                                .foregroundStyle(statusIsError ? .red : .green)
                                .lineLimit(2)
                        } else {
                            Text("API Key 仅加密保存在本机 macOS Keychain 中")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button(isTesting ? "测试中…" : "测试直连") {
                            testConnection()
                        }
                        .disabled(isTesting)

                        Button("保存配置") {
                            saveCurrentDraft()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(18)
        }
        .onAppear {
            loadProfile(coordinator.settingsStore.activeProvider)
        }
    }

    // MARK: - Subviews

    private func profileCard(_ profile: ProviderProfile) -> some View {
        let isActive = profile.id == coordinator.settingsStore.activeProvider.id
        let hasKey = coordinator.settingsStore.hasKey(for: profile)

        return Button {
            selectProfile(profile)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(profile.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    if isActive {
                        badge("当前使用", fg: .white, bg: Color.accentColor)
                    } else if profile.isKeyless {
                        badge("免密钥", fg: Color(red: 0.08, green: 0.5, blue: 0.24), bg: Color.green.opacity(0.14))
                    } else if hasKey {
                        badge("已配密钥", fg: Color(red: 0.01, green: 0.41, blue: 0.63), bg: Color.blue.opacity(0.12))
                    } else {
                        badge("未配密钥", fg: .secondary, bg: Color.secondary.opacity(0.12))
                    }
                }

                Text(profile.displaySubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isActive ? Color.accentColor.opacity(0.08) : Color.secondary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isActive ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isActive ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func badge(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg, in: RoundedRectangle(cornerRadius: 4))
    }

    // MARK: - Labels

    private var baseUrlLabel: String {
        switch draftType {
        case .gemini:
            return "自定义反代 / 中转地址（可选，留空默认直连 Google 官方接口）"
        case .openAICompatible:
            return "接口 Base URL（例如 https://api.deepseek.com/v1 或 http://localhost:11434/v1）"
        case .deepl:
            return "DeepL 接口地址（Free 或 Pro）"
        case .customHTTP:
            return "自定义翻译接口 URL（POST JSON）"
        case .googleFree:
            return ""
        }
    }

    private var baseUrlPlaceholder: String {
        switch draftType {
        case .gemini: return "留空默认 https://generativelanguage.googleapis.com/v1beta"
        case .openAICompatible: return "https://api.deepseek.com/v1"
        case .deepl: return "https://api-free.deepl.com/v2/translate"
        case .customHTTP: return "https://your-translator.example.com/api/translate"
        case .googleFree: return ""
        }
    }

    private var modelLabel: String {
        switch draftType {
        case .gemini: return "Gemini 模型名称 (Model)"
        case .customHTTP: return "模型名称（可选，透传给自定义接口）"
        default: return "模型名称 (Model)"
        }
    }

    private var modelPlaceholder: String {
        switch draftType {
        case .gemini: return "gemini-2.5-flash / gemini-2.5-pro"
        case .openAICompatible: return "deepseek-chat / gpt-4o-mini / qwen2.5:7b"
        case .customHTTP: return "留空或填写自定义模型标识"
        default: return ""
        }
    }

    private var apiKeyLabel: String {
        switch draftType {
        case .gemini: return "本机 Gemini API Key（独立保存于 Keychain）"
        case .openAICompatible: return "本机 API Key（本地 Ollama 可留空）"
        case .deepl: return "本机 DeepL Auth Key（独立保存于 Keychain）"
        case .customHTTP: return "本机鉴权令牌（可选）"
        case .googleFree: return ""
        }
    }

    private var apiKeyPlaceholder: String {
        switch draftType {
        case .gemini: return "输入 Gemini API Key（AIza...）"
        case .openAICompatible: return "输入 API Key（本地 Ollama 留空即可）"
        case .deepl: return "输入 DeepL Auth Key"
        case .customHTTP: return "留空则不附带鉴权请求头"
        case .googleFree: return ""
        }
    }

    // MARK: - Actions

    private func loadProfile(_ profile: ProviderProfile) {
        editingId = profile.id
        draftName = profile.name
        draftType = profile.type
        draftBaseUrl = profile.type == .gemini && profile.baseUrl.contains("generativelanguage.googleapis.com")
            ? ""
            : profile.baseUrl
        draftModel = profile.type == .gemini && profile.model.isEmpty ? "gemini-2.5-flash" : profile.model
        draftHeaderName = profile.customHeaderName.isEmpty ? "Authorization" : profile.customHeaderName
        fetchedModels = []
        selectedFetchedModel = ""

        Task {
            draftApiKey = await coordinator.keychainStore.getKey(for: profile.id)
        }
    }

    private func selectProfile(_ profile: ProviderProfile) {
        guard profile.id != editingId else { return }
        coordinator.settingsStore.switchProvider(id: profile.id)
        loadProfile(profile)
        statusMessage = "已切换到服务商：\(profile.name)"
        statusIsError = false
    }

    private func addNewProvider() {
        let newId = "profile-custom-\(Int(Date().timeIntervalSince1970 * 1000))"
        let newProfile = ProviderProfile(
            id: newId,
            type: .openAICompatible,
            presetId: "custom-openai",
            name: "自定义服务商 \(savedProviders.count + 1)",
            baseUrl: "",
            model: ""
        )
        Task {
            try? await coordinator.settingsStore.upsertProvider(newProfile, apiKey: "")
            loadProfile(newProfile)
            statusMessage = "已新建服务商配置，填写完成后点击「保存配置」生效"
            statusIsError = false
        }
    }

    private func deleteCurrentProvider() {
        guard savedProviders.count > 1 else { return }
        let removedName = draftName
        let idToRemove = editingId
        Task {
            await coordinator.settingsStore.deleteProvider(id: idToRemove)
            loadProfile(coordinator.settingsStore.activeProvider)
            statusMessage = "已删除配置「\(removedName)」，当前切换至「\(coordinator.settingsStore.activeProvider.name)」"
            statusIsError = false
        }
    }

    private func onTypeChanged(_ newType: ProviderType) {
        fetchedModels = []
        selectedFetchedModel = ""
        if newType == .gemini {
            if draftBaseUrl.contains("deepseek.com") || draftBaseUrl.contains("openai.com") || draftBaseUrl.contains("deepl.com") || draftBaseUrl.contains("translate.googleapis.com") || draftBaseUrl.contains("localhost") {
                draftBaseUrl = ""
            }
            if draftModel.isEmpty || ["deepseek-chat", "gpt-4o-mini", "qwen2.5:7b", "gtx"].contains(draftModel) {
                draftModel = "gemini-2.5-flash"
            }
        } else if newType == .deepl && !draftBaseUrl.contains("deepl.com") {
            draftBaseUrl = "https://api-free.deepl.com/v2/translate"
        }
    }

    private func buildDraftProfile() -> ProviderProfile {
        let existingPreset = savedProviders.first(where: { $0.id == editingId })?.presetId ?? "custom"
        let trimmedName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? draftType.displayName : trimmedName

        let rawBase = draftBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedBase: String
        switch draftType {
        case .googleFree:
            cleanedBase = "https://translate.googleapis.com/translate_a/single"
        case .gemini:
            cleanedBase = rawBase.contains("generativelanguage.googleapis.com") ? "" : rawBase
        default:
            cleanedBase = rawBase
        }

        let rawModel = draftModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedModel: String
        switch draftType {
        case .googleFree:
            cleanedModel = "gtx"
        case .deepl:
            cleanedModel = ""
        case .gemini:
            cleanedModel = rawModel.isEmpty ? "gemini-2.5-flash" : rawModel
        default:
            cleanedModel = rawModel
        }

        let headerName = draftHeaderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return ProviderProfile(
            id: editingId,
            type: draftType,
            presetId: existingPreset,
            name: resolvedName,
            baseUrl: cleanedBase,
            model: cleanedModel,
            customHeaderName: headerName.isEmpty ? "Authorization" : headerName
        )
    }

    private func saveCurrentDraft() {
        let profile = buildDraftProfile()
        Task {
            do {
                try await coordinator.settingsStore.upsertProvider(profile, apiKey: draftApiKey)
                statusMessage = "已保存「\(profile.name)」（密钥已加密存入本机 Keychain）"
                statusIsError = false
            } catch {
                statusMessage = error.localizedDescription
                statusIsError = true
            }
        }
    }

    private func fetchModels() {
        isFetchingModels = true
        statusMessage = "正在拉取可用模型列表…"
        statusIsError = false
        let profile = buildDraftProfile()

        Task {
            do {
                try await coordinator.settingsStore.upsertProvider(profile, apiKey: draftApiKey)
                let models = try await coordinator.translationService.fetchModels(
                    providerType: profile.type,
                    baseUrl: profile.baseUrl,
                    profileId: profile.id,
                    apiKeyOverride: draftApiKey
                )
                fetchedModels = models
                selectedFetchedModel = models.contains(draftModel) ? draftModel : ""
                statusMessage = "成功拉取 \(models.count) 个模型"
                statusIsError = false
            } catch {
                statusMessage = error.localizedDescription
                statusIsError = true
            }
            isFetchingModels = false
        }
    }

    private func testConnection() {
        isTesting = true
        let profile = buildDraftProfile()
        statusMessage = "正在直连测试「\(profile.name)」…"
        statusIsError = false

        Task {
            do {
                try await coordinator.settingsStore.upsertProvider(profile, apiKey: draftApiKey)
                let result = try await coordinator.translationService.testConnection(
                    profile: profile,
                    apiKeyOverride: draftApiKey,
                    settings: coordinator.settingsStore.settings
                )
                await coordinator.refreshStats()
                statusMessage = "直连成功：\(result)"
                statusIsError = false
            } catch {
                statusMessage = error.localizedDescription
                statusIsError = true
            }
            isTesting = false
        }
    }
}
