import KeyboardShortcuts
import SwiftUI

struct MenuBarView: View {
    @Bindable var coordinator: AppCoordinator
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "character.bubble.fill")
                        .foregroundStyle(Color.accentColor)
                    Text("译境 TransLens")
                        .font(.system(size: 13.5, weight: .bold))
                }
                Spacer()
                Button {
                    openSettingsWindow()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5))
                }
                .buttonStyle(.borderless)
                .help("偏好设置 (⌘,)")
            }

            Divider()

            // Quick Actions
            VStack(spacing: 4) {
                menuActionButton(title: "输入翻译", icon: "text.bubble", shortcut: "⌥A") {
                    coordinator.openInputTranslator()
                }
                menuActionButton(title: "划词翻译", icon: "text.cursor", shortcut: "⌥D") {
                    coordinator.triggerSelectionTranslate()
                }
                menuActionButton(title: "截屏 OCR 翻译", icon: "viewfinder", shortcut: "⌥S") {
                    coordinator.triggerOCRTranslate()
                }
            }

            Divider()

            // Quick Provider & Language
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("翻译引擎")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { coordinator.settingsStore.settings.activeProviderId },
                        set: { coordinator.settingsStore.switchProvider(id: $0) }
                    )) {
                        ForEach(coordinator.settingsStore.settings.savedProviders) { profile in
                            Text(profile.name).tag(profile.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 165)
                }

                HStack {
                    Text("主目标语")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { coordinator.settingsStore.settings.primaryTargetLanguage },
                        set: { coordinator.settingsStore.settings.primaryTargetLanguage = $0 }
                    )) {
                        ForEach(TargetLanguage.allCases) { lang in
                            Text(lang.shortName).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 165)
                }
            }

            Divider()

            // Quick Toggles
            VStack(alignment: .leading, spacing: 6) {
                Toggle("鼠标划词悬浮「译」图标", isOn: Binding(
                    get: { coordinator.settingsStore.settings.enableHoverTrigger },
                    set: {
                        coordinator.settingsStore.settings.enableHoverTrigger = $0
                        coordinator.syncMouseMonitor()
                    }
                ))
                .font(.system(size: 12))

                if coordinator.settingsStore.settings.enableHoverTrigger && !coordinator.permissionsManager.isAccessibilityGranted {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Text("划词悬浮按钮需开启辅助功能权限")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("前往授权") {
                            _ = coordinator.permissionsManager.requestAccessibilityPrompt()
                            coordinator.permissionsManager.openAccessibilitySettings()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                }

                Toggle("单词词典详情卡", isOn: Binding(
                    get: { coordinator.settingsStore.settings.wordCard.enabled },
                    set: { coordinator.settingsStore.settings.wordCard.enabled = $0 }
                ))
                .font(.system(size: 12))

                Toggle("关闭深度思考（省 Token）", isOn: Binding(
                    get: { coordinator.settingsStore.settings.disableThinking },
                    set: { coordinator.settingsStore.settings.disableThinking = $0 }
                ))
                .font(.system(size: 12))

                Toggle("中英智能互译", isOn: Binding(
                    get: { coordinator.settingsStore.settings.enableAutoSwap },
                    set: { coordinator.settingsStore.settings.enableAutoSwap = $0 }
                ))
                .font(.system(size: 12))
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Divider()

            // Token Summary
            Button {
                openSettingsWindow()
            } label: {
                HStack {
                    Text("Token 用量")
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Text("今日 \(formatTokenCount(coordinator.tokenStats.today.totalTokens)) · 累计 \(formatTokenCount(coordinator.tokenStats.total.totalTokens))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)

            Divider()

            // Footer
            HStack {
                Button("历史与生词本") {
                    coordinator.openHistoryAction = {
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "history")
                    }
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "history")
                }
                .buttonStyle(.link)
                .font(.system(size: 12))

                Spacer()

                Button("偏好设置…") {
                    openSettingsWindow()
                }
                .buttonStyle(.link)
                .font(.system(size: 12))

                Text("·")
                    .foregroundStyle(.tertiary)

                Button("退出") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
            }
        }
        .padding(14)
        .frame(width: 286)
        .onAppear {
            coordinator.openSettingsAction = {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            coordinator.openHistoryAction = {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "history")
            }
            Task {
                await coordinator.refreshStats()
            }
        }
    }

    private func openSettingsWindow() {
        coordinator.openSettingsAction = {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
    }

    private func menuActionButton(
        title: String,
        icon: String,
        shortcut: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
                Text(shortcut)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func formatTokenCount(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.2fM", Double(count) / 1_000_000.0)
        }
        if count >= 10_000 {
            return String(format: "%.1fK", Double(count) / 1_000.0)
        }
        return NumberFormatter.localizedString(from: NSNumber(value: count), number: .decimal)
    }
}
