import AppKit
import SwiftUI

struct AboutSettingsTab: View {
    @Bindable var updater: UpdaterController

    private var versionString: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "版本 \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .cornerRadius(16)

            VStack(spacing: 4) {
                Text("译境 TransLens")
                    .font(.title2.bold())
                Text(versionString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("100% 纯客户端零后端 macOS 原生翻译应用\n支持全局划词、截屏本地 Vision OCR、多引擎流式直连、省 Token 单词详情卡，密钥加密保存在本机 macOS Keychain。")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)

            Divider()
                .frame(maxWidth: 380)

            VStack(spacing: 10) {
                if updater.isConfigured {
                    Toggle("自动检查应用更新", isOn: Binding(
                        get: { updater.automaticallyChecksForUpdates },
                        set: { updater.automaticallyChecksForUpdates = $0 }
                    ))
                    .frame(maxWidth: 260)
                } else {
                    Text("已预置 Sparkle 自动更新框架（Info.plist 中的 SUFeedURL 留空，当前为本地构建模式）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button("检查更新…") {
                    updater.checkForUpdates()
                }
                .buttonStyle(.borderedProminent)

                if let msg = updater.lastStatusMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
