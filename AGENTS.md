# Sesame Agent Guide

## 项目概述

Sesame 是面向 **macOS 14.0 – macOS 27**（Universal `arm64 + x86_64`）的原生菜单栏验证码自动提取与填充工具，使用 Swift 6、SwiftUI 与 AppKit 构建，引入 `Sparkle 2.10.0`（应用更新）与锁定 commit `65434c9ae04dba97cf52c1dffbe3e4e62b547c82` 的 `PermissionFlow`（原生系统设置权限引导）。

## 仓库地图

- `Package.swift`：纯逻辑库 `SesameCore`（`App/Core`）与测试目标 `SesameCoreTests`（`Tests/SesameCoreTests`）。
- `Sesame.xcodeproj/`：Xcode 77 `PBXFileSystemSynchronizedRootGroup` 工程，链接 `Sparkle 2.10.0` 与 `PermissionFlow`（commit `65434c9ae04dba97cf52c1dffbe3e4e62b547c82`）。
- `Config/`：`Release/manifest.json`、`Generated/Version.xcconfig`、`Debug.xcconfig`、`Release.xcconfig`、`DMG/settings.py`。
- `App/Core/`：纯 Swift 领域层（不依赖 UI）。
- `App/Services/`：系统服务层（`FSEvents`、Messages/Mail 监听、剪贴板/输入、权限、开机自启、Sparkle 更新、语言切换）。
- `App/UI/`：原生悬浮窗与 Alcove 风格设置窗口（含关于页）。
- `App/Resources/Localizable.xcstrings`：8 语本地化目录。
- `.github/workflows/` & `.github/scripts/`：CI、Release、Homebrew tap 与 Sparkle appcast 自动化。

## 架构硬边界

- **兼容性**：`MACOSX_DEPLOYMENT_TARGET = 14.0`，不得无 `#available` 保护调用 macOS 15+/26+ 独占 API。
- **并发与安全红线**：`App/` 下禁止 `as!`、`try!`、`@unchecked Sendable`、`nonisolated(unsafe)`。
- **Tooltip 规避**：禁止给 `NSStatusItem.button?.toolTip` 赋值，避免 AppKit 在屏幕中间遗留悬浮 Tooltip。
- **只读数据库**：`MessagesDatabaseReader` 必须以 `SQLITE_OPEN_READONLY` 打开 `chat.db`。
- **通知边界**：通知由组织级工作流统一处理，不在本仓库新增单仓 `discord-notify.yml`。

## 常用命令

```bash
python3 -m py_compile Scripts/create-dmg.py Config/DMG/settings.py
node .github/scripts/release-manifest.mjs validate
node .github/scripts/sync-version.mjs --check
node --test .github/scripts/*.test.mjs
swift test
xcodebuild build \
  -project Sesame.xcodeproj -scheme Sesame \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build/DerivedData-Release \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
git diff --check
```
