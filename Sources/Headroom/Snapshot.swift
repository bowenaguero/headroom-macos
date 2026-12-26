// SPDX-License-Identifier: MIT
//
// Debug builds only: renders the menu and the menu bar icon for fixed
// readings into PNGs, so a design change can be looked at without an
// account. Run with HEADROOM_SNAPSHOT_DIR=<dir> .build/debug/Headroom.
// The readme-*.png files are the ones in docs/ that the README shows.

#if DEBUG
import AppKit
import HeadroomCore
import SwiftUI

@MainActor
enum Snapshot {
    struct Scene {
        var name: String
        var usage: Usage
        var plan: String?
        /// Percent used, from the oldest sample to now.
        var climb: [Double]
        var historyKey: String
        var spanHours: Double
    }

    static func renderAll(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let now = Date()
        // Every section open, except where a picture is of the closed ones.
        let defaults = Preferences.shared.defaults
        let before = defaults.object(forKey: PrefKey.expandedSections)
        let open = MenuPart.serialize(Set(MenuPart.allCases))
        defaults.set(open, forKey: PrefKey.expandedSections)
        defer { defaults.set(before, forKey: PrefKey.expandedSections) }
        let monthStart = nextMonthStart(after: now).addingTimeInterval(-monthHours(endingAt: nextMonthStart(after: now)) * 3600)
        let monthElapsed = now.timeIntervalSince(monthStart) / 3600
        let scenes = [
            Scene(name: "monthly", usage: Usage(extra: ExtraUsage(used: 112.40, limit: 300, currency: "USD")),
                  plan: "enterprise", climb: [0, 5, 12, 17, 23, 31, 37.47], historyKey: "monthly", spanHours: monthElapsed),
            Scene(name: "monthly-hot", usage: Usage(extra: ExtraUsage(used: 246.10, limit: 300, currency: "USD")),
                  plan: "enterprise", climb: [0, 12, 25, 40, 58, 71, 82.03], historyKey: "monthly", spanHours: monthElapsed),
            Scene(name: "session", usage: Usage(session: UsageWindow(percent: 42, resetsAt: now.addingTimeInterval(2.3 * 3600)),
                                                weekly: UsageWindow(percent: 18, resetsAt: now.addingTimeInterval(3.2 * 86400))),
                  plan: "max", climb: [0, 9, 16, 25, 33, 42], historyKey: "session", spanHours: 2.7),
        ]
        var models: [(name: String, model: AppModel)] = []
        for scene in scenes {
            // Readings every few minutes (or hours, over a month) along the
            // climb, the way Headroom would have logged them.
            let history = sampleHistory(scene.climb, key: scene.historyKey, resetsAt: primaryWindow(scene.usage, now: now)?.resetsAt,
                                        spanHours: scene.spanHours, now: now)
            let model = AppModel(preview: UsageResult(usage: scene.usage, source: "Claude Code", plan: scene.plan), history: history)
            models.append((scene.name, model))
        }
        let busy = Usage(session: UsageWindow(percent: 93, resetsAt: now.addingTimeInterval(1.4 * 3600)),
                         weekly: UsageWindow(percent: 78, resetsAt: now.addingTimeInterval(2.1 * 86400)),
                         extra: ExtraUsage(used: 12.5, limit: 50, currency: "USD"))
        let offline = UsageError("The internet connection appears to be offline.")
        models += [
            ("busy", AppModel(preview: UsageResult(usage: busy, source: "Claude Code", plan: "max"), ledger: sampleLedger(now: now), sessions: sampleSessions(now: now),
                              problem: ServiceProblem(title: "Claude Code is having problems", detail: "Elevated errors for multiple models",
                                                      since: now.addingTimeInterval(-24 * 60)))),
            ("stale", AppModel(preview: UsageResult(usage: busy, source: "Claude Code", plan: "max"), error: offline)),
            ("offline", AppModel(preview: nil, error: offline)),
            ("sign-in", AppModel(preview: nil, error: UsageError("Log in to Claude Code, or add a claude.ai session key in Settings.", auth: true))),
            ("checking", AppModel(preview: nil)),
        ]
        for (name, model) in models {
            for scheme in [ColorScheme.light, .dark] {
                let view = VStack(spacing: 0) {
                    MenuBarStrip(model: model)
                    MenuView().environmentObject(model)
                }
                .environment(\.colorScheme, scheme)
                let suffix = scheme == .dark ? "dark" : "light"
                write(view, appearance: NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!,
                      to: dir.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
        // The menu bar in each state, one above the other.
        let states = sampleStates(now: now).map { AppModel(preview: UsageResult(usage: scenes[2].usage, source: "", plan: nil), sessions: [$0]) }
        for scheme in [ColorScheme.light, .dark] {
            let view = VStack(spacing: 0) { ForEach(states.indices, id: \.self) { MenuBarStrip(model: states[$0]) } }
                .frame(width: 360)
                .environment(\.colorScheme, scheme)
            write(view, appearance: NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!,
                  to: dir.appendingPathComponent("menu-bar-\(scheme == .dark ? "dark" : "light").png"))
        }
        renderWeekRing(to: dir, now: now)
        let model = AppModel(preview: nil)
        for page in SettingsView.Page.allCases {
            for scheme in [ColorScheme.light, .dark] {
                write(SettingsView(page: page, height: 1240).environmentObject(model).environment(\.colorScheme, scheme),
                      appearance: NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!,
                      to: dir.appendingPathComponent("settings-\(page.rawValue.lowercased())-\(scheme == .dark ? "dark" : "light").png"))
            }
        }
        renderReadme(to: dir, now: now)
        let page = UpdateClient.releasesPage
        let release = AppRelease(version: "9.9.9", page: page, download: page, sha256: "")
        for (name, state) in [("available", .available(release)), ("current", .current),
                              ("failed", .failed("Couldn’t find a public release on GitHub."))] as [(String, UpdateModel.State)] {
            let updates = UpdateModel()
            updates.state = state
            updates.canInstall = true
            let view = SettingsCard(title: "About") { UpdateRow(updates: updates) }
                .foregroundStyle(Theme.gray1000)
                .padding(28)
                .frame(width: 596)
                .background(Theme.background200)
                .environment(\.colorScheme, .light)
            write(view, appearance: NSAppearance(named: .aqua)!, to: dir.appendingPathComponent("update-\(name).png"))
        }
    }

    /// The menu bar with the week inside the session's ring, as each fills up,
    /// and with a problem on Claude's side.
    private static func renderWeekRing(to dir: URL, now: Date) {
        let defaults = Preferences.shared.defaults
        let before = defaults.object(forKey: PrefKey.panelWeekRing)
        defaults.set(true, forKey: PrefKey.panelWeekRing)
        defer { defaults.set(before, forKey: PrefKey.panelWeekRing) }
        let levels: [(session: Double, week: Double, problem: Bool)] = [(42, 18, false), (42, 81, false), (92, 40, false), (96, 97, true), (42, 18, true)]
        let bars = levels.map { level in
            AppModel(preview: UsageResult(usage: Usage(session: UsageWindow(percent: level.session, resetsAt: now.addingTimeInterval(7200)),
                                                       weekly: UsageWindow(percent: level.week, resetsAt: now.addingTimeInterval(2e5))),
                                          source: "", plan: nil),
                     problem: level.problem ? ServiceProblem(title: "Claude Code is down") : nil)
        }
        for scheme in [ColorScheme.light, .dark] {
            let view = VStack(spacing: 0) { ForEach(bars.indices, id: \.self) { MenuBarStrip(model: bars[$0]) } }
                .frame(width: 200)
                .environment(\.colorScheme, scheme)
            write(view, appearance: NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!,
                  to: dir.appendingPathComponent("week-ring-\(scheme == .dark ? "dark" : "light").png"), scale: 4)
        }
    }

    /// The README's pictures, drawn at 2x so they stay sharp on Retina displays.
    private static func renderReadme(to dir: URL, now: Date) {
        func reset(in hours: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(hours * 3600)) }
        let json: JSON = [
            "five_hour": ["utilization": 78, "resets_at": reset(in: 2.2)] as JSON,
            "seven_day": ["utilization": 46, "resets_at": reset(in: 80)] as JSON,
            "seven_day_opus": ["utilization": 76, "resets_at": reset(in: 80)] as JSON,
            "seven_day_fable": ["utilization": 61, "resets_at": reset(in: 80)] as JSON,
        ]
        guard var usage = try? parseUsage(json) else { return }
        let open = MenuPart.serialize(Set(MenuPart.allCases))
        usage.extra = ExtraUsage(used: 12.4, limit: 50, currency: "USD")
        let climb = (0...20).map { 78 * pow(Double($0) / 20, 1.6) }
        let menu = AppModel(preview: UsageResult(usage: usage, source: "Claude Code", plan: "max"),
                            history: sampleHistory(climb, key: "session", resetsAt: usage.session?.resetsAt, spanHours: 2.8, now: now),
                            ledger: readmeLedger(now: now),
                            sessions: [session("PreToolUse", tool: "Edit", now: now), session("Stop", folder: "docs", now: now, ago: 250, tokens: 61_000, cacheLeft: 55 * 60)])
        let signIn = AppModel(preview: nil, error: UsageError("Log in to Claude Code, or add a claude.ai session key in Settings.", auth: true))
        let calm = Usage(session: UsageWindow(percent: 42, resetsAt: now.addingTimeInterval(2.3 * 3600)))
        // Without the longest label, so the picture can stay narrow, and without idle.
        let states = sampleStates(now: now).filter { !["PreToolUse", "SessionStart"].contains($0.event) }.map {
            AppModel(preview: UsageResult(usage: calm, source: "", plan: nil), sessions: [$0])
        }
        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .dark ? "dark" : "light"
            let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!
            for (name, model, parts) in [("menu", menu, ""), ("menu-open", menu, open), ("signin", signIn, "")] {
                Preferences.shared.defaults.set(parts, forKey: PrefKey.expandedSections)
                write(MenuOnDesktop(model: model).environment(\.colorScheme, scheme), appearance: appearance,
                      to: dir.appendingPathComponent("readme-\(name)-\(suffix).png"), scale: 2)
            }
            Preferences.shared.defaults.set(open, forKey: PrefKey.expandedSections)
            let activity = VStack(spacing: 0) { ForEach(states.indices, id: \.self) { MenuBarStrip(model: states[$0]) } }
                .frame(width: 340)
                .environment(\.colorScheme, scheme)
            write(activity, appearance: appearance, to: dir.appendingPathComponent("readme-activity-\(suffix).png"), scale: 2)
        }
    }

    /// Readings along a climb, evenly spaced from its first value to its last.
    private static func sampleHistory(_ climb: [Double], key: String, resetsAt: Date?, spanHours: Double, now: Date) -> History {
        let count = 120
        var history = History()
        for i in 0...count {
            let f = Double(i) / Double(count)
            let x = f * Double(climb.count - 1)
            let lo = Int(x.rounded(.down)), hi = min(lo + 1, climb.count - 1)
            let p = climb[lo] + (climb[hi] - climb[lo]) * (x - Double(lo))
            let t = now.addingTimeInterval(-spanHours * 3600 * (1 - f))
            history = recordSample(history, key: key, window: UsageWindow(percent: p, resetsAt: resetsAt),
                                   lengthHours: 31 * 24, now: t).history
        }
        return history
    }

    /// A day of Claude Code use, mostly cached input as in real logs.
    private static func readmeLedger(now: Date) -> UsageLedger {
        var ledger = UsageLedger()
        let uses: [(project: String, model: String, input: Int, output: Int, cached: Int)] = [
            ("web-app", "claude-opus-5-6", 1_600_000, 310_000, 9_200_000),
            ("api", "claude-sonnet-5-6", 1_900_000, 260_000, 6_400_000),
            ("docs", "claude-sonnet-5-6", 500_000, 90_000, 1_300_000),
            ("scripts", "claude-haiku-5-5", 90_000, 30_000, 400_000),
        ]
        for (i, use) in uses.enumerated() {
            let line = """
            {"type":"assistant","timestamp":"\(ISO8601DateFormatter().string(from: now))","cwd":"/Users/me/\(use.project)",\
            "requestId":"r\(i)","message":{"id":"m\(i)","model":"\(use.model)",\
            "usage":{"input_tokens":\(use.input),"output_tokens":\(use.output),"cache_read_input_tokens":\(use.cached)}}}
            """
            if let event = parseLogLine(line) { ledger.add(folder: encodeProjectPath("/Users/me/\(use.project)"), event: event) }
        }
        return ledger
    }

    /// Claude Code use across a few projects today.
    static func sampleLedger(now: Date) -> UsageLedger {
        var ledger = UsageLedger()
        for (i, project) in [("web-app", 9e5), ("api", 5e5), ("docs", 1.6e5), ("scripts", 6e4), ("infra", 2e4)].enumerated() {
            let line = """
            {"type":"assistant","timestamp":"\(ISO8601DateFormatter().string(from: now))","cwd":"/Users/me/\(project.0)",\
            "requestId":"r\(i)","message":{"id":"m\(i)","model":"\(i % 2 == 0 ? "claude-opus-4-5" : "claude-sonnet-4-5")",\
            "usage":{"input_tokens":\(Int(project.1)),"output_tokens":\(Int(project.1 / 8))}}}
            """
            if let event = parseLogLine(line) { ledger.add(folder: encodeProjectPath("/Users/me/\(project.0)"), event: event) }
        }
        return ledger
    }

    private static func session(_ event: String, tool: String = "", detail: String = "", folder: String = "web-app",
                                now: Date, for seconds: Double = 72, ago: Double = 5,
                                tokens: Double = 148_000, cacheLeft: Double = 53 * 60) -> ActivitySession {
        let t = now.timeIntervalSince1970
        return ActivitySession(id: "\(event)-\(folder)", event: event, tool: tool, detail: detail, cwd: "/Users/me/\(folder)",
                               pid: 0, started: t - seconds, at: t - ago,
                               context: SessionContext(tokens: tokens, expiresAt: t + cacheLeft + 30, ttl: 3600))
    }

    /// Claude Code sessions in five different states.
    static func sampleSessions(now: Date) -> [ActivitySession] {
        [
            session("PermissionRequest", tool: "Bash", folder: "api", now: now, ago: 20, tokens: 212_000, cacheLeft: 4 * 60),
            session("PreToolUse", tool: "Edit", now: now),
            session("StopFailure", detail: "rate_limit", folder: "scripts", now: now, ago: 130),
            session("Stop", folder: "docs", now: now, ago: 250),
            session("SessionStart", folder: "infra", now: now),
        ]
    }

    static func sampleStates(now: Date) -> [ActivitySession] {
        [
            session("UserPromptSubmit", now: now, for: 8),
            session("PreToolUse", tool: "Bash", now: now),
            session("PreCompact", now: now),
            session("PermissionRequest", tool: "Bash", now: now),
            session("PermissionRequest", tool: "AskUserQuestion", now: now),
            session("Stop", now: now),
            session("StopFailure", detail: "rate_limit", now: now),
            session("SessionStart", now: now),
        ]
    }

    /// Draws a view through a real window, so AppKit-backed controls render.
    static func write<V: View>(_ view: V, appearance: NSAppearance, to url: URL, scale: CGFloat? = nil) {
        let host = NSHostingView(rootView: view)
        host.appearance = appearance
        let size = host.fittingSize
        let window = SnapshotWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.scale = scale
        window.appearance = appearance
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        host.display()
        // Without a scale, the screen's own.
        let rep = scale.map { scale in
            NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        } ?? host.bitmapImageRepForCachingDisplay(in: host.bounds)
        guard let rep else { return }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// A window that can claim a Retina screen, so text is drawn at that scale
/// on machines without one, such as CI.
private final class SnapshotWindow: NSWindow {
    var scale: CGFloat?
    override var backingScaleFactor: CGFloat { scale ?? super.backingScaleFactor }
}

/// The menu as it hangs below the menu bar, over a plain desktop.
private struct MenuOnDesktop: View {
    var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        VStack(spacing: 0) {
            MenuBarStrip(model: model)
            MenuView()
                .environmentObject(model)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.15)))
                .padding(EdgeInsets(top: 6, leading: 16, bottom: 16, trailing: 16))
        }
        .background(scheme == .dark ? Color(white: 0.24) : Color(white: 0.8))
        .fixedSize()
    }
}

/// A slice of menu bar with Headroom's icon at its right end.
private struct MenuBarStrip: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack {
            Spacer()
            StatusLabel(model: model, activity: model.activity, frames: model.activity.frames)
                .foregroundStyle(scheme == .dark ? .white : .black)
            Text(Date.now, style: .time)
                .font(.system(size: 13))
                .padding(.leading, 12)
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.92))
    }
}
#endif
