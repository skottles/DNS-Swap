# Changelog

All notable changes to DNS Swap are documented in this file.

## [1.0.151](https://github.com/skottles/DNS-Swap/releases/tag/v1.0.151) — 2026-12-29

**Full localization is here.** DNS Swap now speaks **11 languages**, and every
user-facing string is translated.

### Added

- **11 languages:** English, Spanish, Portuguese (Brazil), French, German,
  Polish, Swedish, Japanese, Korean, Simplified Chinese, and Russian. The app
  follows your Mac's preferred language — change it under **System Settings →
  General → Language & Region**, then relaunch DNS Swap.
- **Localization tooling:** `tools/check-localization.py` validates that every
  language has every key, format specifiers match, and all keys referenced in
  the app exist. `build.sh` now auto-detects any `.lproj` folder, so adding a
  language is just a new folder + a strings file.

### Fixed

- **Manage DNS Entries** pane no longer shows raw translation keys in the
  sidebar and header (a key-derivation bug that slipped through localization).
- Corrected inaccurate claims about update checks and Gatekeeper behavior in
  the README.

### Changed

- README reorganized (Languages moved up); onboarding documentation updated to
  reflect the real screenshots and copy; onboarding step screenshots added.
- Added a Buy Me a Coffee button, CHANGELOG, and funding links.

## [1.0.145](https://github.com/skottles/DNS-Swap/releases/tag/v1.0.145) — 2026-12-27

Initial official release.

- Menu bar app for switching DNS endpoints on macOS.
- Built-in profiles: DHCP Default, Quad9, Google, Cloudflare, AdGuard, OpenDNS, DNS4EU, NextDNS (IPv4 only).
- Custom DNS profiles with primary + secondary servers, including reorder, edit, and remove.
- Settings: General (Start at login, Updates, Reset onboarding), Manage DNS Entries, About.
- Onboarding flow.
- Sparkle update checks.
- Clear DNS cache and Open macOS Network Settings.