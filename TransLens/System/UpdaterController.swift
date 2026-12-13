import AppKit
import Foundation
import Observation
@preconcurrency import Sparkle

@MainActor
@Observable
final class UpdaterController {
    private let standardController: SPUStandardUpdaterController
    let isConfigured: Bool
    var lastStatusMessage: String?

    var automaticallyChecksForUpdates: Bool {
        get {
            guard isConfigured else { return false }
            return standardController.updater.automaticallyChecksForUpdates
        }
        set {
            guard isConfigured else { return }
            standardController.updater.automaticallyChecksForUpdates = newValue
        }
    }

    init() {
        let feedURL = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let validFeed = !feedURL.isEmpty && (feedURL.hasPrefix("https://") || feedURL.hasPrefix("http://"))
        self.isConfigured = validFeed
        self.standardController = SPUStandardUpdaterController(
            startingUpdater: validFeed,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
    }

    func checkForUpdates() {
        guard isConfigured else {
            lastStatusMessage = "尚未配置更新源（Info.plist 中的 SUFeedURL），当前为本地开发构建。"
            let alert = NSAlert()
            alert.messageText = "自动更新尚未配置"
            alert.informativeText = "已内置 Sparkle 更新框架骨架。发布时请在 Info.plist 中填入有效的 SUFeedURL 与 SUPublicEDKey 公钥即可启用在线更新。"
            alert.alertStyle = .informational
            alert.addButton(withTitle: "知道了")
            alert.runModal()
            return
        }
        lastStatusMessage = nil
        standardController.checkForUpdates(nil)
    }
}
