<div align="center">

<img src="docs/icon.png" alt="" width="128" height="128">

# Headroom for macOS

**Your Claude usage limits, always one glance away in the menu bar.**

See how much of your session and weekly limits you have left, when they reset,<br>
and get a heads-up before you run out.

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-4a86cf?logo=apple&logoColor=white)](#requirements)
[![License: MIT](https://img.shields.io/badge/license-MIT-2ec27e)](LICENSE)
[![CI](https://github.com/bowenaguero/headroom-macos/actions/workflows/ci.yml/badge.svg)](https://github.com/bowenaguero/headroom-macos/actions/workflows/ci.yml)

[Install](#install) · [Sign in](#sign-in) · [Settings](#settings) · [FAQ](#faq) · [Contributing](#contributing)

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/menu-dark.png">
  <img src="docs/menu-light.png" alt="Headroom's menu open from the menu bar, where Claude Code shows as editing for 1 minute 12 seconds next to a ring at 78%: the 5-hour limit runs out in about 31 minutes at your current pace and resets in 2 hours 12 minutes, with a chart of the session so far, then three tabs that read Sessions: 2 open, Week, Opus: 76% in amber, and Tokens today: 22.1M. The sessions tab is open, with one session editing in web-app and one done in docs, each with the context it carries" width="392">
</picture>

</div>

<br>

## Why Headroom

Claude plans meter your usage in rolling windows: a 5-hour session, a weekly limit, and on some plans separate weekly limits per model. Checking them means opening a browser tab in the middle of your work. Headroom puts the number you care about in the menu bar as a small ring that fills and changes color as it climbs. It works out whether you'll run out before the window resets, and tells you before you hit the ceiling, so a limit never takes you by surprise.

It works with the Claude Code login you already have, with nothing to configure.

On Linux? There's a [GNOME Shell version](https://github.com/bowenaguero/headroom) with the same features.

## Features

<table>
<tr>
<td width="50%" valign="top">

**A ring in the menu bar**<br>
Your current session usage (or weekly usage on plans without a 5-hour window, or monthly spend on plans like Claude Enterprise that have only that) as a ring and a percentage that warm up in color as you get closer to the limit.

</td>
<td width="50%" valign="top">

**Every limit in one menu**<br>
A large ring for the current session, over three tabs: your open sessions, your weekly limits and your tokens. Each tab shows its latest number, so you see the weekly limit closest to running out, or a session that needs you, whichever tab is open. Inside are every per-model limit your plan has, extra usage, and tokens by project and model with what they'd be worth at API prices. On a plan with only a monthly spend limit, it shows the money left and how much you can spend a day to last the month.

</td>
</tr>
<tr>
<td valign="top">

**Pace forecast**<br>
Headroom tells you if you're on pace to last, or when you'll run out, like *Runs out in ~55m at your current pace*. The forecast follows how fast you've used Claude over the last half hour, and falls back to your average for the window until it has enough readings. A tick on each bar shows how far through the window you are.

</td>
<td valign="top">

**Reset countdowns**<br>
Every window shows when it resets, like *Resets in 1h 30m* or *Resets Wed 23:45*.

</td>
</tr>
<tr>
<td valign="top">

**Usage history**<br>
A small chart of your current session (or week) so far, with your recent rate, like *Using 12% per hour*, and a dashed line showing where you're heading. Readings are kept on your Mac only.

</td>
<td valign="top">

**Fresh-again alerts**<br>
When a limit you'd pushed past your lowest alert threshold resets, Headroom tells you: *Your Claude session is fresh again*.

</td>
</tr>
<tr>
<td valign="top">

**Menu bar shortcuts**<br>
Scroll over the ring to switch between the session, the weekly limit and each per-model limit. Middle-click it to refresh now. Set a keyboard shortcut, such as ⌃⌥U, to open the menu from anywhere.

</td>
<td valign="top">

**Claude Code usage by project**<br>
Tokens and an estimated cost for today or the last 7 days, split by project and model, read from Claude Code's logs on your Mac. Costs are estimates at API list prices, handy for seeing where your usage goes even on a subscription.

</td>
</tr>
<tr>
<td valign="top">

**Alerts before you run out**<br>
Notifications at 75%, 90% and 95%, or at the thresholds you choose. Each one fires once per climb.

</td>
<td valign="top">

**Zero-setup sign-in**<br>
Picks up your Claude Code login automatically, or uses a claude.ai session key kept safely in your Keychain.

</td>
</tr>
<tr>
<td valign="top">

**Used or remaining**<br>
Show how much you've used, or flip it around and show the headroom you have left.

</td>
<td valign="top">

**Private by design**<br>
Reads your usage and Claude's status straight from Anthropic, over HTTPS. No telemetry, no analytics, no third parties.

</td>
</tr>
<tr>
<td colspan="2" valign="top">

**What Claude is doing**<br>
Next to the ring, see when Claude Code is thinking, editing, running a command or compacting, and for how long, like *Editing 1m 12s*. It turns blue when Claude needs permission or has a question, and tells you when it's done or has hit a limit. The menu lists every open session. Off until you [turn it on](#settings).

</td>
</tr>
<tr>
<td valign="top">

**Every session at a glance**<br>
The menu says when a session's prompt cache is about to expire, so you can reply before it has to be read in again at full price. It also shows how much context each one carries, like *61K context, cache lasts 42m*. Click a session to go to the app it runs in.

</td>
<td valign="top">

**Is it me or is it Claude?**<br>
When Anthropic's status page reports a problem with Claude Code, a small warning mark appears by the ring, and the menu says what's wrong and since when.

</td>
</tr>
<tr>
<td colspan="2" valign="top">

**Two limits in one ring**<br>
Turn on **Week inside the ring** to draw the weekly limit as a second ring inside the session's. Each one takes its own warning color.

</td>
</tr>
</table>

The other two tabs hold your limits and your tokens:

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/menu-limits-dark.png">
  <img src="docs/menu-limits-light.png" alt="The menu with the limits tab open: all models at 46%, Fable at 61% and Opus at 76% with marks for how much of the week has passed, a note that Opus runs out before it resets, and $12.40 of $50 extra usage" width="392" align="top">
</picture>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/menu-tokens-dark.png">
  <img src="docs/menu-tokens-light.png" alt="The menu with the tokens tab open: today's tokens are worth about $23.65, listed by project and by model" width="392" align="top">
</picture>
</p>

## Requirements

- **macOS 13 Ventura or later**, on Apple silicon or Intel
- **A Claude plan with usage limits**, such as Pro or Max, signed in through Claude Code or claude.ai

## Install

### Download

1. Download [Headroom-macOS.zip](https://github.com/bowenaguero/headroom-macos/releases/latest/download/Headroom-macOS.zip) from the [latest release](https://github.com/bowenaguero/headroom-macos/releases/latest) and unzip it.
2. Move **Headroom.app** to Applications and open it.
3. If macOS won't open it, the release is signed ad hoc rather than notarized by Apple, and its notes say so. Right-click **Headroom.app** and choose **Open**. On macOS 15 and later, open it once, then click **Open Anyway** in **System Settings → Privacy & Security**. You only do this the first time.

To start Headroom with your Mac, turn on **Settings → General → Open at login**.

To update, open **Settings → General → About** and press **Check for updates**, then **Update and restart**. Headroom checks the download against the SHA-256 checksum GitHub lists for it and its code signature, replaces itself and opens again. It has to be somewhere you can change, such as Applications.

### From source

You need Xcode 15 or later, or its command line tools.

```bash
git clone https://github.com/bowenaguero/headroom-macos.git
cd headroom-macos
make install   # builds dist/Headroom.app, copies it to /Applications and opens it
```

To update, quit Headroom, then run `git pull` and `make install` again.

<details>
<summary><b>The build stops with <i>Invalid manifest</i></b></summary>

<br>

If you also see *Undefined symbols … PackageDescription.Package*, the Command Line Tools' compiler and package library don't match, which often happens after a macOS update. `make doctor` checks your Swift toolchain on its own. Reinstall the tools, then build again:

```bash
sudo rm -rf /Library/Developer/CommandLineTools
xcode-select --install
```

Or, with Xcode installed, build with it instead: `sudo xcode-select --switch /Applications/Xcode.app`.

</details>

### Uninstall

1. In Headroom's settings, turn off **Show Claude activity** and remove your session key, if you use them.
2. Quit Headroom from its menu and move **Headroom.app** to the Trash.
3. To delete its history and settings too, run:

   ```bash
   rm -rf ~/Library/Application\ Support/Headroom
   defaults delete io.github.bowenaguero.headroom
   ```

## Sign in

If you use Claude Code, there's nothing to do. Headroom finds your login on its own.

| You have | What to do |
|---|---|
| **Claude Code**, logged in | Nothing. Headroom reads your login from the Keychain, where Claude Code keeps it on macOS. |
| **A claude.ai account** | Paste your session key in **Settings → Account**. |

By default Headroom uses your Claude Code login when there is one and falls back to the session key otherwise. You can pin either one in the settings.

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/signin-dark.png">
  <img src="docs/signin-light.png" alt="Headroom's menu when not signed in, asking you to log in to Claude Code or add a claude.ai session key, with an Open settings button" width="392">
</picture>
</p>

If Headroom can't find a login, its menu tells you so, with a button that opens the settings.

<details>
<summary><b>Using your Claude Code login</b></summary>

<br>

Headroom only *reads* the access token. It never refreshes or rewrites it, so your Claude Code login is left exactly as it was. It reads it with macOS's own `security` tool, the same one Claude Code saves it with, so macOS shouldn't ask for your keychain password.

When the token expires, Headroom says so in its menu. Run `claude` once in a terminal, and Headroom picks up the fresh login on its next refresh.

If your Claude Code config lives somewhere other than `~/.claude`, set the folder in **Settings → Account**. Headroom then reads `.credentials.json` from that folder instead of the Keychain.

</details>

<details>
<summary><b>Using a claude.ai session key</b></summary>

<br>

1. Sign in at [claude.ai](https://claude.ai) in your browser.
2. Open the developer tools (<kbd>⌥⌘I</kbd>) and find the cookies for `claude.ai`:
   - **Safari** (turn on *Show features for web developers* in its Advanced settings first) and **Firefox:** Storage → Cookies
   - **Chrome and other Chromium browsers:** Application → Cookies
3. Copy the value of the `sessionKey` cookie. It starts with `sk-ant-`.
4. Open Headroom's settings, go to **Account**, and paste it in.

The key goes straight into your Keychain and is never written to a plain file. Headroom picks your organization automatically.

Treat the session key like a password: anyone who has it can use your claude.ai account.

</details>

## Settings

Open the settings from the gear button at the top of Headroom's menu. They are split into three pages: **General** (menu bar, Claude activity, menu, shortcuts, startup and updates), **Alerts** and **Account** (sign-in and how often to check).

| Setting | Default | What it does |
|---|---|---|
| Sign in with | Automatic | Claude Code login, claude.ai session key, or whichever is available |
| Claude Code folder | `~/.claude` | Where to look for the Claude Code login, if not in the Keychain |
| Menu bar style | Ring and percentage | Ring and percentage, percentage only, or ring only |
| Menu bar limit | Automatic | Which limit the menu bar shows: the session (or the week, without one), the weekly limit, or one model's weekly limit |
| Week inside the ring | Off | Draw the weekly limit inside the session's ring |
| Claude Code problems | On | Show when Anthropic's status page reports a problem with Claude Code |
| Show what’s left | Off | Show remaining headroom instead of usage |
| Warning colors | On | Turn amber, orange and red from 75%, in the menu bar and the menu |
| Per-model limits | On | Show per-model weekly limits in the menu |
| Check every | 5 minutes | The normal pace between checks, from a minute to an hour |
| Adapt to activity | On | Speed up or slow down from that pace (see below) |
| Usage alerts | On, at 75, 90 and 95% | Notify when the session, weekly or monthly limit crosses a threshold |
| Fresh-again alerts | On | Notify when a limit resets after passing your lowest threshold (needs usage alerts on) |
| Scroll to switch limits | On | Scroll over the icon to change the menu bar limit |
| Middle-click to refresh | On | Middle-click the icon to check your usage now |
| Open the menu | Off | A keyboard shortcut, such as ⌃⌥U, that opens Headroom's menu. It needs ⌘, ⌃ or ⌥, or a function key |
| Open at login | Off | Start Headroom with your Mac |
| Show Claude activity | Off | Show what Claude Code is doing (see below) |
| Label and timer | On | Show the activity's name and time in the menu bar, not only the animation |
| Animation | Orbit | Orbit, Burst or Wave |
| Claude Code usage | On | Show **Tokens used** in the menu, by project, with an estimated cost, from the logs on this Mac |
| Claude Code period | Today | Count Claude Code usage for today or the last 7 days (also a switch in the menu) |

With **Show Claude activity** on, the menu bar shows what Claude Code is doing next to the ring:

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/activity-dark.png">
  <img src="docs/activity-light.png" alt="The menu bar in each state, next to the usage ring: thinking, compacting, needs permission, has a question, done, and limit reached" width="340">
</picture>
</p>

<details>
<summary><b>How adaptive refresh works</b></summary>

<br>

**Check every** sets the normal pace. With **Adapt to activity** on, Headroom moves away from it as things change:

| When | Pace (with the default 5 minutes) |
|---|---|
| A limit is within 5 points of an alert threshold or of 100% | 4× as often (75 s) |
| Usage moved since the last check | 2× as often (2.5 min) |
| Nothing changed for 3 checks, then 6 | 2×, then 4× less often (10, then 20 min) |
| No keyboard or mouse input for 10 minutes | 4× less often (20 min), back to normal when you return |
| A window with usage in it resets before the next check | Right after the reset |

It never checks more than once a minute or waits more than an hour. Usage that keeps moving while you're away, such as a coding agent running on its own, still counts as activity. Opening the menu refreshes a reading older than the normal pace.

Failed checks back off whether or not it's on: network errors retry after a minute, doubling up to 15 minutes, and recheck as soon as the network comes back. When Claude rate limits Headroom, it waits as long as Claude asks, or backs off from 5 minutes. It also checks again shortly after your Mac wakes from sleep.

</details>

<details>
<summary><b>How Claude activity works</b></summary>

<br>

Turning on **Show Claude activity** adds [hooks](https://code.claude.com/docs/en/hooks) to `settings.json` in your Claude Code folder. Claude Code then runs a small script at each step, which notes the session's state in a file that Headroom watches.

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

</details>

<details>
<summary><b>Changing settings from the command line</b></summary>

<br>

Settings are kept in the app's preferences, so you can script them. Quit Headroom first, and open it again afterwards:

```bash
defaults read io.github.bowenaguero.headroom
defaults write io.github.bowenaguero.headroom refreshInterval -float 120
defaults write io.github.bowenaguero.headroom notifyThresholds "50, 80, 95"
```

`defaults read` lists only the settings you've changed.

</details>

## Privacy

- On its own, Headroom connects only to Anthropic (`api.anthropic.com` and `claude.ai`), over HTTPS, and only to read your usage.
- It also reads Anthropic's public status page (`status.claude.com`) to show problems with Claude Code. No login or anything about you is sent. Turn it off under **Claude Code problems**.
- It connects to GitHub only when you press **Check for updates** or **Update and restart** in the settings. Nothing about you or your usage is sent.
- There is no telemetry, no analytics, and no other network traffic.
- Claude Code usage is read from the session logs in the Claude Code folder (`projects/`), in place, and only token counts, model names, times and project folder names are kept, in memory. Prompts, replies and code are skipped and never stored or sent. Turn it off under **Claude Code usage**.
- With **Show Claude activity** on, the session ID, folder, path of its log, app it was started from, last event, tool name, process ID and times of each open Claude Code session are kept in `~/Library/Application Support/Headroom/activity`, and deleted when the session ends. Prompts, commands, file contents and replies are never saved.
- Usage history (percentages and times only) is kept in `~/Library/Application Support/Headroom/history.json` and never leaves your Mac. Delete the file to clear it.
- Your session key stays in your Keychain. Your Claude Code token is read when needed and never copied anywhere.

## FAQ

<details>
<summary><b>Is this an official Anthropic product?</b></summary>

<br>

No. Headroom is an independent, open source project. It is not affiliated with, endorsed by, or sponsored by Anthropic PBC.

</details>

<details>
<summary><b>Does it track my API spend from the Claude Console?</b></summary>

<br>

No. Headroom shows the usage limits of a Claude **plan**: the 5-hour session, the weekly limits, and extra usage. Pay-as-you-go API billing from an API key isn't covered.

</details>

<details>
<summary><b>Does checking my usage use up my limits?</b></summary>

<br>

No. Headroom reads the same usage figures the claude.ai usage page shows. It never sends a message to Claude, so it doesn't count against any limit.

</details>

<details>
<summary><b>The menu says my Claude Code login has expired.</b></summary>

<br>

Claude Code access tokens expire from time to time, and Headroom deliberately never refreshes them itself, to keep your Claude Code login untouched. Run `claude` once in a terminal, and Headroom will pick up the new login on its next refresh, or right away if you press the refresh button at the top of the menu.

</details>

<details>
<summary><b>I don't see per-model limits.</b></summary>

<br>

They only appear when your plan has them, under **Weekly limit** in the menu. Click it to open the list. Also check that **Per-model limits** is turned on in the settings.

</details>

<details>
<summary><b>The numbers look out of date.</b></summary>

<br>

Headroom refreshes every 5 minutes by default, more often near a limit and less often when nothing is changing. Opening the menu refreshes anything older than that. Press the refresh button at the top of the menu for an instant update, or lower **Check every** in **Settings → Account** (the minimum is a minute). The bottom of the menu shows when it last updated. If Headroom is offline, an amber note at the top says the numbers are your last reading.

</details>

<details>
<summary><b>macOS says it can't open Headroom.</b></summary>

<br>

Some releases are signed ad hoc rather than notarized by Apple. Right-click **Headroom.app** and choose **Open**, or on macOS 15 and later open it once, then click **Open Anyway** in **System Settings → Privacy & Security**. You only do this the first time.

</details>

<details>
<summary><b>Headroom is running but I don't see it in the menu bar.</b></summary>

<br>

On a Mac with a notch, macOS hides menu bar items that don't fit. Quit another menu bar app, or make Headroom narrower with **Menu bar → Style → Ring only** and by turning off **Label and timer**.

</details>

## Contributing

Bug reports, ideas and pull requests are welcome. For anything bigger than a small fix, please open an issue first so we can agree on the approach.

<details>
<summary><b>Build, run and test</b></summary>

<br>

```bash
swift test     # unit tests for HeadroomCore (also run on Linux)
swift run      # run the app unbundled (notifications need the bundle)
make app       # build dist/Headroom.app and dist/Headroom-macOS.zip
```

The app icon is drawn from `Resources/icon/AppIcon.svg`. After changing it, run `scripts/make-icon.py` (needs `pip install cairosvg`) and commit the new `Resources/AppIcon.icns`.

</details>

<details>
<summary><b>Check the menu's window</b></summary>

<br>

macOS sizes the menu's window differently depending on its version and the SDK the app was built with. This opens the real menu, goes through its tabs and back, and checks that it stays under the menu bar. CI runs it on macOS 26.

```bash
swift build && HEADROOM_MENU_CHECK=1 .build/debug/Headroom
```

</details>

<details>
<summary><b>Update the screenshots</b></summary>

<br>

The screenshots on this page are drawn by the app itself, from made-up readings. After a design change, take the `readme-*.png` files from the `snapshots` artifact of a CI run, or make them on a Mac, and save them in `docs/` without the `readme-` prefix:

```bash
swift build && HEADROOM_SNAPSHOT_DIR=snapshots .build/debug/Headroom
```

</details>

<details>
<summary><b>Project layout</b></summary>

<br>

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

</details>

Before opening a pull request, run `swift test`, and include a screenshot for any visible change. Pull request titles follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat: …`, `fix: …`), because releases and the changelog are generated from them. How releases are made and signed is in [docs/releasing.md](docs/releasing.md).

## License

Headroom is released under the [MIT License](LICENSE). It bundles the Geist typeface, which is under the [SIL Open Font License](Resources/Fonts/OFL.txt).

<sub>Claude is a trademark of Anthropic PBC. Headroom is not affiliated with, endorsed by, or sponsored by Anthropic.</sub>
