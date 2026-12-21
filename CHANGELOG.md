# Changelog

## [0.1.1](https://github.com/bowenaguero/headroom-macos/compare/v0.1.0...v0.1.1) (2026-12-21)


### Bug fixes

* **build:** explain a broken Swift toolchain instead of failing in Package.swift ([#4](https://github.com/bowenaguero/headroom-macos/issues/4)) ([bbf1d27](https://github.com/bowenaguero/headroom-macos/commit/bbf1d27fad96e2960227c2d13877f4e8947add1f))

## 0.1.0

First release of the macOS port: a SwiftUI menu bar app with the GNOME extension's features.

- A ring and percentage in the menu bar for the limit you pick, with warning colors.
- The menu: session ring with pace forecast, history chart, weekly and per-model limits, extra usage, and Claude Code cost by project.
- Sign-in with your Claude Code login from the Keychain, or a claude.ai session key.
- Usage and fresh-again alerts, adaptive refresh, and open at login.
- A keyboard shortcut to open the menu from anywhere.
- An app icon, and signed, notarized releases.
