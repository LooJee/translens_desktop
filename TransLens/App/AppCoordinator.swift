import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class AppCoordinator {
    let keychainStore = KeychainStore()
    let cacheStore = LRUCacheStore()
    let tokenUsageStore = TokenUsageStore()
    let settingsStore: SettingsStore
    let historyStore = HistoryStore()
    let translationService: TranslationService
    let pronunciationService = PronunciationService()
    let permissionsManager = PermissionsManager()
    let selectionReader = AccessibilitySelectionReader()
    let mouseMonitor: GlobalMouseSelectionMonitor
    let ocrService = ScreenOCRService()
    let hotkeysManager = HotkeysManager()
    let updaterController = UpdaterController()

    private let floatingPanelController = FloatingPanelController()
    private let hoverTriggerController = HoverTriggerController()

    // Floating panel state
    var panelInputText: String = ""
    var panelTranslatedText: String = ""
    var panelWordCard: WordCard?
    var panelTargetLanguage: TargetLanguage = .zhHans
    var panelAutoSwapped: Bool = false
    var panelFromCache: Bool = false
    var panelProviderUsed: String = ""
    var isTranslating: Bool = false
    var panelErrorMessage: String?
    var panelErrorNeedsSettings: Bool = false
    var isPanelPinned: Bool = false
    var isSourceExpanded: Bool = true
    var focusInputOnAppear: Bool = false
    var focusInputTick: Int = 0

    // Dashboard stats mirrors for reactive SwiftUI display
    private(set) var tokenStats: TokenUsageStats = TokenUsageStats.empty()
    private(set) var cacheCount: Int = 0

    private var activeTask: Task<Void, Never>?
    private var requestSeq: Int = 0
    private var overrideTargetLang: TargetLanguage?

    var openSettingsAction: (() -> Void)?
    var openHistoryAction: (() -> Void)?

    init() {
        let settings = SettingsStore(keychainStore: keychainStore)
        self.settingsStore = settings
        self.translationService = TranslationService(
            keychainStore: keychainStore,
            cacheStore: cacheStore,
            tokenUsageStore: tokenUsageStore
        )
        self.mouseMonitor = GlobalMouseSelectionMonitor(selectionReader: selectionReader)
        self.panelTargetLanguage = settings.settings.primaryTargetLanguage

        floatingPanelController.isPinnedProvider = { [weak self] in
            self?.isPanelPinned ?? false
        }
        floatingPanelController.onClose = { [weak self] in
            self?.activeTask?.cancel()
            self?.pronunciationService.stop()
        }

        setupSystemMonitors()
        Task { @MainActor [weak self] in
            self?.applyLaunchConfiguration()
            await self?.refreshStats()
        }
    }

    func applyLaunchConfiguration() {
        settingsStore.applyDockVisibility()
        syncMouseMonitor()
    }

    func syncMouseMonitor() {
        mouseMonitor.configure(
            enabled: settingsStore.settings.enableHoverTrigger,
            excludedBundleIDs: settingsStore.settings.excludedBundleIDs
        )
    }

    func refreshStats() async {
        tokenStats = await tokenUsageStore.loadStats()
        cacheCount = await cacheStore.count()
    }

    // MARK: - Triggers

    func triggerSelectionTranslate() {
        hoverTriggerController.hide()
        Task { @MainActor in
            let mousePoint = NSEvent.mouseLocation
            if !permissionsManager.isAccessibilityGranted {
                permissionsManager.requestAccessibilityPrompt()
            }
            if let text = await selectionReader.readSelectedTextWithClipboardFallback(), !text.isEmpty {
                presentAndTranslate(
                    text: text,
                    near: mousePoint,
                    expandSource: WordCardHelper.extractSingleWord(text) == nil,
                    focusInput: false
                )
            } else {
                openInputTranslator()
            }
        }
    }

    func openInputTranslator() {
        hoverTriggerController.hide()
        overrideTargetLang = nil
        panelTargetLanguage = settingsStore.settings.primaryTargetLanguage
        panelAutoSwapped = false
        panelErrorMessage = nil
        panelErrorNeedsSettings = false
        isSourceExpanded = true
        focusInputOnAppear = true
        focusInputTick += 1
        presentFloatingPanel(near: nil, activate: true)
    }

    func triggerOCRTranslate() {
        hoverTriggerController.hide()
        Task { @MainActor in
            if !permissionsManager.isScreenRecordingGranted {
                _ = permissionsManager.requestScreenRecordingPrompt()
                permissionsManager.refresh()
                if !permissionsManager.isScreenRecordingGranted {
                    panelInputText = ""
                    panelTranslatedText = ""
                    panelWordCard = nil
                    panelErrorMessage = "需要「屏幕录制」权限才能截屏 OCR 识别文字，请在系统设置授权后重试。"
                    panelErrorNeedsSettings = true
                    isSourceExpanded = true
                    focusInputOnAppear = false
                    presentFloatingPanel(near: nil, activate: true)
                    return
                }
            }

            do {
                guard let recognized = try await ocrService.captureAndRecognize() else {
                    return
                }
                presentAndTranslate(
                    text: recognized,
                    near: nil,
                    expandSource: true,
                    focusInput: false
                )
            } catch {
                panelTranslatedText = ""
                panelWordCard = nil
                panelErrorMessage = error.localizedDescription
                panelErrorNeedsSettings = false
                isSourceExpanded = true
                presentFloatingPanel(near: nil, activate: true)
            }
        }
    }

    func openInFloatingPanel(historyItem: HistoryItem) {
        overrideTargetLang = historyItem.targetLanguage
        panelInputText = historyItem.sourceText
        panelTranslatedText = historyItem.translatedText
        panelWordCard = historyItem.wordCard
        panelTargetLanguage = historyItem.targetLanguage
        panelProviderUsed = historyItem.providerName
        panelAutoSwapped = false
        panelFromCache = false
        panelErrorMessage = nil
        panelErrorNeedsSettings = false
        isTranslating = false
        isSourceExpanded = historyItem.wordCard == nil
        focusInputOnAppear = false
        presentFloatingPanel(near: nil, activate: true)
    }

    // MARK: - Panel Actions

    func translateFromInput() {
        let trimmed = panelInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        overrideTargetLang = nil
        runTranslation(text: trimmed, bypassCache: false)
    }

    func retranslateCurrent(bypassCache: Bool) {
        let trimmed = panelInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        runTranslation(text: trimmed, bypassCache: bypassCache)
    }

    func lookupWordInPanel(_ word: String) {
        overrideTargetLang = nil
        panelInputText = word
        isSourceExpanded = false
        runTranslation(text: word, bypassCache: false)
    }

    func switchProviderInPanel(to profileId: String) {
        settingsStore.switchProvider(id: profileId)
        retranslateCurrent(bypassCache: false)
    }

    func overrideTargetLanguageInPanel(to language: TargetLanguage) {
        overrideTargetLang = language
        panelTargetLanguage = language
        panelAutoSwapped = false
        retranslateCurrent(bypassCache: false)
    }

    func switchToneInPanel(to tone: TranslationTone) {
        settingsStore.settings.tone = tone
        retranslateCurrent(bypassCache: false)
    }

    func toggleCurrentStar() {
        historyStore.toggleStar(
            sourceText: panelInputText,
            translatedText: panelTranslatedText,
            targetLanguage: panelTargetLanguage,
            providerName: panelProviderUsed.isEmpty ? settingsStore.activeProvider.name : panelProviderUsed,
            wordCard: panelWordCard
        )
    }

    func clearPanelInput() {
        activeTask?.cancel()
        isTranslating = false
        panelInputText = ""
        panelTranslatedText = ""
        panelWordCard = nil
        panelErrorMessage = nil
        panelErrorNeedsSettings = false
        panelFromCache = false
        isSourceExpanded = true
    }

    func closePanel() {
        floatingPanelController.hide()
    }

    func openSettingsWindow() {
        if let openSettingsAction {
            openSettingsAction()
        } else {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
    }

    func openHistoryWindow() {
        openHistoryAction?()
    }

    func clearCache() async {
        await cacheStore.clear()
        await refreshStats()
    }

    func clearTokenUsage() async {
        tokenStats = await tokenUsageStore.clear()
    }

    // MARK: - Private Helpers

    private func setupSystemMonitors() {
        mouseMonitor.shouldIgnoreMouseDown = { [weak self] point in
            self?.hoverTriggerController.contains(screenPoint: point) ?? false
        }
        mouseMonitor.onSelectionDetected = { [weak self] text, point in
            guard let self else { return }
            self.hoverTriggerController.show(text: text, near: point) { [weak self] capturedText, capturedPoint in
                self?.presentAndTranslate(
                    text: capturedText,
                    near: capturedPoint,
                    expandSource: WordCardHelper.extractSingleWord(capturedText) == nil,
                    focusInput: false
                )
            }
        }
        mouseMonitor.onDismissRequested = { [weak self] in
            self?.hoverTriggerController.hide()
        }

        permissionsManager.onAccessibilityGranted = { [weak self] in
            self?.mouseMonitor.restart()
        }

        hotkeysManager.register(
            onTranslateSelection: { [weak self] in
                self?.triggerSelectionTranslate()
            },
            onOpenInputTranslator: { [weak self] in
                self?.openInputTranslator()
            },
            onOCRTranslate: { [weak self] in
                self?.triggerOCRTranslate()
            }
        )
    }

    private func presentAndTranslate(
        text: String,
        near point: NSPoint?,
        expandSource: Bool,
        focusInput: Bool
    ) {
        overrideTargetLang = nil
        panelInputText = text
        isSourceExpanded = expandSource
        focusInputOnAppear = focusInput
        if focusInput { focusInputTick += 1 }
        presentFloatingPanel(near: point, activate: true)
        runTranslation(text: text, bypassCache: false)
    }

    private func presentFloatingPanel(near point: NSPoint?, activate: Bool) {
        floatingPanelController.show(
            rootView: FloatingTranslatorView(coordinator: self),
            near: point,
            activate: activate
        )
    }

    private func runTranslation(text: String, bypassCache: Bool) {
        activeTask?.cancel()
        requestSeq += 1
        let mySeq = requestSeq
        let currentSettings = settingsStore.settings
        let explicitTarget = overrideTargetLang

        let resolvedTarget = explicitTarget ?? LanguageDetector.resolveTargetLanguage(
            for: text,
            primary: currentSettings.primaryTargetLanguage,
            secondary: currentSettings.secondaryTargetLanguage,
            autoSwap: currentSettings.enableAutoSwap
        )
        panelTargetLanguage = resolvedTarget
        panelAutoSwapped = (explicitTarget == nil && resolvedTarget != currentSettings.primaryTargetLanguage)
        panelTranslatedText = ""
        panelWordCard = nil
        panelFromCache = false
        panelErrorMessage = nil
        panelErrorNeedsSettings = false
        isTranslating = true

        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.translationService.translate(
                    text: text,
                    settings: currentSettings,
                    overrideTargetLanguage: explicitTarget,
                    bypassCache: bypassCache
                ) { partialText in
                    await MainActor.run {
                        guard mySeq == self.requestSeq else { return }
                        self.panelTranslatedText = partialText
                    }
                }

                guard !Task.isCancelled, mySeq == self.requestSeq else { return }
                self.panelTranslatedText = result.translatedText
                self.panelWordCard = result.wordCard
                self.panelFromCache = result.cached
                self.panelProviderUsed = result.providerUsed
                self.panelTargetLanguage = result.targetLanguage
                self.isTranslating = false
                if result.wordCard != nil {
                    self.isSourceExpanded = false
                }

                if currentSettings.enableHistory {
                    self.historyStore.add(
                        sourceText: text,
                        translatedText: result.translatedText,
                        targetLanguage: result.targetLanguage,
                        providerName: result.providerUsed,
                        wordCard: result.wordCard
                    )
                }

                await self.refreshStats()
            } catch is CancellationError {
                // Superseded by newer translation
            } catch {
                guard mySeq == self.requestSeq else { return }
                self.isTranslating = false
                self.panelErrorMessage = error.localizedDescription
                if let tErr = error as? TranslationError {
                    self.panelErrorNeedsSettings = tErr.isConfigurationOrAuthError
                } else {
                    self.panelErrorNeedsSettings = false
                }
            }
        }
    }
}
