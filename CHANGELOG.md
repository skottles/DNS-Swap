# Changelog

All notable changes to DNS Swap are documented in this file.

## [Unreleased]

- Added English and Spanish localization. All user-facing UI strings (menu,
  Settings panes, onboarding, errors) are now translated; switch languages in
  System Settings → General → Language & Region and relaunch the app.
  Built-in profile names are intentionally not localized (they are brand
  names and must match their macOS Network Location names exactly).

## [1.0.145](https://github.com/skottles/DNS-Swap/releases/tag/v1.0.145) — 2026-12-27

Initial official release.

- Menu bar app for switching DNS endpoints on macOS.
- Built-in profiles: DHCP Default, Quad9, Google, Cloudflare, AdGuard, OpenDNS, DNS4EU, NextDNS (IPv4 only).
- Custom DNS profiles with primary + secondary servers, including reorder, edit, and remove.
- Settings: General (Start at login, Updates, Reset onboarding), Manage DNS Entries, About.
- Onboarding flow.
- Sparkle update checks.
- Clear DNS cache and Open macOS Network Settings.