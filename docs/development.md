# 开发指南

## 环境要求

- Xcode 16+（支持 Swift 6、macOS 14.0+ 部署目标及 `arm64 + x86_64` Universal 构建）
- Node.js 20+（用于版本同步、发布清单和分发元数据脚本）
- Python 3.10+ 与 `dmgbuild==1.6.7`（仅在打包 DMG 时需要）

## 常用验证命令

```bash
# 脚本与清单校验
python3 -m py_compile Scripts/create-dmg.py Config/DMG/settings.py
node .github/scripts/release-manifest.mjs validate
node .github/scripts/sync-version.mjs --check
node --test .github/scripts/*.test.mjs

# 领域层单元测试
swift test

# 无签名 Universal Release 编译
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

## 版本与自动发布

1. `Config/Release/manifest.json` 是版本号与发布开关的唯一人工编辑入口。
2. 修改版本后运行 `node .github/scripts/sync-version.mjs` 同步 `Config/Generated/Version.xcconfig` 并一起提交。
3. 在 `CHANGELOG.md` 中添加对应的 `## [x.y.z] - YYYY-MM-DD` 章节。
4. `release: true` 且 `main` 分支 CI 成功后，`Release` 工作流会自动导入证书、构建签名 Universal DMG、创建 Release，并触发 `Publish Distribution Metadata` 更新 `slippinstudio/homebrew-tap` 的 Cask 与 Sparkle `appcast.xml`。

## 必需的 GitHub Secrets / Variables

| 名称 | 类型 | 来源 / 用途 |
|---|---|---|
| `CERTIFICATES_P12` | Secret | 1Password `🗃️ 开发` / `Apple 代码签名证书` |
| `CERTIFICATES_PASSWORD` | Secret | 1Password `🗃️ 开发` / `Apple 代码签名证书` |
| `SPARKLE_ED_PRIVATE_KEY` | Secret | 1Password `🗃️ 开发` / `Sparkle · Sesame` |
| `SPARKLE_PUBLIC_KEY` | Variable | 1Password `🗃️ 开发` / `Sparkle · Sesame`（公钥） |
| `HOMEBREW_TAP_DEPLOY_KEY` | Secret | 具有 `slippinstudio/homebrew-tap` 写权限的 Deploy Key |

> 通知由组织级统一工作流处理，本仓库不再单独维护 `discord-notify.yml`。
