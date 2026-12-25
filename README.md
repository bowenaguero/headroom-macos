<div align="center">

<img src="docs/icon.png" alt="" width="128" height="128">

# Headroom for macOS

**Your Claude usage limits, always one glance away in the menu bar.**

See how much of your session and weekly limits you have left, when they reset,<br>
and get a heads-up before you run out.

[![CI](https://github.com/bowenaguero/headroom-macos/actions/workflows/ci.yml/badge.svg)](https://github.com/bowenaguero/headroom-macos/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-171717)](LICENSE)

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/menu-dark.png">
  <img src="docs/menu-light.png" alt="Headroom's menu open from the menu bar, where Claude Code shows as editing for 1 minute 12 seconds next to a ring at 78%: the current session runs out in about 31 minutes at your current pace and resets in 2 hours 12 minutes, with a chart of the session so far, two open Claude Code sessions with their context and cache, the weekly limits for all models, Fable and Opus, extra usage spend this month, and Claude Code usage by project for today" width="424">
</picture>

</div>

The macOS port of [Headroom](https://github.com/bowenaguero/headroom), the GNOME Shell extension. Same features, same rules, as a native SwiftUI menu bar app.

## Features

- **A ring in the menu bar** for your current session (or the weekly limit on plans without a 5-hour window, or the monthly spend limit on plans like Claude Enterprise that have only that), filling and turning amber, orange and red as it climbs. Pick any limit to show, including a per-model one.
- **Every limit in one menu:** a large ring for the session, then bars for the weekly limit, each per-model weekly limit, and extra usage spend this month, each with a tick showing how far through the window you are.
- **Pace forecast:** *Runs out in ~55m at your current pace*, or *On pace to last*, from how fast you've used Claude over the last half hour.
- **Usage history:** a chart of the current session, week or month, with your recent rate and a dashed line showing where it's heading. Readings stay on your Mac.
- **Alerts** at 75%, 90% and 95% (or your own thresholds), and a *fresh again* alert when a limit you'd pushed resets.
- **Claude Code usage by project:** tokens and an estimated cost for today or the last 7 days, read from Claude Code's logs on your Mac.
- **What Claude is doing:** next to the ring, see when Claude Code is thinking, editing, running a command or compacting, and for how long, like *Editing 1m 12s*. It turns blue when Claude needs permission or has a question, and tells you when it's done or has hit a limit. The menu lists every open session. Off until you [turn it on](#claude-activity).
- **Every session at a glance:** under each open session, see how much context it carries and how long its prompt cache lasts, like *148K context · cache lasts 42m*, so you can reply before it has to be read in again at full price. Click a session to go to the app it runs in.
- **Is it me or is it Claude?** When Anthropic's status page reports a problem with Claude Code, a small warning mark appears by the ring, and the menu says what's wrong and since when. Turn it off under **Claude Code problems**.
- **Two limits in one ring:** turn on **Week inside the ring** to draw the weekly limit as a second ring inside the session's, each with its own warning color.
- **Adaptive refresh:** checks more often near a limit or while usage climbs, less often when nothing changes or you're away, and right after a window resets.
- **Menu bar shortcuts:** scroll over the icon to switch between limits, middle-click it to refresh, and set a keyboard shortcut, such as ⌃⌥U, to open the menu from anywhere.
- **Zero-setup sign-in** with your Claude Code login, or a claude.ai session key kept in your Keychain.

## Requirements

- macOS 13 Ventura or later, on Apple silicon or Intel
- A Claude plan with usage limits, such as Pro or Max, signed in through Claude Code or claude.ai

## Install

Download [Headroom-macOS.zip](https://github.com/bowenaguero/headroom-macos/releases/latest/download/Headroom-macOS.zip) from the [latest release](https://github.com/bowenaguero/headroom-macos/releases/latest), unzip it, and move **Headroom.app** to Applications.

Releases are signed with a Developer ID and notarized by Apple once the signing secrets are set up (see [Releasing](#releasing)). Until then, releases are signed ad hoc, and their notes say so: the first time you open it, right-click **Headroom.app** and choose **Open**, or on macOS 15 and later open it once, then click **Open Anyway** in **System Settings → Privacy & Security**.

### Updating

Open **Settings → General → About** and press **Check for updates**, then **Update and restart**. Headroom downloads the latest release from GitHub, checks it against the SHA-256 checksum GitHub lists for it and its code signature, replaces itself and opens again. It has to be somewhere you can change, such as Applications, and it never checks on its own.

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

Headroom reads your Claude Code login with macOS's own `security` tool, the same one Claude Code saves it with, so macOS shouldn't ask for your keychain password. Headroom only reads the token; it never refreshes or rewrites it. When it expires, run `claude` once in a terminal.

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/signin-dark.png">
  <img src="docs/signin-light.png" alt="Headroom's menu when not signed in, asking you to log in to Claude Code or add a claude.ai session key, with an Open settings button" width="392">
</picture>
</p>

If your Claude Code config lives somewhere other than `~/.claude`, set the folder in **Settings → Account**. Headroom then reads `.credentials.json` from that folder instead of the Keychain.

To use a session key, sign in at claude.ai in your browser, open the developer tools, copy the value of the `sessionKey` cookie (it starts with `sk-ant-`), and paste it in **Settings → Account**. It goes straight into your Keychain. Treat it like a password.

## Claude activity

Turning on **Settings → General → Show Claude activity** adds [hooks](https://code.claude.com/docs/en/hooks) to `settings.json` in your Claude Code folder. Claude Code then runs a small script at each step, which notes the session's state in a file that Headroom watches.

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/activity-dark.png">
  <img src="docs/activity-light.png" alt="The menu bar in each state, next to the usage ring: thinking, compacting, needs permission, has a question, done, and limit reached" width="340">
</picture>
</p>

- Your own hooks and settings are kept, and a copy of the file from before the change is saved next to it as `settings.json.headroom-backup`.
- Turning it off takes only Headroom's hooks out again. Do that before you delete Headroom. If you forget, you can delete the entries that mention `Headroom`, and `~/Library/Application Support/Headroom`.
- Hooks are read when a session starts or its settings change, so a session that's already open appears when it next does something.
- After you approve a long command, *Needs permission* stays until the command finishes, because Claude Code doesn't report the approval itself.
- Versions of Claude Code before 2.1.335 don't report interruptions. If you stop one of those while it's thinking, Headroom shows it as working for up to 15 minutes, or until your next prompt.
- The context is the size of the last reply's prompt in the session's log, and leaves out subagents. The log doesn't say how big the model's context window is, so there is no percentage. It is empty right after compacting, until the next reply.
- The cache time is an estimate, counted from the last reply. It is hidden while Claude is working, since each request starts it over.
- Clicking a session brings the terminal or editor it was started from to the front. It can't pick a window or tab. When Headroom can't tell which app it is, such as inside tmux or screen, the row can't be clicked.
- The animation stands still while **Reduce motion** is on in your Mac's accessibility settings.
- It covers Claude Code on this Mac, not claude.ai chats.

## Differences from the GNOME version

- **The keyboard shortcut** is set in **Settings → General → Open the menu**. Click **Set…**, then press the keys; it needs ⌘, ⌃ or ⌥ (or a function key). macOS SwiftUI has no API to open a menu bar window, so Headroom clicks its own menu bar item.
- **Updates** restart Headroom straight into the new version. GNOME only loads new extension code at login.
- Settings live in the app's preferences (`defaults read io.github.bowenaguero.headroom`) rather than GSettings, and the history file is `~/Library/Application Support/Headroom/history.json`.

## Privacy

- On its own, Headroom connects only to Anthropic (`api.anthropic.com` and `claude.ai`), over HTTPS, and only to read your usage. No telemetry, no analytics.
- It also reads Anthropic's public status page (`status.claude.com`) to show problems with Claude Code. No login or anything about you is sent. Turn it off under **Settings → General → Claude Code problems**.
- It connects to GitHub only when you press **Check for updates** or **Update and restart** in the settings. Nothing about you or your usage is sent.
- Claude Code usage is read from the session logs in `~/.claude/projects`, in place. Only token counts, model names, times and project folder names are kept, in memory.
- With **Show Claude activity** on, the session ID, folder, path of its log, app it was started from, last event, tool name, process ID and times of each open Claude Code session are kept in `~/Library/Application Support/Headroom/activity`, and deleted when the session ends. Prompts, commands, file contents and replies are never saved.
- Usage history (percentages and times only) never leaves your Mac. Delete the file to clear it.

## Development

```bash
swift test     # unit tests for HeadroomCore (also run on Linux)
swift run      # run the app unbundled (notifications need the bundle)
make app       # build dist/Headroom.app and dist/Headroom-macOS.zip
```

The screenshots above are drawn by the app itself, from made-up readings. To update them after a design change, take the `readme-*.png` files from the `snapshots` artifact of a CI run, or make them on a Mac, and save them in `docs/` without the `readme-` prefix:

```bash
swift build && HEADROOM_SNAPSHOT_DIR=snapshots .build/debug/Headroom
```

```
Sources/HeadroomCore/   parsing, pace forecast, polling, history, Claude Code logs and activity, HTTP client, updates (Foundation only)
Sources/Headroom/       the SwiftUI menu bar app: menu, settings, Keychain, notifications
                        (Theme.swift and Controls.swift hold the Geist colors, type and controls)
Resources/activity.sh   run by Claude Code's hooks to note what a session is doing
Resources/Fonts/        Geist Sans, bundled with the app
Tests/                  XCTest, ported from the GNOME extension's tests
scripts/bundle.sh       builds and signs Headroom.app
```

HeadroomCore mirrors the GNOME extension's `lib/` modules one to one, so a change to how the usage API is read can be ported across by file.

## Releasing

Releases are automated with [release-please](https://github.com/googleapis/release-please-action); nobody tags or drafts a release by hand.

1. **Title pull requests as conventional commits**, such as `feat: per-model alerts` or `fix(menu): stale countdown`. They're squash-merged with that title, and a check enforces it. `feat` makes a minor release, `fix` and `perf` a patch, and a `!` (such as `feat!:`) a breaking one. While the version is below 1.0, breaking changes bump the minor version.
2. **Each merge to `main` updates a release pull request**, titled `chore: release x.y.z`, which bumps `VERSION` and adds the new section to `CHANGELOG.md`. Review and edit it like any other PR.
3. **Merging the release PR ships it.** The [Release workflow](.github/workflows/release.yml) tags the commit, makes a draft release, tests that tag, builds a universal app with the same Xcode as CI, signs and notarizes it, attaches the zip and its SHA-256, and then publishes the release. A published release always has its app.

To attach a build to an existing tag again, for example after a failed run, run **Release** from the Actions tab and enter the tag.

### One-time setup

In the repository's settings:

- **Actions → General → Workflow permissions:** turn on *Allow GitHub Actions to create and approve pull requests*, so release-please can open its PR.
- **General → Pull Requests:** allow only squash merging, with the default commit message set to *Pull request title*.
- **Rules → Rulesets:** for `main`, require a pull request, require the *Build and test (macOS)*, *Core tests (Linux)*, *Lint scripts and workflows* and *Pull request title* checks, and block force pushes and deletion. For tags matching `v*`, restrict creation, updates and deletion to admins, so release tags never move. (Rulesets on private repositories may need GitHub Pro.)
- **General → Releases:** turn on *Immutable releases*, so a published release's tag and assets can't change.
- **Environments → `release`:** add the signing secrets below, and optionally yourself as a required reviewer, so only an approved release run can sign.
- **Secrets → Actions:** if `main` requires checks, add `RELEASE_PLEASE_TOKEN`, a fine-grained personal access token for this repository with *Contents* and *Pull requests* read and write. Pull requests opened with the default token don't start CI, so without it the release PR can't pass required checks.

### Signing and notarization

Signing needs an [Apple Developer Program](https://developer.apple.com/programs/) membership and these secrets in the `release` environment. Without them, releases are signed ad hoc, with a note saying so at the top of the release notes.

| Secret | What it is |
|---|---|
| `MACOS_CERTIFICATE` | A *Developer ID Application* certificate and its private key, exported from Keychain Access as a .p12, then `base64 -i cert.p12 \| pbcopy` |
| `MACOS_CERTIFICATE_PASSWORD` | The password you gave the .p12 |
| `NOTARY_KEY` | The contents of an App Store Connect API key (.p8), from **App Store Connect → Users and Access → Integrations**, with the Developer role |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER_ID` | The issuer ID shown on the same page |

The app icon is drawn from `Resources/icon/AppIcon.svg`; after changing it, run `scripts/make-icon.py` (needs `pip install cairosvg`) and commit the new `Resources/AppIcon.icns`.

## License

MIT. The bundled Geist fonts are under the [SIL Open Font License](Resources/Fonts/OFL.txt). Claude is a trademark of Anthropic PBC. Headroom is not affiliated with, endorsed by, or sponsored by Anthropic.
