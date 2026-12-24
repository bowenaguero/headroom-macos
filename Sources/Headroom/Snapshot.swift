// SPDX-License-Identifier: MIT
//
// Debug builds only: renders the menu and the menu bar icon for fixed
// readings into PNGs, so a design change can be looked at without an
// account. Run with HEADROOM_SNAPSHOT_DIR=<dir> .build/debug/Headroom.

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
            let resetsAt = primaryWindow(scene.usage, now: now)?.resetsAt
            let count = 120
            var history = History()
            for i in 0...count {
                let f = Double(i) / Double(count)
                let x = f * Double(scene.climb.count - 1)
                let lo = Int(x.rounded(.down)), hi = min(lo + 1, scene.climb.count - 1)
                let p = scene.climb[lo] + (scene.climb[hi] - scene.climb[lo]) * (x - Double(lo))
                let t = now.addingTimeInterval(-scene.spanHours * 3600 * (1 - f))
                history = recordSample(history, key: scene.historyKey, window: UsageWindow(percent: p, resetsAt: resetsAt),
                                       lengthHours: 31 * 24, now: t).history
            }
            let model = AppModel(preview: UsageResult(usage: scene.usage, source: "Claude Code", plan: scene.plan), history: history)
            models.append((scene.name, model))
        }
        let busy = Usage(session: UsageWindow(percent: 93, resetsAt: now.addingTimeInterval(1.4 * 3600)),
                         weekly: UsageWindow(percent: 78, resetsAt: now.addingTimeInterval(2.1 * 86400)),
                         extra: ExtraUsage(used: 12.5, limit: 50, currency: "USD"))
        let offline = UsageError("The internet connection appears to be offline.")
        models += [
            ("busy", AppModel(preview: UsageResult(usage: busy, source: "Claude Code", plan: "max"), ledger: sampleLedger(now: now))),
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
        let model = AppModel(preview: nil)
        for page in SettingsView.Page.allCases {
            for scheme in [ColorScheme.light, .dark] {
                write(SettingsView(page: page, height: 980).environmentObject(model).environment(\.colorScheme, scheme),
                      appearance: NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!,
                      to: dir.appendingPathComponent("settings-\(page.rawValue.lowercased())-\(scheme == .dark ? "dark" : "light").png"))
            }
        }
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

    /// Draws a view through a real window, so AppKit-backed controls render.
    static func write<V: View>(_ view: V, appearance: NSAppearance, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.appearance = appearance
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        host.display()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// A slice of menu bar with Headroom's icon at its right end.
private struct MenuBarStrip: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack {
            Spacer()
            StatusLabel(model: model)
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
