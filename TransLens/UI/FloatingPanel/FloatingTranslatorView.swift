import AppKit
import SwiftUI

struct FloatingTranslatorView: View {
    @Bindable var coordinator: AppCoordinator
    @FocusState private var isInputFocused: Bool
    @State private var copiedFeedback = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.6)
            languageAndToneBar
            Divider().opacity(0.4)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if coordinator.isSourceExpanded || coordinator.panelInputText.isEmpty || coordinator.panelWordCard == nil {
                        sourceEditorSection
                    }

                    resultSection
                }
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if coordinator.focusInputOnAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isInputFocused = true
                }
            }
        }
        .onChange(of: coordinator.focusInputTick) { _, _ in
            if coordinator.focusInputOnAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isInputFocused = true
                }
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(coordinator.settingsStore.settings.savedProviders) { profile in
                    Button {
                        coordinator.switchProviderInPanel(to: profile.id)
                    } label: {
                        HStack {
                            Text(profile.name)
                            if profile.id == coordinator.settingsStore.activeProvider.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.accentColor)
                    Text(coordinator.settingsStore.activeProvider.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if coordinator.panelFromCache {
                Text("缓存")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(red: 0.02, green: 0.47, blue: 0.34))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
            }

            Spacer()

            HStack(spacing: 4) {
                if !coordinator.panelInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    iconButton(
                        systemName: "arrow.clockwise",
                        help: "绕过缓存重新翻译"
                    ) {
                        coordinator.retranslateCurrent(bypassCache: true)
                    }
                }

                if !coordinator.panelTranslatedText.isEmpty {
                    let starred = coordinator.historyStore.isStarred(sourceText: coordinator.panelInputText)
                    iconButton(
                        systemName: starred ? "star.fill" : "star",
                        tint: starred ? .yellow : .secondary,
                        help: starred ? "取消收藏" : "收藏到生词本"
                    ) {
                        coordinator.toggleCurrentStar()
                    }

                    Button {
                        copyTranslation()
                    } label: {
                        Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 12))
                            .foregroundStyle(copiedFeedback ? .green : .secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("复制译文")
                }

                iconButton(
                    systemName: coordinator.isPanelPinned ? "pin.fill" : "pin",
                    tint: coordinator.isPanelPinned ? .accentColor : .secondary,
                    help: coordinator.isPanelPinned ? "取消置顶（失焦自动关闭）" : "图钉置顶浮窗"
                ) {
                    coordinator.isPanelPinned.toggle()
                }

                iconButton(systemName: "xmark", help: "关闭 (Esc)") {
                    coordinator.closePanel()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Language & Tone Bar

    private var languageAndToneBar: some View {
        HStack(spacing: 8) {
            Text("自动识别")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            Image(systemName: "arrow.right")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            Menu {
                ForEach(TargetLanguage.allCases) { lang in
                    Button {
                        coordinator.overrideTargetLanguageInPanel(to: lang)
                    } label: {
                        HStack {
                            Text(lang.displayName)
                            if lang == coordinator.panelTargetLanguage {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(coordinator.panelTargetLanguage.shortName)
                        .font(.system(size: 11.5, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if coordinator.panelAutoSwapped {
                Text("智能互译")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
            }

            Spacer()

            Menu {
                ForEach(TranslationTone.allCases) { tone in
                    Button {
                        coordinator.switchToneInPanel(to: tone)
                    } label: {
                        HStack {
                            Text(tone.displayName)
                            if tone == coordinator.settingsStore.settings.tone {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(coordinator.settingsStore.settings.tone.displayName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if coordinator.panelWordCard != nil {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        coordinator.isSourceExpanded.toggle()
                    }
                } label: {
                    Text(coordinator.isSourceExpanded ? "收起原文" : "编辑原文")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    // MARK: - Source Input

    private var sourceEditorSection: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ZStack(alignment: .topLeading) {
                if coordinator.panelInputText.isEmpty {
                    Text("输入或粘贴需要翻译的文本…（⌘⏎ 翻译）")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 7)
                        .padding(.leading, 8)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $coordinator.panelInputText)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .focused($isInputFocused)
                    .frame(minHeight: 54, maxHeight: 120)
                    .padding(4)
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
            )

            HStack {
                if !coordinator.panelInputText.isEmpty {
                    Button("清空") {
                        coordinator.clearPanelInput()
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    coordinator.translateFromInput()
                } label: {
                    HStack(spacing: 4) {
                        Text("翻译")
                        Text("⌘⏎")
                            .font(.system(size: 10, design: .monospaced))
                            .opacity(0.75)
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(coordinator.panelInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    // MARK: - Result Section

    @ViewBuilder
    private var resultSection: some View {
        if let err = coordinator.panelErrorMessage {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.system(size: 13))
                    Text(err)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }

                if coordinator.panelErrorNeedsSettings {
                    Button("打开引擎与密钥设置") {
                        coordinator.openSettingsWindow()
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        } else if coordinator.isTranslating && coordinator.panelTranslatedText.isEmpty && coordinator.panelWordCard == nil {
            ShimmerLoadingPlaceholder()
                .padding(.top, 4)
        } else if let wordCard = coordinator.panelWordCard {
            WordCardView(
                card: wordCard,
                onSpeak: { word, accent in
                    coordinator.pronunciationService.speak(word: word, accent: accent)
                },
                onLookupWord: { nextWord in
                    coordinator.lookupWordInPanel(nextWord)
                }
            )
        } else if !coordinator.panelTranslatedText.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(coordinator.panelTranslatedText)
                    .font(.system(size: 14))
                    .lineSpacing(4)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if coordinator.isTranslating {
                    HStack(spacing: 5) {
                        ProgressView()
                            .scaleEffect(0.55)
                            .frame(width: 12, height: 12)
                        Text("流式生成中…")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func iconButton(
        systemName: String,
        tint: Color = .secondary,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func copyTranslation() {
        let text = coordinator.panelTranslatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            copiedFeedback = false
        }
    }
}

private struct ShimmerLoadingPlaceholder: View {
    @State private var phase: CGFloat = -0.6

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            bar(widthFraction: 0.92)
            bar(widthFraction: 0.65)
        }
        .onAppear {
            withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
                phase = 1.4
            }
        }
    }

    private func bar(widthFraction: CGFloat) -> some View {
        GeometryReader { geo in
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.secondary.opacity(0.18))
                .overlay(
                    LinearGradient(
                        colors: [.clear, Color.accentColor.opacity(0.28), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .offset(x: geo.size.width * phase)
                )
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .frame(width: geo.size.width * widthFraction)
        }
        .frame(height: 12)
    }
}
