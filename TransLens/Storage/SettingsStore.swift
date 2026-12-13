import AppKit
import Foundation
import Observation
import ServiceManagement

@MainActor
@Observable
final class SettingsStore {
    private let fileURL: URL
    private let keychainStore: KeychainStore

    var settings: AppSettings {
        didSet {
            persist()
        }
    }

    private(set) var keyPresenceByProfile: [String: Bool] = [:]

    init(fileURL: URL = AppStoragePaths.settingsFile, keychainStore: KeychainStore) {
        self.fileURL = fileURL
        self.keychainStore = keychainStore

        if let data = try? Data(contentsOf: fileURL),
           var decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            if decoded.savedProviders.isEmpty {
                decoded.savedProviders = ProviderProfile.defaults
            }
            if !decoded.savedProviders.contains(where: { $0.id == decoded.activeProviderId }) {
                decoded.activeProviderId = decoded.savedProviders[0].id
            }
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }

        Task {
            await refreshKeyPresence()
        }
    }

    var activeProvider: ProviderProfile {
        settings.activeProvider
    }

    var isLaunchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        }
    }

    func applyDockVisibility() {
        let policy: NSApplication.ActivationPolicy = settings.showDockIcon ? .regular : .accessory
        NSApp.setActivationPolicy(policy)
        if settings.showDockIcon {
            NSApp.activate(ignoringOtherApps: false)
        }
    }

    func switchProvider(id: String) {
        guard settings.savedProviders.contains(where: { $0.id == id }) else { return }
        settings.activeProviderId = id
    }

    func upsertProvider(_ profile: ProviderProfile, apiKey: String?) async throws {
        if let idx = settings.savedProviders.firstIndex(where: { $0.id == profile.id }) {
            settings.savedProviders[idx] = profile
        } else {
            settings.savedProviders.append(profile)
        }
        settings.activeProviderId = profile.id

        if let apiKey, profile.type != .googleFree {
            try await keychainStore.setKey(apiKey, for: profile.id)
        }
        await refreshKeyPresence()
    }

    func deleteProvider(id: String) async {
        guard settings.savedProviders.count > 1 else { return }
        settings.savedProviders.removeAll { $0.id == id }
        if settings.activeProviderId == id {
            settings.activeProviderId = settings.savedProviders[0].id
        }
        await keychainStore.deleteKey(for: id)
        await refreshKeyPresence()
    }

    func refreshKeyPresence() async {
        var next: [String: Bool] = [:]
        for profile in settings.savedProviders {
            next[profile.id] = await keychainStore.hasKey(for: profile.id)
        }
        keyPresenceByProfile = next
    }

    func hasKey(for profile: ProviderProfile) -> Bool {
        if profile.isKeyless { return true }
        return keyPresenceByProfile[profile.id] ?? false
    }

    private func persist() {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(settings)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Ignore settings write failure
        }
    }
}
