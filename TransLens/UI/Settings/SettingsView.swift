import SwiftUI

struct SettingsView: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        TabView {
            GeneralSettingsTab(coordinator: coordinator)
                .tabItem {
                    Label("常规", systemImage: "gearshape")
                }

            ShortcutsSettingsTab(coordinator: coordinator)
                .tabItem {
                    Label("快捷键", systemImage: "keyboard")
                }

            ProvidersSettingsTab(coordinator: coordinator)
                .tabItem {
                    Label("翻译引擎", systemImage: "cpu")
                }

            WordCardSettingsTab(coordinator: coordinator)
                .tabItem {
                    Label("单词卡片", systemImage: "book.closed")
                }

            DataAndUsageSettingsTab(coordinator: coordinator)
                .tabItem {
                    Label("缓存与统计", systemImage: "chart.bar")
                }

            AboutSettingsTab(updater: coordinator.updaterController)
                .tabItem {
                    Label("关于与更新", systemImage: "info.circle")
                }
        }
        .frame(width: 720, height: 560)
        .onAppear {
            coordinator.permissionsManager.startPolling()
            Task {
                await coordinator.refreshStats()
            }
        }
        .onDisappear {
            coordinator.permissionsManager.stopPolling()
        }
    }
}
