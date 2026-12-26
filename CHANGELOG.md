# Changelog

All notable changes to Sesame are documented in this file.

## [Unreleased]

### Added
- Native Swift 6 menu-bar application targeting macOS 14.0 through macOS 27 (Universal `arm64` + `x86_64`).
- Event-driven `FSEvents` monitoring for Messages (`chat.db`, `chat.db-wal`, `chat.db-shm`) and Apple Mail (with custom mail folder support).
- In-process read-only SQLite reader with `attributedBody` decoding (`streamtyped` and keyed archive).
- Improved verification code extraction masking URLs, emails, dates, phone numbers, and long numeric IDs before keyword distance matching.
- Non-activating native `NSPanel` floating window supporting multiple displays and fullscreen Spaces.
- Alcove-style settings window with General, Rules (including live tester and allowlist/blocklist), Permissions, History, and About tabs.
- Eight-language localization (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `de`, `fr`, `es`).
- Sparkle 2.10.0 updater wiring (disabled by default until Ed25519 keys are provisioned).
- Automated CI, Release, DMG (`dmgbuild`), and Homebrew tap / appcast workflows.

### Fixed
- Avoided setting `NSStatusItem.button?.toolTip` so macOS never leaves an orphaned floating tooltip near the center of the screen.
