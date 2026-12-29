# DNS Swap

[![Contributors][contributors-shield]][contributors-url]
[![Forks][forks-shield]][forks-url]
[![Stargazers][stars-shield]][stars-url]
[![Issues][issues-shield]][issues-url]
[![License][license-shield]][license-url]
[![LinkedIn][linkedin-shield]][linkedin-url]
<a href="http://www.buymeacoffee.com/skottles"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me a Coffee" height="48"></a>

DNS Swap is a native macOS menu bar app for quickly switching Domain Name System endpoints. Built-in profiles include Quad9, Google, Cloudflare, AdGuard, OpenDNS, DNS4EU, and NextDNS. It also supports adding your own profiles of your choice.

**Background:** Changing the DNS endpoint on macOS is pretty straightforward and easy with one caveat - it maintains the DNS entry no matter what network the computer is connected to. For people that connect to their own DNS server (example: Pi-Hole), that can cause an issue if the DNS is managed at the device level instead of at the router level. When the computer leaves the local network it will still be looking for that local DNS server, which won't resolve correctly. This menu bar app allows you to quickly connect to another DNS endpoint while away from the local network.

## Screenshots

<img src="assets/onboarding/04-menu.png" alt="DNS Swap menu bar menu showing the available profiles" width="560">

<img src="assets/onboarding/05-settings-auth.png" alt="macOS authorization dialog shown when saving a custom DNS entry" width="800">

**Built-in profiles include:**

- **DHCP Default** — no manual DNS; your router supplies it
- **Quad9** — `9.9.9.9`, `149.112.112.112`
- **Google DNS** — `8.8.8.8`, `8.8.4.4`
- **Cloudflare** — `1.1.1.1`, `1.0.0.1`
- **AdGuard DNS** — `94.140.14.14`, `94.140.15.15`
- **OpenDNS** — `208.67.222.222`, `208.67.220.220`
- **DNS4EU** — `86.54.11.1`, `86.54.11.201`
- **NextDNS** — `45.90.28.0`, `45.90.30.0`

**IPv4 only.** Profiles configure IPv4 DNS addresses; this app does not manage
IPv6 DNS.

## Custom DNS profiles

Beyond the built-in list, you can add your own entries from **Settings… →
Manage DNS Entries**:

- **+ Add Entry** — inline form: entry name, primary IP, optional fallback IP.
  Saving creates a matching macOS Network Location and adds it to the menu.
- **Trash icon** removes an entry; **up/down arrows** re-order entries (order
  persists and drives the menu bar list order too).

Custom profiles live in a dedicated Settings window with three panes:

- **General** — Start at Login toggle, Automatic Updates preference, and an
  Onboarding section with a **Reset** button that re-shows the first-run
  welcome window. Registers/unregisters the app as a login item via
  `SMAppService` (appears under System Settings → General → Login Items). No
  extra Privacy & Security permission needed.
- **Manage DNS Entries** — add/remove/re-order custom entries
- **About** — version, build, copyright year, GitHub link

Custom profiles are stored in
`~/Library/Application Support/DNS Swap/custom-profiles.json` (plus a flat
`.txt` companion used by `setup.sh`).

Creating or updating a custom profile's location needs admin rights **once per
profile**. The app shows the standard macOS authorization dialog for this; if
ever that fails, run:

```bash
sudo bash setup.sh --sync-custom
```

`--sync-custom` applies every saved custom profile (create/update locations,
set DNS, verify), removes any previously synced location no longer in your
custom list, and restores your original location afterwards. It does **not**
touch the built-in profiles.

## Onboarding

A four-step welcome window shows on first launch. Step 1 opens with the app
icon; steps 2–4 show screenshots of the real UI (the menu bar menu, the custom
DNS entry save flow, and an active custom profile). Checking **Don't show this
window again** — or finishing with End — marks it as seen so it won't appear
next launch. To reset, use the **Reset** button in Settings → General, or run:
`defaults delete com.skottles.dnsswap dnsswap.onboardingCompleted`.

<img src="assets/readme/01-onboarding.png" alt="Onboarding step 1: Welcome to DNS Swap" width="480">

<img src="assets/readme/02-onboarding.png" alt="Onboarding step 2: How do I find DNS Swap?" width="480">

<img src="assets/readme/03-onboarding.png" alt="Onboarding step 3: Adding Custom Profiles is Easy" width="480">

<img src="assets/readme/04-onboarding.png" alt="Onboarding step 4: Thanks for using DNS Swap" width="480">

## First launch (Gatekeeper)

DNS Swap is distributed **ad-hoc signed** and is not notarized by Apple, so on
first launch macOS may warn that it "cannot be opened because the developer
cannot be verified." To open it anyway:

1. Right-click (or Control-click) the app in Finder.
2. Choose **Open** from the context menu.
3. Confirm **Open** in the security dialog.

macOS remembers your choice, so the app opens normally thereafter. For full
details, see Apple's guide: [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).

## Languages

DNS Swap is available in **English**, **Spanish**, **Portuguese (Brazil)**, **French**, **German**, **Polish**, **Swedish**, **Japanese**, **Korean**, **Simplified Chinese**, and **Russian**. The app follows your
Mac's preferred language — change it in **System Settings → General → Language
& Region**, then relaunch DNS Swap. Translations live in `locales/` (see
`build.sh`); a missing string falls back to English, so adding a language
is just a new `locales/<lang>.lproj/Localizable.strings` file — `build.sh`
auto-detects every `.lproj` folder and bundles it. Run
`python3 tools/check-localization.py` after adding or editing translations;
it verifies that every language file contains every key, that format
specifiers (`%@`, `%s`, …) match between languages, and that every key used
in the Swift source actually exists in English.

## System Requirements

- **macOS 13.0 Ventura or later** (the app's minimum deployment target).
- **Apple Silicon Mac** for the prebuilt bundle (arm64). Intel Macs can build
  their own copy with `./build.sh`, which targets the host architecture.
- Building from source needs **Xcode Command Line Tools** (`swiftc` +
  `codesign`); install with `xcode-select --install` if missing.
- An admin password is needed **once** for `setup.sh`, and once per custom
  profile when creating/updating its Network Location. After that the app runs
  entirely without elevation (Network Locations are user-level).
- **Tested on:** M4 MacBook Pro running macOS 26.6.2 (Tahoe). Other Macs and
  macOS versions are untested but should work via `./build.sh`.

## How it works (no sudo after setup)

macOS **Network Locations** are user-level: switching between them needs no
administrator password. Each location stores its own DNS configuration, so the
app just runs `networksetup -switchtolocation "<name>"`.

- One-time `setup.sh` (sudo) creates the eight locations and sets their DNS.
- The app switches locations and reads status — all without elevation.

## Files

| File | Purpose |
|---|---|
| `DNSSwapApp.swift` | Single-file SwiftUI menu bar app (`--status` CLI mode included) |
| `setup.sh` | One-time privileged setup: creates/updates the Network Locations |
| `build.sh` | Compiles with `swiftc`, assembles `.app`, ad-hoc codesigns |
| `make_appicon.py` | Regenerates `assets/AppIcon.icns` from a 1024px source PNG (stdlib + `sips`) |
| `release.sh` | Builds, zips, signs, and regenerates `appcast.xml` for a Sparkle release |
| `make-dmg.sh` | Produces a styled `DNS-Swap-X.Y.Z.dmg` from the current build (run in Terminal) |
| `tools/signer/` | Minimal Ed25519 signer (`sign-update`) used to sign update archives |
| `sparkle-public-key.txt` | Committed Ed25519 public key embedded in every build |
| `assets/` | Icon artwork: menu bar template, app icon icns + its 1024px source |

## Setup (once)

```bash
cd "/your/path/to/DNS Swap"   # clone or copy the project anywhere you like
sudo bash setup.sh
```

The script is self-verifying: it creates each location, switches to it, sets
its DNS, reads it back, and prints ✓/✗ per profile. It ends on **DHCP Default**
and clears any stray manual DNS override.

## Build & run

```bash
./build.sh          # builds "DNS Swap.app" in this folder
open "DNS Swap.app" # launches it; icon appears in the menu bar
```

The app polls every 5 seconds, shows a checkmark next to the active profile,
a live status line (current location + DNS servers), an **Open macOS Network
Settings…** item (jumps straight to System Settings → Network), a **Check for
Updates…** item, and Refresh/Quit buttons.
Menu bar icon: a pre-rendered template PNG (`assets/icon-template.png`) that
macOS recolors automatically — black on light menu bars, white on dark ones.

## Updates

DNS Swap uses [Sparkle](https://sparkle-project.org/) for update checks. The
**Check Now** button (Settings → General) and the **Check for Updates…** menu
item both trigger a check; the **Automatic updates** toggle controls whether
checks run in the background.

The built-in feed is `appcast.xml` in this repo, served via GitHub Pages:
`https://skottles.github.io/DNS-Swap/appcast.xml`. The app needs no
configuration — it checks that feed automatically.

### Cutting a release

**Version scheme:** every version is written as `1.0.<build>` (e.g. `1.0.144`),
with `1.0` as the base version and the build number as the trailing segment.
That combined string is what Finder shows in Get Info, what Settings shows as
"Current version", and what Sparkle compares against. `VERSION` stores the base
and build on two lines; `./build.sh` auto-increments the build on every run.
DMGs follow the same convention: `DNS-Swap-1.0.144.dmg`.

1. One-time: enable GitHub Pages for this repo (repo **Settings → Pages →
   Source: `main`**).
2. Make sure your private signing seed exists (see below); `./release.sh` will
   build the signer on demand if it's missing.
3. Run `./release.sh` — it builds, packages `DNS-Swap-X.Y.Z.zip`, signs
   the zip, and rewrites `appcast.xml` for the new build.
4. Commit and push: `git add -A && git commit -m "Release v1.0.144" && git push`.
5. Create a GitHub release tagged `v1.0.144` and attach the zip.

Release notes shown in Sparkle's update prompt come from the current version's
section in [`CHANGELOG.md`](CHANGELOG.md). Write your notes there as a
`## [1.0.144](...) — date` heading followed by Markdown; `./release.sh`
extracts that section and embeds it in the appcast automatically, tagged
`sparkle:format="markdown"` so the update prompt renders it formatted.

If you skip writing the entry by hand, `./release.sh` drafts one for you from
the commit log since the previous release tag (the same thing `./update-changelog.sh`
does on its own — run it first if you want to review the draft before editing).
Either way the entry lands in CHANGELOG.md and flows into the appcast.

### Signing updates (EdDSA)

Every build embeds the public Ed25519 key as `SUPublicEDKey` in `Info.plist`.
Sparkle then requires each appcast item to carry a matching `sparkle:edSignature`;
`release.sh` produces that signature automatically.

- **Private key (seed):** stored outside the repo as `dnsswap-seed.txt` so it is never
  committed. Override the location with `DNS_SWAP_SIGNING_KEY`.
- **Public key:** committed as `sparkle-public-key.txt` and read by `build.sh`.

To sign a file manually:

```bash
./tools/signer/build.sh   # builds tools/signer/sign-update if missing
./tools/signer/sign-update --ed-key-file <seed-file> DNS-Swap-1.0.137.zip
```

The tool prints a `sparkle:edSignature="…" length="…"` line you can paste into
the appcast. Add `--verify` with a signature to check one.

**If the seed is ever lost**, you cannot sign updates that existing installs
will trust — rotate to a new key (Sparkle's `generate_keys` tool), embed the
new public key in a build, and ship that build so the transition is clean.

### Production notes

- Sparkle verifies update signatures with the embedded EdDSA public key; the
  ad-hoc code signature on the app bundle is for local use only.
- The framework itself is fetched by `build.sh` from Sparkle's pinned SPM
  release and cached in `.sparkle-cache/`; delete that folder to force a
  re-fetch.

### Testing a different feed

A per-user override replaces the built-in feed (e.g. to test a private
appcast):

```bash
defaults write com.skottles.dnsswap dnsswap.updateFeedURL https://example.com/appcast.xml
defaults delete com.skottles.dnsswap dnsswap.updateFeedURL   # remove the override
```

## License

This project is released under the [GNU General Public License,
version 3 (GPL-3.0)](https://www.gnu.org/licenses/gpl-3.0.html) — see
[`LICENSE`](LICENSE) for the full text.

Quick state check from Terminal without opening the menu:

```bash
"./DNS Swap.app/Contents/MacOS/DNSSwap" --status
```

## Privacy

DNS Swap has **no analytics and no tracking**: it collects no usage data and
stores everything locally (Network Locations, custom-profiles JSON,
UserDefaults). Its only network activity is the `networksetup` commands it runs
on your Mac — plus Sparkle update checks against the built-in appcast feed,
which you can turn off (see [Updates](#updates)).

## Caveats

- Locations apply **globally across interfaces** (Wi-Fi and Ethernet share the
  same location config). If a home DNS profile is active while you're away from
  home, DNS won't resolve until you switch back — same behavior as setting DNS
  directly.
- The app is ad-hoc signed for local use only. Gatekeeper may ask to confirm on
  first launch (right-click → Open); see [First launch (Gatekeeper)](#first-launch-gatekeeper).
- To change profile IPs later: edit `profiles` in `DNSSwapApp.swift` **and**
  re-run `setup.sh`.

## Troubleshooting

- **"Run setup.sh first" warning in the menu** → locations don't exist yet; run
  `sudo bash setup.sh`.
- **Switch fails with an error line** → shown in red in the menu; usually means
  a location was deleted or renamed outside this app. Re-run setup.sh.
- **"Couldn't apply … automatically (needs admin)" after adding a custom
  profile** → the authorization dialog was cancelled or failed. Run
  `sudo bash setup.sh --sync-custom` to apply it from Terminal.
- **No menu bar icon after launch** → check that no other DNS Swap instance is
  running (`pkill -f DNSSwap`), then `open "DNS Swap.app"` again.

<!-- Badge reference links (shields.io, Best-README-Template style) -->
[contributors-shield]: https://img.shields.io/github/contributors/skottles/DNS-Swap.svg?style=for-the-badge
[contributors-url]: https://github.com/skottles/DNS-Swap/graphs/contributors
[forks-shield]: https://img.shields.io/github/forks/skottles/DNS-Swap.svg?style=for-the-badge
[forks-url]: https://github.com/skottles/DNS-Swap/network/members
[stars-shield]: https://img.shields.io/github/stars/skottles/DNS-Swap.svg?style=for-the-badge
[stars-url]: https://github.com/skottles/DNS-Swap/stargazers
[issues-shield]: https://img.shields.io/github/issues/skottles/DNS-Swap.svg?style=for-the-badge
[issues-url]: https://github.com/skottles/DNS-Swap/issues
[license-shield]: https://img.shields.io/github/license/skottles/DNS-Swap.svg?style=for-the-badge
[license-url]: https://github.com/skottles/DNS-Swap/blob/main/LICENSE
[linkedin-shield]: https://img.shields.io/badge/-LinkedIn-black.svg?style=for-the-badge&logo=linkedin&colorB=555
[linkedin-url]: https://www.linkedin.com/in/scottl
