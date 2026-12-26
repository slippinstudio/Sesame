<div align="center">
  <img src="docs/images/readme/app-icon.png" width="160" height="160" alt="Sesame app icon">
  <h1>Sesame</h1>
  <p>A native macOS menu-bar app that detects verification codes from Messages and Apple Mail and fills them without getting in your way.</p>
  <p>
    <strong>English</strong> ·
    <a href="docs/README.zh-CN.md">简体中文</a> ·
    <a href="docs/README.zh-TW.md">繁體中文</a> ·
    <a href="docs/README.ja.md">日本語</a> ·
    <a href="docs/README.ko.md">한국어</a> ·
    <a href="docs/README.de.md">Deutsch</a> ·
    <a href="docs/README.fr.md">Français</a> ·
    <a href="docs/README.es.md">Español</a>
  </p>
</div>

Sesame runs quietly in your menu bar, watches incoming SMS/iMessage updates and Apple Mail `.emlx` files with low-power macOS `FSEvents`, and extracts verification codes completely on-device. It fills the gap where system autofill falls short—such as third-party browsers, Electron apps, terminals, and remote desktops.

## Features

- **Low-power native monitoring**: Uses CoreServices `FSEvents` on `~/Library/Messages` (`chat.db`, `chat.db-wal`, `chat.db-shm`) and Apple Mail with an in-process read-only SQLite3 reader. No polling loops and no spawned `sqlite3` subprocesses.
- **Modern macOS message decoding**: Reads `message.text` and falls back to decoding `attributedBody` (`streamtyped` and keyed archive) when newer macOS versions leave `text` empty.
- **Noise-resistant extraction**: Masks URLs, email addresses, dates, timestamps, phone numbers, and long numeric IDs before selecting the candidate closest to matching keywords.
- **Complete Apple Mail parsing**: Handles `.emlx` framing, multipart messages, `quoted-printable`, `base64`, MIME-encoded headers, and HTML-only fallback. Supports selecting a custom mail directory.
- **Non-activating floating panel**: Uses a native AppKit `NSPanel` that follows your active display and works across fullscreen Spaces without stealing input focus.
- **Flexible automation**: Supports auto-copy, auto-paste, direct Unicode keystroke input, optional clipboard restoration, auto-return, sender allowlist/blocklist, and ignored app Bundle IDs.
- **Clean menu bar & Settings window**: Uses the `checkmark.message` SF Symbol with no `toolTip` (avoiding macOS orphaned floating tooltip panels). Preferences live in a five-tab window: General, Rules (with a live extraction tester), Permissions, History, and About.
- **Eight languages**: Supports English, Simplified Chinese, Traditional Chinese, Japanese, Korean, German, French, and Spanish, following macOS language order by default or overridden per app.
- **Update-ready architecture**: Wired with Sparkle 2.10.0 (`SURequireSignedFeed` and `SUVerifyUpdateBeforeExtraction` enabled; updater stays disabled in Debug and unprovisioned builds).

## How It Works

```text
Messages (chat.db-wal) / Apple Mail (.emlx)
                │
                ▼
     CoreServices FSEvents (debounced)
                │
                ▼
  Read-only SQLite3 / MIME & HTML Parser
                │
                ▼
  VerificationCodeParser (noise mask + distance)
                │
                ▼
  Clipboard / CGEvent Input / Floating NSPanel
```

All parsing and automation happen locally on your Mac. Message and email contents are never uploaded anywhere.

## Requirements & Permissions

| Item | Details |
|---|---|
| macOS | macOS 14.0 (Sonoma) through macOS 27 |
| Architecture | Universal (`arm64` + `x86_64`) |
| App type | Menu-bar utility (no Dock icon) |
| Full Disk Access | **Required** — read-only access to `~/Library/Messages/chat.db` and Apple Mail |
| Accessibility | **Optional** — only required for auto-paste, direct keystroke input, auto-return, or click-to-fill |

> [!IMPORTANT]
> After upgrading to a newer major macOS release (such as macOS 26 or 27) or changing the app's code signature, remove and re-add Sesame under **System Settings → Privacy & Security → Full Disk Access** if message reading fails with an authorization error.

> [!TIP]
> If you hide the menu bar icon from the menu or Settings, reopen Sesame from Finder or Spotlight to restore the icon and open Settings.

## Installation

> [!NOTE]
> Sesame has not published a public release yet. Signed Universal DMG downloads and the Homebrew Cask (`slippinstudio/tap`) will be enabled after signing certificates and Sparkle Ed25519 keys are configured.

## Build & Test from Source

```bash
git clone https://github.com/slippinstudio/Sesame.git
cd Sesame

# Run core unit tests (Swift Testing)
swift test

# Build Debug app
xcodebuild -project Sesame.xcodeproj -scheme Sesame -configuration Debug build

# Build unsigned Universal Release app (arm64 + x86_64)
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

## Documentation

| Document | Description |
|---|---|
| [Development](docs/development.md) | Build, testing, CI, release workflow, and Sparkle/signing configuration |
| [Development cleanup](docs/development-cleanup.md) | Safe cleanup scope and boundaries |
| [Setup status](docs/setup-status.md) | Alignment status against macOS app standards |
| [AGENTS.md](AGENTS.md) | Repository map and engineering boundaries |
