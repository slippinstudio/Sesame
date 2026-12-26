# Sesame 规范对齐状态

| 编号 | 规范项 | 当前状态 | 说明 |
|---|---|---|---|
| 1 | 机器人通知 | 按组织级策略跳过 | 用户已合并到组织级统一通知，本仓不维护单仓 `discord-notify.yml` |
| 2 | 拖放式 DMG | 已配置 | `Config/DMG/settings.py` + `Scripts/create-dmg.py`（`dmgbuild==1.6.7`） |
| 3 | 八语 README | 已完成 | `README.md` + 7 份 `docs/README.*.md` |
| 4 | 签名与证书 | 已接入 Secrets | 已从 1Password `Apple 代码签名证书` 同步 `CERTIFICATES_P12` 与 `CERTIFICATES_PASSWORD` 到 `slippinstudio/Sesame` |
| 5 | Homebrew 安装 | 已接入 Deploy Key | 已从 1Password `Slippin Studio · 组织密钥与自动化` 同步 `HOMEBREW_TAP_DEPLOY_KEY`，待首次公开发布验证 |
| 6 | Sparkle 2.10.0 | 已接入密钥与代码 | 已生成并备份 `Sparkle · Sesame` 至 1Password，已同步 `SPARKLE_ED_PRIVATE_KEY` 与 `SPARKLE_PUBLIC_KEY`（Debug/本地构建默认关闭） |
| 7 | Icon Composer | 已完成 | `Sesame.icon` 已接入 Xcode App target，`docs/images/readme/app-icon.png` 已接入 8 语 README |
| 8 | 开发产物清理 | 已记录 | 见 `docs/development-cleanup.md` |
| 9 | Git 排除 | 通过 | `.gitignore` 已忽略构建与临时文件 |
| 10 | AGENTS.md 与文档 | 通过 | 已建立权威文档导航 |
| 11 | 八语 Localizable | 已完成 | `App/Resources/Localizable.xcstrings`（70 keys × 8 languages） |
| 12 | 关于页 | 已完成 | Alcove 风格独立设置窗口的 About 标签页，集成统一 updater |
| 13 | 版本与打包开关 | 已完成 | `Config/Release/manifest.json` + `sync-version.mjs` + `CHANGELOG.md` |
| 14 | 运行文件存放 | 通过 | 使用系统 API 定位 Application Support 与 Library/Logs |
