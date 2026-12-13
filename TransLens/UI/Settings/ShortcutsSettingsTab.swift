@preconcurrency import KeyboardShortcuts
import SwiftUI

struct ShortcutsSettingsTab: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        Form {
            Section("全局快捷键") {
                shortcutRow(
                    title: "划词翻译",
                    description: "读取当前应用内选中的文本并弹出翻译浮窗",
                    name: .translateSelection
                )
                shortcutRow(
                    title: "输入翻译",
                    description: "在屏幕中央唤起独立翻译浮窗并聚焦输入框",
                    name: .openInputTranslator
                )
                shortcutRow(
                    title: "截屏 OCR 翻译",
                    description: "框选屏幕区域并通过 macOS Vision 本地离线识别后翻译",
                    name: .ocrTranslate
                )
            }

            Section {
                HStack {
                    Text("若「划词翻译」快捷键在浏览器或 Electron 应用内无效，请确认已开启「辅助功能」权限。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复默认快捷键") {
                        coordinator.hotkeysManager.resetToDefaults()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 6)
    }

    private func shortcutRow(
        title: String,
        description: String,
        name: KeyboardShortcuts.Name
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            KeyboardShortcuts.Recorder(for: name)
        }
        .padding(.vertical, 2)
    }
}
