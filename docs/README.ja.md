<div align="center">
  <img src="images/readme/app-icon.png" width="160" height="160" alt="Sesame app icon">
  <h1>Sesame</h1>
  <p>メッセージと Apple Mail から確認コードを自動検出し、作業を妨げずにコピーまたは入力するネイティブ macOS メニューバーアプリ。</p>
  <p>
    <a href="../README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <strong>日本語</strong> ·
    <a href="README.ko.md">한국어</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.es.md">Español</a>
  </p>
</div>

Sesame はメニューバーに常駐し、省電力な macOS `FSEvents` でメッセージと Apple Mail の `.emlx` ファイルを監視して、確認コードを完全にローカルで抽出します。サードパーティ製ブラウザ、Electron アプリ、ターミナル、リモートデスクトップなど、標準の自動入力が届かない場面を補完します。

## 主な機能

- **省電力ネイティブ監視**：CoreServices `FSEvents` で `~/Library/Messages`（`chat.db`、`chat.db-wal`、`chat.db-shm`）と Apple Mail を監視し、プロセス内の読み取り専用 SQLite3 を使用します。
- **新しい macOS 形式に対応**：`message.text` を優先し、空の場合は `attributedBody`（`streamtyped` および keyed archive）をデコードします。
- **誤検出を抑える抽出ロジック**：URL、メールアドレス、日付、時刻、電話番号、長い数字 ID を除外したうえで、キーワードとの距離から候補を選定します。
- **Apple Mail 完全対応**：`.emlx`、multipart、`quoted-printable`、`base64`、MIME ヘッダー、HTML のみのメールを解析でき、カスタムメールフォルダも指定可能です。
- **非アクティブフローティングウィンドウ**：AppKit `NSPanel` によりフォーカスを奪わず、マルチディスプレイやフルスクリーン Space に対応します。
- **柔軟な自動化**：自動コピー、自動ペースト、直接 Unicode キー入力、クリップボード復元、自動 Return、送信者許可/拒否リスト、無視アプリ Bundle ID をサポートします。
- **整理されたメニューバーと設定画面**：`checkmark.message` SF シンボルを採用し、`toolTip` を設定しないことで画面中央に残るツールチップ問題を回避。設定画面は一般・ルール（ライブテスト付き）・権限・履歴・情報の 5 タブ構成です。
- **8 言語対応**：英語、簡体字中国語、繁体字中国語、日本語、韓国語、ドイツ語、フランス語、スペイン語に対応。
- **アップデート対応設計**：Sparkle 2.10.0 を組み込み済み（署名検証を強制し、Debug および未設定ビルドでは無効）。

## 仕組み

```text
メッセージ (chat.db-wal) / Apple Mail (.emlx)
                │
                ▼
     CoreServices FSEvents（デバウンス）
                │
                ▼
  読み取り専用 SQLite3 / MIME・HTML パーサー
                │
                ▼
  VerificationCodeParser（ノイズ除外 + 距離評価）
                │
                ▼
   クリップボード / CGEvent 入力 / NSPanel
```

すべての解析と自動化はローカルで完結し、本文データが外部に送信されることはありません。

## 動作環境と権限

| 項目 | 詳細 |
|---|---|
| macOS | macOS 14.0 (Sonoma) – macOS 27 |
| アーキテクチャ | Universal (`arm64` + `x86_64`) |
| アプリ形式 | メニューバー常駐（Dock アイコンなし） |
| フルディスクアクセス | **必須** — `~/Library/Messages/chat.db` と Apple Mail の読み取りに使用 |
| アクセシビリティ | **任意** — 自動ペースト、直接入力、自動 Return、クリック入力時のみ必要 |

> [!IMPORTANT]
> macOS 26 / 27 へのメジャーアップデートや署名の変更後に読み取りエラーが発生する場合は、**システム設定 → プライバシーとセキュリティ → フルディスクアクセス**から Sesame を一度削除して再追加してください。

> [!TIP]
> メニューバーアイコンを非表示にした場合は、Finder または Spotlight から Sesame を再起動するとアイコンが復元され、設定画面が開きます。

## インストール

> [!NOTE]
> 公開リリースはまだありません。署名証明書と Sparkle Ed25519 キーの設定後、署名済み Universal DMG と Homebrew Cask（`slippinstudio/tap`）を提供します。

## ソースからビルド・テスト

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

## ドキュメント

| ドキュメント | 内容 |
|---|---|
| [開発ガイド](development.md) | ビルド、テスト、CI、リリースおよび Sparkle 設定 |
| [開発成果物クリーンアップ](development-cleanup.md) | 安全なクリーンアップ範囲と境界 |
| [セットアップ状況](setup-status.md) | macOS アプリ規約との整合状況 |
| [AGENTS.md](../AGENTS.md) | リポジトリ構成と設計境界 |
