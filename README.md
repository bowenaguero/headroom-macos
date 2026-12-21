<div align="center">

<img src="docs/icon.png" alt="" width="128" height="128">

# Headroom for macOS

**Your Claude usage limits, always one glance away in the menu bar.**

See how much of your session and weekly limits you have left, when they reset,<br>
and get a heads-up before you run out.

[![CI](https://github.com/bowenaguero/headroom-macos/actions/workflows/ci.yml/badge.svg)](https://github.com/bowenaguero/headroom-macos/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-2ec27e)](LICENSE)

</div>

The macOS port of [Headroom](https://github.com/bowenaguero/headroom), the GNOME Shell extension. Same features, same rules, as a native SwiftUI menu bar app.

## Features

- **A ring in the menu bar** for your current session (or the weekly limit on plans without a 5-hour window), filling and turning amber, orange and red as it climbs. Pick any limit to show, including a per-model one.
- **Every limit in one menu:** a large ring for the session, then bars for the weekly limit, each per-model weekly limit, and extra usage spend this month, each with a tick showing how far through the window you are.
- **Pace forecast:** *Runs out in ~55m at your current pace*, or *On pace to last*, from how fast you've used Claude over the last half hour.
- **Usage history:** a chart of the current session or week, with your recent rate and a dashed line showing where it's heading. Readings stay on your Mac.
- **Alerts** at 75%, 90% and 95% (or your own thresholds), and a *fresh again* alert when a limit you'd pushed resets.
- **Claude Code usage by project:** tokens and an estimated cost for today or the last 7 days, read from Claude Code's logs on your Mac.
- **Adaptive refresh:** checks more often near a limit or while usage climbs, less often when nothing changes or you're away, and right after a window resets.
- **A keyboard shortcut** of your choice, such as ⌃⌥U, opens the menu from anywhere.
- **Zero-setup sign-in** with your Claude Code login, or a claude.ai session key kept in your Keychain.

## Requirements

- macOS 13 Ventura or later, on Apple silicon or Intel
- A Claude plan with usage limits, such as Pro or Max, signed in through Claude Code or claude.ai

## Install

Download `Headroom-macOS.zip` from the [latest release](https://github.com/bowenaguero/headroom-macos/releases/latest), unzip it, and move **Headroom.app** to Applications.

Releases are signed with a Developer ID and notarized by Apple once the signing secrets are set up (see [Releasing](#releasing)). A release marked *pre-release* is signed ad hoc instead: the first time you open it, right-click **Headroom.app** and choose **Open**, or on macOS 15 and later open it once, then click **Open Anyway** in **System Settings → Privacy & Security**.

### From source

You need Xcode 15 or later (or its command line tools).

```bash
git clone https://github.com/bowenaguero/headroom-macos.git
cd headroom-macos
make install   # builds dist/Headroom.app, copies it to /Applications and opens it
```

Turn on **Open at login** in Headroom's settings to start it with your Mac.

`make doctor` checks your Swift toolchain on its own. If the build stops with *Invalid manifest* and *Undefined symbols … PackageDescription.Package*, the Command Line Tools' compiler and package library don't match, which often happens after a macOS update. Reinstall them, then build again:

```bash
sudo rm -rf /Library/Developer/CommandLineTools
xcode-select --install
```

Or, with Xcode installed, build with it instead: `sudo xcode-select --switch /Applications/Xcode.app`.

## Sign in

If you use Claude Code, there's nothing to do.

| You have | What to do |
|---|---|
| **Claude Code**, logged in | Nothing. Headroom reads your login from the Keychain, where Claude Code keeps it on macOS. |
| **A claude.ai account** | Paste your session key in **Settings → Account**. |

The first time Headroom reads your Claude Code login, macOS asks whether Headroom may use the *Claude Code-credentials* Keychain item. Choose **Always Allow** so it doesn't ask again. Headroom only reads the token; it never refreshes or rewrites it. When it expires, run `claude` once in a terminal.

If your Claude Code config lives somewhere other than `~/.claude`, set the folder in **Settings → Account**. Headroom then reads `.credentials.json` from that folder instead of the Keychain.

To use a session key, sign in at claude.ai in your browser, open the developer tools, copy the value of the `sessionKey` cookie (it starts with `sk-ant-`), and paste it in **Settings → Account**. It goes straight into your Keychain. Treat it like a password.

## Differences from the GNOME version

- **Scrolling over the icon** to switch limits and **middle-click to refresh** aren't available: macOS menu bar items don't get those events in SwiftUI. Pick the limit in **Settings → General**, and use the refresh button in the menu.
- **The keyboard shortcut** is set in **Settings → General → Open the menu**. Click the button, then press the keys; it needs ⌘, ⌃ or ⌥ (or a function key). macOS SwiftUI has no API to open a menu bar window, so Headroom clicks its own menu bar item.
- Settings live in the app's preferences (`defaults read io.github.bowenaguero.headroom`) rather than GSettings, and the history file is `~/Library/Application Support/Headroom/history.json`.

## Privacy

- Headroom connects only to Anthropic (`api.anthropic.com` and `claude.ai`), over HTTPS, and only to read your usage. No telemetry, no analytics.
- Claude Code usage is read from the session logs in `~/.claude/projects`, in place. Only token counts, model names, times and project folder names are kept, in memory.
- Usage history (percentages and times only) never leaves your Mac. Delete the file to clear it.

## Development

```bash
swift test     # unit tests for HeadroomCore (also run on Linux)
swift run      # run the app unbundled (notifications need the bundle)
make app       # build dist/Headroom.app and dist/Headroom-macOS.zip
```

```
Sources/HeadroomCore/   parsing, pace forecast, polling, history, Claude Code logs, HTTP client (Foundation only)
Sources/Headroom/       the SwiftUI menu bar app: menu, settings, Keychain, notifications
Tests/                  XCTest, ported from the GNOME extension's tests
scripts/bundle.sh       builds and signs Headroom.app
```

HeadroomCore mirrors the GNOME extension's `lib/` modules one to one, so a change to how the usage API is read can be ported across by file.

## Releasing

1. Bump `VERSION`, add a `## <version>` section to `CHANGELOG.md`, and merge.
2. Tag the merge commit and push the tag: `git tag v0.2.0 && git push origin v0.2.0`.

The [Release workflow](.github/workflows/release.yml) tests, builds a universal app, signs and notarizes it, and publishes a GitHub release with the zip and its SHA-256.

Signing and notarizing need an [Apple Developer Program](https://developer.apple.com/programs/) membership and these repository secrets (**Settings → Secrets and variables → Actions**). Without them, releases are signed ad hoc and published as pre-releases.

| Secret | What it is |
|---|---|
| `MACOS_CERTIFICATE` | A *Developer ID Application* certificate and its private key, exported from Keychain Access as a .p12, then `base64 -i cert.p12 \| pbcopy` |
| `MACOS_CERTIFICATE_PASSWORD` | The password you gave the .p12 |
| `NOTARY_KEY` | The contents of an App Store Connect API key (.p8), from **App Store Connect → Users and Access → Integrations**, with the Developer role |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER_ID` | The issuer ID shown on the same page |

The app icon is drawn from `Resources/icon/AppIcon.svg`; after changing it, run `scripts/make-icon.py` (needs `pip install cairosvg`) and commit the new `Resources/AppIcon.icns`.

## License

MIT. Claude is a trademark of Anthropic PBC. Headroom is not affiliated with, endorsed by, or sponsored by Anthropic.
