# Changelog

All notable changes to DNS Swap are documented in this file.

## [Unreleased]

- Added English and Spanish localization. All user-facing UI strings (menu,
  Settings panes, onboarding, errors) are now translated; switch languages in
  System Settings → General → Language & Region and relaunch the app.
  Built-in profile names are intentionally not localized (they are brand
  names and must match their macOS Network Location names exactly).
- Added nine more languages: Portuguese (Brazil), French, German, Polish,
  Swedish, Japanese, Korean, Simplified Chinese, and Russian.
- Added `tools/check-localization.py`, which validates that every language
  file has every key, format specifiers match, and all keys referenced in
  Swift exist in English. `build.sh` now auto-detects any `.lproj` folder
  under `locales/`, so adding a language is just a new folder + strings file.

## [1.0.145](https://github.com/skottles/DNS-Swap/releases/tag/v1.0.145) — 2026-12-27

Initial official release.

- Menu bar app for switching DNS endpoints on macOS.
- Built-in profiles: DHCP Default, Quad9, Google, Cloudflare, AdGuard, OpenDNS, DNS4EU, NextDNS (IPv4 only).
- Custom DNS profiles with primary + secondary servers, including reorder, edit, and remove.
- Settings: General (Start at login, Updates, Reset onboarding), Manage DNS Entries, About.
- Onboarding flow.
- Sparkle update checks.
- Clear DNS cache and Open macOS Network Settings.