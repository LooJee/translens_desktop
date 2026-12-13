import SwiftUI

struct WordCardSettingsTab: View {
    @Bindable var coordinator: AppCoordinator

    private var optionsBinding: Binding<WordCardOptions> {
        Binding(
            get: { coordinator.settingsStore.settings.wordCard },
            set: { coordinator.settingsStore.settings.wordCard = $0 }
        )
    }

    var body: some View {
        Form {
            Section("单词详情卡开关") {
                Toggle("监测到单个单词时自动展示词典详情卡", isOn: optionsBinding.enabled)
                Text("仅向大模型请求已勾选的词典字段，未勾选的字段不会出现在 Prompt 中，从而有效节省 Token 消耗。若当前使用免密钥 Google 或 DeepL，则自动并行查询免费英文词典补全音标与例句。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("按需展示字段") {
                Toggle("音标（IPA）", isOn: optionsBinding.showPhonetic)
                Toggle("词源 / 词根拆解", isOn: optionsBinding.showEtymology)
                Toggle("同义词（支持点击芯片跳转查词）", isOn: optionsBinding.showSynonyms)
                Toggle("反义词（支持点击芯片跳转查词）", isOn: optionsBinding.showAntonyms)
                Toggle("双语例句", isOn: optionsBinding.showExamples)
            }
            .disabled(!coordinator.settingsStore.settings.wordCard.enabled)

            Section("发音策略") {
                Text("单词发音优先拉取美式 / 英式真人词典音频并缓存在内存，网络不可用或非英文词汇时自动无缝回退 macOS 系统自然语音。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 6)
    }
}
