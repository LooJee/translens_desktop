import AppKit
import SwiftUI

struct HistoryWindowView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var filterMode: FilterMode = .all
    @State private var searchText: String = ""

    enum FilterMode: String, CaseIterable, Identifiable {
        case all = "全部历史"
        case starred = "生词收藏"
        var id: String { rawValue }
    }

    private var filteredItems: [HistoryItem] {
        let base = filterMode == .starred
            ? coordinator.historyStore.items.filter(\.isStarred)
            : coordinator.historyStore.items

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.sourceText.lowercased().contains(q)
                || $0.translatedText.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("", selection: $filterMode) {
                    ForEach(FilterMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 180)

                TextField("搜索原文或译文…", text: $searchText)
                    .textFieldStyle(.roundedBorder)

                Menu("清理") {
                    Button("清空非收藏历史") {
                        coordinator.historyStore.clearUnstarred()
                    }
                    Button("清空全部记录", role: .destructive) {
                        coordinator.historyStore.clearAll()
                    }
                }
                .fixedSize()
            }
            .padding(12)

            Divider()

            if filteredItems.isEmpty {
                ContentUnavailableView(
                    filterMode == .starred ? "暂无收藏的生词或句段" : "暂无翻译历史",
                    systemImage: filterMode == .starred ? "star" : "clock.arrow.circlepath",
                    description: Text(
                        coordinator.settingsStore.settings.enableHistory
                            ? "在翻译浮窗点击星标即可收藏生词，所有记录仅保存在本机。"
                            : "当前已在设置中关闭翻译历史记录。"
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredItems) { item in
                        HistoryRowView(
                            item: item,
                            onToggleStar: {
                                coordinator.historyStore.toggleStar(id: item.id)
                            },
                            onOpenInPanel: {
                                coordinator.openInFloatingPanel(historyItem: item)
                            },
                            onCopy: {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.translatedText, forType: .string)
                            },
                            onDelete: {
                                coordinator.historyStore.delete(id: item.id)
                            }
                        )
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(minWidth: 560, minHeight: 420)
    }
}

private struct HistoryRowView: View {
    let item: HistoryItem
    let onToggleStar: () -> Void
    let onOpenInPanel: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.sourceText)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                        .textSelection(.enabled)

                    Text(item.translatedText)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }

                Spacer()

                HStack(spacing: 6) {
                    Button(action: onToggleStar) {
                        Image(systemName: item.isStarred ? "star.fill" : "star")
                            .foregroundStyle(item.isStarred ? .yellow : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(item.isStarred ? "取消收藏" : "收藏")

                    Button(action: onCopy) {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("复制译文")

                    Button(action: onOpenInPanel) {
                        Image(systemName: "arrow.up.forward.app")
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("在浮窗中查看")

                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("删除")
                }
            }

            HStack(spacing: 8) {
                Text(item.providerName)
                Text("·")
                Text(item.targetLanguage.shortName)
                if item.wordCard != nil {
                    Text("·")
                    Text("含单词卡")
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()
                Text(item.createdAt, style: .relative)
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }
}
