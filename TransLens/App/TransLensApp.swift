import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var coordinator: AppCoordinator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        coordinator?.applyLaunchConfiguration()
    }
}

@main
struct TransLensApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var coordinator = AppCoordinator()

    init() {
        // Defer delegate wiring until body or app launch
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(coordinator: coordinator)
                .onAppear {
                    appDelegate.coordinator = coordinator
                }
        } label: {
            Label("译境", systemImage: "character.bubble.fill")
                .onAppear {
                    appDelegate.coordinator = coordinator
                    coordinator.applyLaunchConfiguration()
                }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(coordinator: coordinator)
        }

        Window("历史与生词本", id: "history") {
            HistoryWindowView(coordinator: coordinator)
        }
        .defaultSize(width: 620, height: 480)
    }
}
