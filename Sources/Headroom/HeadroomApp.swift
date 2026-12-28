// SPDX-License-Identifier: MIT
//
// Headroom for macOS: your Claude usage limits in the menu bar.

import AppKit
import HeadroomCore
import SwiftUI

@main
struct HeadroomApp: App {
    @StateObject private var model = Self.makeModel()

    init() {
        // A menu bar app: no Dock icon, even when run outside the bundle.
        NSApplication.shared.setActivationPolicy(.accessory)
        GeistFonts.register()
        #if DEBUG
        if let dir = ProcessInfo.processInfo.environment["HEADROOM_SNAPSHOT_DIR"] {
            Snapshot.renderAll(to: URL(fileURLWithPath: dir))
            exit(0)
        }
        if MenuCheck.isOn {
            setvbuf(stdout, nil, _IOLBF, 0)
            Task { @MainActor in await MenuCheck.run() }
        }
        #endif
    }

    @MainActor
    private static func makeModel() -> AppModel {
        #if DEBUG
        if MenuCheck.isOn { return MenuCheck.model() }
        #endif
        return AppModel()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(model)
        } label: {
            StatusLabel(model: model, activity: model.activity, frames: model.activity.frames)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

/// The icon in the menu bar: what Claude Code is doing, if anything, and the
/// limit picked in Settings, as a ring and a percentage.
struct StatusLabel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var activity: ActivityModel
    @ObservedObject var frames: ActivityFrames
    @AppStorage(PrefKey.panelMode) private var panelMode = PanelMode.iconAndPercent.rawValue
    @AppStorage(PrefKey.panelWeekRing) private var weekRing = false
    @AppStorage(PrefKey.showRemaining) private var showRemaining = false
    @AppStorage(PrefKey.colorIndicator) private var colors = true
    @AppStorage(PrefKey.activityLabels) private var activityLabels = true
    @AppStorage(PrefKey.activityMotion) private var motion = ActivityMotion.orbit.rawValue

    var body: some View {
        let mode = PanelMode(rawValue: panelMode) ?? .iconAndPercent
        let choice = model.panelChoice
        let text: String? = {
            guard mode != .icon else { return nil }
            guard let choice else { return model.error != nil ? "!" : "–" }
            let value = formatPercent(choice.percent, showRemaining: showRemaining)
            return choice.tag.isEmpty ? value : "\(choice.tag) \(value)"
        }()
        let color = (colors && choice != nil) ? Theme.menuBar(choice!.percent) : nil
        let week = weekRing && mode != .percent ? model.innerWeek : nil
        let doing = activity.top.map { top in
            StatusItemImage.Activity(
                strokes: activityStrokes(top.kind, motion: ActivityMotion(rawValue: motion) ?? .orbit, phase: frames.phase),
                text: activityLabels ? top.label : nil,
                time: activityLabels ? top.panelTime : nil,
                color: top.kind == .attention ? Theme.menuBarAttention : nil)
        }
        let image = StatusItemImage.make(fraction: choice.map { $0.percent / 100 }, text: text, color: color,
                                         showRing: mode != .percent,
                                         inner: week.map { ($0.percent / 100, colors ? Theme.menuBar($0.percent) : nil) },
                                         problem: model.problem != nil, activity: doing)
        Image(nsImage: image)
            .accessibilityLabel([
                activity.top.map { "Claude Code: \($0.label)" },
                choice.map { "Claude \($0.label.lowercased()) usage \(Int($0.percent.rounded())) percent" } ?? "Headroom",
                week.map { "weekly \(Int($0.percent.rounded())) percent" },
                model.problem?.title,
            ].compactMap { $0 }.joined(separator: ", "))
    }
}
