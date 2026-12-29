# Changelog

All notable changes to Sesame are documented in this file.

## [Unreleased]

## [0.1.0] - 2026-12-29

### Changed
- Migrated permission guidance and first-run onboarding to `GrantKit 1.0.4` and `OnboardKit 1.0.3`.
- Aligned macOS 27.3+ Accessibility checks with `GrantKit`'s all-applications scope across `PermissionManager` and `FloatingCodePanelController`, and aligned Full Disk Access detection with system `TCC.db`.
- Updated the 8-language onboarding permissions copy to version-neutral System Settings wording and hid update preference controls when the updater is not configured.

### Removed
- Removed unused legacy System Settings redirect methods from `PermissionManager`.

## [0.1.0-beta.2] - 2026-12-27

### Changed
- Unified the settings window (`Sesame Settings` title, `420pt` width with adaptive content height and cross-screen bounds clamping, `18pt` toolbar icons, `.mini` switches including onboarding, and native rounded-rectangle buttons).
- Replaced the automatic update toggles with a check frequency dropdown (On Launch, Daily, Weekly, Monthly, Never; default Weekly) and a separate Automatically Install Updates switch (default off) with bidirectional Sparkle sync and post-onboarding launch checks.
- Unified the About page layout (`112×112` icon, `30pt` title, version badge, native check-for-updates button, and bottom-anchored dynamic `2024-<year>` copyright).

### Fixed
- Restart the Messages watcher immediately when Full Disk Access is granted and add a WAL stat watchdog.

## [0.1.0-beta.1] - 2026-12-27

### Added
- Native Swift 6 menu-bar application targeting macOS 14.0 through macOS 27 (Universal `arm64` + `x86_64`).
- Event-driven `FSEvents` monitoring for Messages (`chat.db`, `chat.db-wal`, `chat.db-shm`) and Apple Mail (with custom mail folder support and directory rescanning).
- In-process read-only SQLite3 reader with `attributedBody` decoding (`streamtyped` and keyed archive).
- Improved verification code extraction masking URLs, emails, dates, phone numbers, and long numeric IDs before keyword distance matching, plus bounded multipart email parsing.
- Safari-style native popover floating panel (`NSVisualEffectView` `.popover` material with dynamic caret edge) supporting multiple displays and fullscreen Spaces.
- Compact Alcove-style settings window with 6 tabs: General (launch at login, language, automatic updates), Automation (sources, copy/paste/direct-input/restore/enter, floating panel), Rules (inline keyword editor, multiline regex editor, filters, live tester), Permissions (PermissionFlow guided onboarding), History, and About.
- Eight-language localization (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `de`, `fr`, `es`).
- Sparkle 2.10.0 signed auto-updater integration with `beta`/`alpha`/`stable` channel support.
- Automated CI, code-signed Release, DMG (`dmgbuild`), and Homebrew tap / appcast workflows.

### Security
- Skips concealed, transient, and auto-generated clipboard items when snapshotting so passwords and OTP codes are never restored without privacy markers.
- Avoids setting `NSStatusItem.button?.toolTip` so macOS never leaves an orphaned floating tooltip near the center of the screen.
