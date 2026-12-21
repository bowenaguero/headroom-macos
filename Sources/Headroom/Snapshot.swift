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
                  plan: "enterprise", climb: [0, 6, 11, 19, 24, 30, 37.47], historyKey: "monthly", spanHours: monthElapsed),
            Scene(name: "monthly-hot", usage: Usage(extra: ExtraUsage(used: 246.10, limit: 300, currency: "USD")),
                  plan: "enterprise", climb: [0, 12, 25, 40, 58, 71, 82.03], historyKey: "monthly", spanHours: monthElapsed),
            Scene(name: "session", usage: Usage(session: UsageWindow(percent: 42, resetsAt: now.addingTimeInterval(2.3 * 3600)),
                                                weekly: UsageWindow(percent: 18, resetsAt: now.addingTimeInterval(3.2 * 86400))),
                  plan: "max", climb: [0, 9, 16, 25, 33, 42], historyKey: "session", spanHours: 2.7),
        ]
        for scene in scenes {
            // Readings spread over the window, then a few in the last half
            // hour so there is a recent rate.
            let last = scene.climb.last!
            let steps = Double(scene.climb.count - 1)
            var readings = scene.climb.dropLast().enumerated().map { i, p in
                (now.addingTimeInterval(-scene.spanHours * 3600 * (1 - Double(i) / steps)), p)
            }
            let recent = scene.historyKey == "session" ? 1.5 : 0.08
            readings += [(now.addingTimeInterval(-1500), last - 2 * recent), (now.addingTimeInterval(-750), last - recent), (now, last)]
            let resetsAt = primaryWindow(scene.usage, now: now)?.resetsAt
            var history = History()
            for (t, p) in readings {
                history = recordSample(history, key: scene.historyKey, window: UsageWindow(percent: p, resetsAt: resetsAt),
                                       lengthHours: 31 * 24, now: t).history
            }
            let model = AppModel(preview: UsageResult(usage: scene.usage, source: "Claude Code", plan: scene.plan), history: history)
            for scheme in [ColorScheme.light, .dark] {
                let view = VStack(spacing: 0) {
                    MenuBarStrip(model: model)
                    MenuView().environmentObject(model)
                        .background(Color(nsColor: .windowBackgroundColor))
                }
                .environment(\.colorScheme, scheme)
                let suffix = scheme == .dark ? "dark" : "light"
                write(view, appearance: NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)!,
                      to: dir.appendingPathComponent("\(scene.name)-\(suffix).png"))
            }
        }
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
