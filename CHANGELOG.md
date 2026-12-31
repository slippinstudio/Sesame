# Changelog

All notable changes to Sesame are documented in this file.

## [Unreleased]

## [0.1.2] - 2026-12-31

### Changed
- Upgraded `OnboardKit` from `1.0.3` to `1.0.5` (pinned to exact version `1.0.5`) and migrated permission row icons to the `.system(...)` API.

### Fixed
- Bundled `GrantKit-LICENSE.txt`, `GrantKit-NOTICE.txt`, and `OnboardKit-LICENSE.txt` into `Contents/Resources/` and added byte-for-byte license checks to the release workflow.

## [0.1.1] - 2026-12-30

### Changed
- Upgraded floating panel positioning to a 4-tier anchor strategy (exact caret bounds including WebKit `AXSelectedTextMarkerRange`, compact input field bounds, mouse location fallback, and top-right fallback) with dynamic arrow edge and leading offset alignment.
- Added smart focus following that tracks application/input changes and display visible-frame updates while pausing on hover or manual drag, and stops following into apps listed in `ignoredBundleIDs`.
- Moved AX focus probing off the main actor onto a dedicated cancellable serial queue with a `0.15s` messaging timeout, unified initial auto-input eligibility and floating anchor lookup into a single async probe, and added lazy Chromium/Electron accessibility activation with a brief post-activation retry.

### Fixed
- Tightened editable element detection to reject non-text controls and read-only fields while properly recognizing `AXSecureTextField` via `kAXSubroleAttribute`.
- Validated caret bounds against the screen visible frame and owning field bounds to reject degenerate zero-origin or off-viewport carets and allow L2 fallback.
- Enforced target PID consistency and re-checked frontmost/ignored app state and live auto-input config before sending paste, direct keystrokes, or Return; suppressed `autoEnter` when direct input terminates early.
- Fixed stale follow-probe cancellation/in-flight races, double-rendered arrow flips when resizing from `.none`, refreshed popover shadows on arrow changes, and decoupled test preview dispatch from real code events.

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
