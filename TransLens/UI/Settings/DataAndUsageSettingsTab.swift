import SwiftUI

struct DataAndUsageSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @State private var noticeMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Local Cache
                GroupBox("本地翻译缓存") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(
                            "启用本地翻译缓存（SHA-256 联合哈希隔离，上限 1500 条 / 7 天 LRU 自动淘汰）",
                            isOn: Binding(
                                get: { coordinator.settingsStore.settings.enableCache },
                                set: { coordinator.settingsStore.settings.enableCache = $0 }
                            )
                        )

                        HStack {
                            Text("当前已缓存 \(coordinator.cacheCount) 条")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("清空翻译缓存") {
                                Task {
                                    await coordinator.clearCache()
                                    noticeMessage = "已清空本机翻译缓存"
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(6)
                }

                // History
                GroupBox("翻译历史与生词本") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(
                            "自动保存本机翻译历史（关闭后不写入明文查询记录）",
                            isOn: Binding(
                                get: { coordinator.settingsStore.settings.enableHistory },
                                set: { coordinator.settingsStore.settings.enableHistory = $0 }
                            )
                        )

                        HStack {
                            let total = coordinator.historyStore.items.count
                            let starred = coordinator.historyStore.items.filter(\.isStarred).count
                            Text("当前历史 \(total) 条（含收藏生词 \(starred) 条）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("清空非收藏历史") {
                                coordinator.historyStore.clearUnstarred()
                                noticeMessage = "已清空非收藏历史记录"
                            }
                            .controlSize(.small)

                            Button("清空全部历史", role: .destructive) {
                                coordinator.historyStore.clearAll()
                                noticeMessage = "已清空全部历史与生词收藏"
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(6)
                }

                // Token Usage Dashboard
                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Token 用量统计（本机真实统计）")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text("仅统计非缓存的真实大模型接口调用，自动汇总输入 / 输出 / 思考 Token。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("清零 Token 统计") {
                                Task {
                                    await coordinator.clearTokenUsage()
                                    noticeMessage = "已清零本机 Token 用量统计"
                                }
                            }
                            .controlSize(.small)
                        }

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            statCard(title: "今日总计", value: formatTok(coordinator.tokenStats.today.totalTokens))
                            statCard(title: "累计总计", value: formatTok(coordinator.tokenStats.total.totalTokens))
                            statCard(
                                title: "累计入 / 出",
                                value: "\(formatTok(coordinator.tokenStats.total.inputTokens)) / \(formatTok(coordinator.tokenStats.total.outputTokens))",
                                compact: true
                            )
                            statCard(
                                title: "思考 / 请求数",
                                value: "\(formatTok(coordinator.tokenStats.total.thinkingTokens)) · \(coordinator.tokenStats.total.requests) 次",
                                compact: true
                            )
                        }

                        let entries = coordinator.tokenStats.byProvider.values.sorted { $0.bucket.totalTokens > $1.bucket.totalTokens }
                        if !entries.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                                    if idx > 0 { Divider() }
                                    HStack {
                                        Text(entry.name)
                                            .font(.system(size: 12, weight: .medium))
                                        Spacer()
                                        let thinkPart = entry.bucket.thinkingTokens > 0
                                            ? " · 思 \(formatTok(entry.bucket.thinkingTokens))"
                                            : ""
                                        Text("入 \(formatTok(entry.bucket.inputTokens)) · 出 \(formatTok(entry.bucket.outputTokens))\(thinkPart) · 合计 \(formatTok(entry.bucket.totalTokens))")
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                }
                            }
                            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.secondary.opacity(0.15), lineWidth: 1)
                            )
                        }
                    }
                    .padding(6)
                }

                if let noticeMessage {
                    Text(noticeMessage)
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            .padding(18)
        }
        .onAppear {
            Task {
                await coordinator.refreshStats()
            }
        }
    }

    private func statCard(title: String, value: String, compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: compact ? 12 : 16, weight: .bold, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.secondary.opacity(0.15), lineWidth: 1)
        )
    }

    private func formatTok(_ n: Int) -> String {
        if n >= 1_000_000 {
            return String(format: "%.2fM", Double(n) / 1_000_000.0)
        }
        if n >= 10_000 {
            return String(format: "%.1fK", Double(n) / 1_000.0)
        }
        return NumberFormatter.localizedString(from: NSNumber(value: n), number: .decimal)
    }
}
