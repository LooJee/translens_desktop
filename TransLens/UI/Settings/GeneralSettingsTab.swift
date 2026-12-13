import SwiftUI

struct GeneralSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @State private var launchAtLoginError: String?
    @State private var excludedBundleInput: String = ""

    var body: some View {
        Form {
            Section("启动与外观") {
                Toggle("开机自动启动", isOn: Binding(
                    get: { coordinator.settingsStore.isLaunchAtLoginEnabled },
                    set: { newValue in
                        do {
                            try coordinator.settingsStore.setLaunchAtLogin(newValue)
                            launchAtLoginError = nil
                        } catch {
                            launchAtLoginError = "设置开机自启失败：\(error.localizedDescription)"
                        }
                    }
                ))

                if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                Toggle("在 Dock 中显示应用图标（关闭则仅驻留菜单栏）", isOn: Binding(
                    get: { coordinator.settingsStore.settings.showDockIcon },
                    set: {
                        coordinator.settingsStore.settings.showDockIcon = $0
                        coordinator.settingsStore.applyDockVisibility()
                    }
                ))
            }

            Section("语言与风格") {
                Picker("主目标语言", selection: Binding(
                    get: { coordinator.settingsStore.settings.primaryTargetLanguage },
                    set: { coordinator.settingsStore.settings.primaryTargetLanguage = $0 }
                )) {
                    ForEach(TargetLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }

                Toggle("智能互译（源文本已是主目标语言时，自动互译为副目标语言）", isOn: Binding(
                    get: { coordinator.settingsStore.settings.enableAutoSwap },
                    set: { coordinator.settingsStore.settings.enableAutoSwap = $0 }
                ))

                if coordinator.settingsStore.settings.enableAutoSwap {
                    Picker("副目标语言", selection: Binding(
                        get: { coordinator.settingsStore.settings.secondaryTargetLanguage },
                        set: { coordinator.settingsStore.settings.secondaryTargetLanguage = $0 }
                    )) {
                        ForEach(TargetLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                }

                Picker("默认翻译语气", selection: Binding(
                    get: { coordinator.settingsStore.settings.tone },
                    set: { coordinator.settingsStore.settings.tone = $0 }
                )) {
                    ForEach(TranslationTone.allCases) { tone in
                        Text(tone.displayName).tag(tone)
                    }
                }
            }

            Section("鼠标划词悬浮图标") {
                Toggle("在其它应用中划词后自动弹出「译」悬浮按钮", isOn: Binding(
                    get: { coordinator.settingsStore.settings.enableHoverTrigger },
                    set: {
                        coordinator.settingsStore.settings.enableHoverTrigger = $0
                        coordinator.syncMouseMonitor()
                    }
                ))

                VStack(alignment: .leading, spacing: 6) {
                    Text("排除应用（Bundle ID，逗号分隔，例如 com.apple.Terminal）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("例如：com.apple.Terminal, com.microsoft.VSCode", text: $excludedBundleInput)
                        .textFieldStyle(.roundedBorder)
                        .onAppear {
                            excludedBundleInput = coordinator.settingsStore.settings.excludedBundleIDs.joined(separator: ", ")
                        }
                        .onChange(of: excludedBundleInput) { _, newValue in
                            let parsed = newValue
                                .split(separator: ",")
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty }
                            coordinator.settingsStore.settings.excludedBundleIDs = parsed
                            coordinator.syncMouseMonitor()
                        }
                }
            }

            Section("系统权限状态") {
                permissionRow(
                    title: "辅助功能（Accessibility）",
                    description: "用于全局划词取词与鼠标划词悬浮「译」图标",
                    granted: coordinator.permissionsManager.isAccessibilityGranted,
                    onRequest: { _ = coordinator.permissionsManager.requestAccessibilityPrompt() },
                    onOpenSettings: { coordinator.permissionsManager.openAccessibilitySettings() }
                )

                permissionRow(
                    title: "屏幕录制（Screen Recording）",
                    description: "用于截屏框选并本地离线 OCR 识别文字",
                    granted: coordinator.permissionsManager.isScreenRecordingGranted,
                    onRequest: { _ = coordinator.permissionsManager.requestScreenRecordingPrompt() },
                    onOpenSettings: { coordinator.permissionsManager.openScreenRecordingSettings() }
                )
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 6)
    }

    private func permissionRow(
        title: String,
        description: String,
        granted: Bool,
        onRequest: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(granted ? .green : .orange)
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                }
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if granted {
                Text("已授权")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            } else {
                HStack(spacing: 6) {
                    Button("请求授权", action: onRequest)
                    Button("系统设置", action: onOpenSettings)
                }
                .controlSize(.small)
            }
        }
    }
}
