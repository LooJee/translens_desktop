# 译境 TransLens (macOS 原生桌面版)

纯客户端、零后端架构的 macOS 14.0+ 原生翻译应用，移植并扩展自浏览器翻译扩展 [LooJee/translens](https://github.com/LooJee/translens)。采用 Swift 6 + SwiftUI + AppKit 原生构建，所有请求均从本机直连目标翻译服务商，API Key 加密保存于系统 **macOS Keychain**。

## 核心特性

- **系统级菜单栏常驻**：默认仅驻留菜单栏（`LSUIElement`），支持在设置中一键切换是否显示 Dock 图标及登录时自动启动（`SMAppService`）。
- **全场景触发方式**：
  - **快捷键划词翻译（默认 `⌥D`）**：通过 Accessibility API 读取任意应用选中文本，并在不兼容 AX 的应用（如部分 Electron/终端）中无感回退 `⌘C` 取词并自动恢复原剪贴板。
  - **鼠标划词悬浮「译」图标**：可开关的全局鼠标选词监听，支持按 Bundle ID 配置排除应用。
  - **独立输入翻译（默认 `⌥A`）**：快速唤起置顶浮窗并聚焦输入框，支持 `⌘⏎` 翻译。
  - **截屏本地 OCR 翻译（默认 `⌥S`）**：调用系统框选截屏，使用 macOS 原生 `Vision` 框架离线多语种 OCR 识别文字后直接翻译。
- **统一智能毛玻璃浮窗（`NSPanel`）**：支持拖拽、图钉置顶（Pin）、未置顶失焦自动关闭、`Esc` 关闭、顶栏一键切换引擎/目标语言/翻译风格。
- **5 类纯客户端协议 & SSE 流式输出**：
  - **Google Gemini API**：支持自定义反代、`:streamGenerateContent?alt=sse` 流式输出、词典 JSON 直出、`thinkingConfig` 自动降级缓存。
  - **OpenAI 兼容接口**：覆盖 OpenAI、DeepSeek、OpenRouter、本地 Ollama、豆包 Ark、智谱 GLM、通义 Qwen、Groq 等；支持 SSE 流式输出、分平台关闭深度思考参数自动探测与缓存、流式过滤 `<think>`/`<thought>`/`<thinking>`/`<reasoning>` 思考标签。
  - **Google 翻译（免密钥直连）**、**DeepL API（Free / Pro）**、**自定义 HTTP 接口**。
  - 支持 Gemini 与 OpenAI 兼容平台自动拉取可用模型列表及直连测试。
- **省 Token 单词词典详情卡 & 真人发音**：
  - 检测到单个单词时自动展示词性、IPA 音标、释义、词源、同义词/反义词（支持点击芯片直接跳转查词）及双语例句。
  - 严格按设置页勾选字段构造 Prompt，未勾选字段不请求模型。非大模型引擎自动回退免费词典 API 补全。
  - 支持美式/英式真人发音，失败时无缝回退 macOS 系统自然语音。
- **智能互译与本机数据管理**：
  - 中英/双语智能互译（源文本已属主目标语时自动切换至副目标语）。
  - 本机 SHA-256 联合哈希 LRU 缓存（上限 1500 条 / 7 天 TTL）。
  - 本机真实 Token 用量统计看板（今日 / 累计 / 输入输出 / 思考 Token / 按服务商拆分）。
  - 可开关的本机翻译历史与生词收藏本。

---

## 默认全局快捷键

所有全局快捷键均可在「偏好设置 → 快捷键」中自由录制修改：

| 功能 | 默认快捷键 | 说明 |
| --- | --- | --- |
| 划词翻译 | `⌥ D` (`Option + D`) | 读取当前聚焦应用选中的文本并翻译 |
| 输入翻译 | `⌥ A` (`Option + A`) | 唤起翻译浮窗并聚焦输入框 |
| 截屏 OCR 翻译 | `⌥ S` (`Option + S`) | 框选屏幕区域进行本地离线 OCR 并翻译 |

---

## 权限说明

由于应用支持跨应用读取选中文字及截屏识别，请在系统 **隐私与安全性** 中按需授权（可在「偏好设置 → 常规」中查看实时授权状态并一键跳转）：

1. **辅助功能（Accessibility）**：用于全局划词取词与鼠标划词悬浮「译」图标。
2. **屏幕录制（Screen Recording）**：用于截屏框选并本地离线 OCR 识别文字。

---

## 本地构建与运行

### 环境要求

- macOS 14.0 (Sonoma) 及以上
- Xcode 16.0+（已在 Xcode 27.2 / Swift 6 / macOS 27.2 验证）
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）

### 一键构建 Release 包

```bash
./scripts/build.sh
```

脚本会自动执行 `xcodegen generate` 并以 `Release` 配置编译，最终产物会导出到项目根目录：

```text
dist/TransLens.app
```

可以直接运行或拖入 `/Applications`：

```bash
open dist/TransLens.app
```

### 运行单元测试

```bash
xcodebuild -project TransLens.xcodeproj -scheme TransLens -configuration Debug test
```

### 发布与 Sparkle 自动更新配置

工程已预置 [Sparkle](https://github.com/sparkle-project/Sparkle) 自动更新骨架（`Info.plist` 中的 `SUFeedURL` 默认留空，`SUEnableAutomaticChecks` 为 `false`，本地构建不会触发启动报错）。如需启用在线更新，请在 [TransLens/Resources/Info.plist](TransLens/Resources/Info.plist) 中填入：

- `SUFeedURL`：Appcast XML 地址
- `SUPublicEDKey`：Sparkle EdDSA 公钥
- `SUEnableAutomaticChecks`：`true`

---

## License

[MIT](LICENSE)
