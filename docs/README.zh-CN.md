<div align="center">
  <img src="images/readme/app-icon.png" width="160" height="160" alt="Sesame app icon">
  <h1>Sesame</h1>
  <p>原生 macOS 菜单栏工具，自动从「信息」与「邮件」识别验证码并安静地完成复制或填入。</p>
  <p>
    <a href="../README.md">English</a> ·
    <strong>简体中文</strong> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.es.md">Español</a>
  </p>
</div>

Sesame 安静运行在菜单栏中，使用低功耗 macOS `FSEvents` 监听新短信与 Apple Mail `.emlx` 邮件，并完全在本地提取验证码。它主要补齐系统自带验证码填充未覆盖的场景，例如第三方浏览器、Electron 应用、终端与远程桌面。

## 主要功能

- **低功耗原生监听**：基于 CoreServices `FSEvents` 监听 `~/Library/Messages`（`chat.db`、`chat.db-wal`、`chat.db-shm`）与 Apple Mail，配合进程内只读 SQLite3，无轮询开销，也不再频繁拉起 `sqlite3` 子进程。
- **兼容新版系统短信格式**：优先读取 `message.text`，在现代 macOS 中 `text` 为空时自动解码 `attributedBody`（支持 `streamtyped` 与 keyed archive）。
- **抗干扰提取算法**：在匹配前屏蔽 URL、邮箱、日期、时间戳、手机号与长数字 ID，再基于关键词首尾距离选取候选验证码。
- **完整邮件解析**：支持 `.emlx` 帧头、`multipart`、`quoted-printable`、`base64`、MIME 标题解码与纯 HTML 邮件兜底，并支持自定义邮件目录。
- **非激活原生悬浮窗**：采用 AppKit `NSPanel`，跟随当前活跃屏幕弹出并支持全屏 Space，不抢输入框焦点。
- **灵活自动化策略**：支持自动复制、自动粘贴、直接模拟 Unicode 输入、剪贴板快照恢复、自动回车、发件人黑白名单及忽略前台应用 Bundle ID。
- **精简菜单栏与独立设置页**：菜单栏采用 `checkmark.message` SF 符号且不设置 `toolTip`（避免系统在屏幕中间残留悬浮框）；设置窗口提供通用、规则（含实时测试器）、权限、记录与关于五个标签页。
- **八种界面语言**：支持英文、简体中文、繁体中文、日语、韩语、德语、法语、西班牙语，默认跟随系统语言顺序，也可在应用内单独切换。
- **更新能力就绪**：已接入 Sparkle 2.10.0（保留 `SURequireSignedFeed` 与 `SUVerifyUpdateBeforeExtraction` 校验；Debug 与未配置密钥的构建默认关闭）。

## 工作原理

```text
信息 (chat.db-wal) / Apple Mail (.emlx)
                │
                ▼
     CoreServices FSEvents（防抖）
                │
                ▼
   只读 SQLite3 / MIME 与 HTML 解析器
                │
                ▼
  VerificationCodeParser（干扰屏蔽 + 距离评分）
                │
                ▼
   剪贴板 / CGEvent 输入 / 非激活 NSPanel
```

所有解析与自动化均在本机完成，短信与邮件内容不会上传到任何外部服务。

## 系统要求与权限

| 项目 | 说明 |
|---|---|
| macOS | macOS 14.0 (Sonoma) – macOS 27 |
| 架构 | Universal (`arm64` + `x86_64`) |
| 应用形态 | 菜单栏应用（无 Dock 图标） |
| 完全磁盘访问权限 | **必需** — 用于只读读取 `~/Library/Messages/chat.db` 与 Apple Mail |
| 辅助功能权限 | **按需** — 仅在自动粘贴、直接模拟输入、自动回车或点击悬浮窗填入时需要 |

> [!IMPORTANT]
> 升级到新版 macOS 大版本（如 macOS 26 / 27）或应用签名发生变化后，如果读取短信出现授权错误，请在**系统设置 → 隐私与安全性 → 完全磁盘访问权限**中移除并重新添加 Sesame。

> [!TIP]
> 如果你隐藏了菜单栏图标，只需从访达或聚焦搜索重新打开 Sesame，即可自动恢复图标并打开设置窗口。

## 安装说明

> [!NOTE]
> Sesame 尚未发布首个公开版本。完成签名证书与 Sparkle Ed25519 密钥配置后，将开放签名 Universal DMG 下载与 Homebrew Cask（`slippinstudio/tap`）。

## 从源码构建与测试

```bash
git clone https://github.com/slippinstudio/Sesame.git
cd Sesame

# 运行核心层单元测试（Swift Testing）
swift test

# Debug 构建
xcodebuild -project Sesame.xcodeproj -scheme Sesame -configuration Debug build

# 无签名 Universal Release 构建（arm64 + x86_64）
xcodebuild build \
  -project Sesame.xcodeproj \
  -scheme Sesame \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath build/DerivedData-Release \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
```

## 文档

| 文档 | 说明 |
|---|---|
| [开发指南](development.md) | 构建、测试、CI、发布流程及 Sparkle / 签名配置 |
| [开发产物清理规则](development-cleanup.md) | 安全清理范围与边界 |
| [规范对齐状态](setup-status.md) | 对照 macOS 应用工程规范的完成情况 |
| [AGENTS.md](../AGENTS.md) | 仓库地图与工程边界 |
