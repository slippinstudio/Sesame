<div align="center">
  <img src="images/readme/app-icon.png" width="160" height="160" alt="Sesame app icon">
  <h1>Sesame</h1>
  <p>原生 macOS 選單列工具，自動從「訊息」與「郵件」辨識驗證碼並安靜完成複製或填入。</p>
  <p>
    <a href="../README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <strong>繁體中文</strong> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.es.md">Español</a>
  </p>
</div>

Sesame 安靜執行於選單列中，使用低功耗 macOS `FSEvents` 監聽新簡訊與 Apple Mail `.emlx` 郵件，並完全於本機擷取驗證碼。它專門補強系統內建自動填寫未涵蓋的情境，例如第三方瀏覽器、Electron 應用程式、終端機與遠端桌面。

## 主要功能

- **低功耗原生監聽**：透過 CoreServices `FSEvents` 監聽 `~/Library/Messages`（`chat.db`、`chat.db-wal`、`chat.db-shm`）與 Apple Mail，搭配行程內唯讀 SQLite3，無輪詢負擔。
- **支援新版系統訊息格式**：優先讀取 `message.text`，若新版 macOS 中 `text` 為空則自動解碼 `attributedBody`（支援 `streamtyped` 與 keyed archive）。
- **抗干擾擷取演算法**：先遮蔽 URL、電子郵件、日期、時間戳、手機號碼與長數字 ID，再依關鍵字邊界距離選擇最適候選碼。
- **完整郵件解析**：支援 `.emlx`、`multipart`、`quoted-printable`、`base64`、MIME 標頭解碼與純 HTML 郵件，並可自訂郵件資料夾。
- **非啟用原生懸浮視窗**：以 AppKit `NSPanel` 跟隨目前螢幕顯示並支援全螢幕 Space，不搶輸入焦點。
- **彈性自動化**：支援自動複製、自動貼上、直接模擬輸入、剪貼簿還原、自動 Enter、寄件者黑白名單與忽略前景 App Bundle ID。
- **精簡選單列與設定視窗**：採用 `checkmark.message` SF Symbol 且不設定 `toolTip`，避免系統殘留提示框；設定視窗包含一般、規則（含即時測試）、權限、紀錄與關於五個分頁。
- **八種語言**：支援英文、簡體中文、繁體中文、日文、韓文、德文、法文與西班牙文，預設跟隨系統語言順序。
- **更新架構就緒**：已整合 Sparkle 2.10.0（強制簽章與驗證；Debug 與未配置金鑰的建置預設停用）。

## 運作方式

```text
訊息 (chat.db-wal) / Apple Mail (.emlx)
                │
                ▼
     CoreServices FSEvents（防抖）
                │
                ▼
   唯讀 SQLite3 / MIME 與 HTML 解析器
                │
                ▼
  VerificationCodeParser（干擾遮蔽 + 距離評分）
                │
                ▼
   剪貼簿 / CGEvent 輸入 / 非啟用 NSPanel
```

所有解析與自動化皆於本機執行，訊息與郵件內容絕不會上傳。

## 系統需求與權限

| 項目 | 說明 |
|---|---|
| macOS | macOS 14.0 (Sonoma) – macOS 27 |
| 架構 | Universal (`arm64` + `x86_64`) |
| 應用程式形態 | 選單列工具（無 Dock 圖示） |
| 完整磁碟取用權 | **必要** — 用於唯讀存取 `~/Library/Messages/chat.db` 與 Apple Mail |
| 輔助使用權限 | **選用** — 僅於自動貼上、直接輸入、自動 Enter 或點擊填入時需要 |

> [!IMPORTANT]
> 升級至新版 macOS（如 macOS 26 / 27）或簽章變更後，若讀取訊息發生授權錯誤，請於**系統設定 → 隱私權與安全性 → 完整磁碟取用權**移除並重新加入 Sesame。

> [!TIP]
> 若隱藏了選單列圖示，從 Finder 或 Spotlight 重新開啟 Sesame 即可自動恢復圖示並開啟設定視窗。

## 安裝說明

> [!NOTE]
> Sesame 尚未發布公開版本。完成簽章憑證與 Sparkle Ed25519 金鑰設定後，將開放簽章 Universal DMG 與 Homebrew Cask（`slippinstudio/tap`）。

## 從原始碼建置與測試

```bash
git clone https://github.com/slippinstudio/Sesame.git
cd Sesame

swift test
xcodebuild -project Sesame.xcodeproj -scheme Sesame -configuration Debug build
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

## 文件

| 文件 | 說明 |
|---|---|
| [開發指南](development.md) | 建置、測試、CI、發布流程與 Sparkle 設定 |
| [開發產物清理規則](development-cleanup.md) | 安全清理範圍與邊界 |
| [規範對齊狀態](setup-status.md) | macOS 應用程式工程規範對齊進度 |
| [AGENTS.md](../AGENTS.md) | 儲存庫導覽與工程邊界 |
