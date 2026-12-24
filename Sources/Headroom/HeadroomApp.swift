// SPDX-License-Identifier: MIT
//
// Headroom for macOS: your Claude usage limits in the menu bar.

import AppKit
import HeadroomCore
import SwiftUI

@main
struct HeadroomApp: App {
    @StateObject private var model = AppModel()

    init() {
        // A menu bar app: no Dock icon, even when run outside the bundle.
        NSApplication.shared.setActivationPolicy(.accessory)
        GeistFonts.register()
        #if DEBUG
        if let dir = ProcessInfo.processInfo.environment["HEADROOM_SNAPSHOT_DIR"] {
            Snapshot.renderAll(to: URL(fileURLWithPath: dir))
            exit(0)
        }
        #endif
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environmentObject(model)
        } label: {
            StatusLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

/// The icon in the menu bar: the limit picked in Settings, as a ring and a percentage.
struct StatusLabel: View {
    @ObservedObject var model: AppModel
    @AppStorage(PrefKey.panelMode) private var panelMode = PanelMode.iconAndPercent.rawValue
    @AppStorage(PrefKey.showRemaining) private var showRemaining = false
    @AppStorage(PrefKey.colorIndicator) private var colors = true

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
        let image = StatusItemImage.make(fraction: choice.map { $0.percent / 100 }, text: text, color: color,
                                         showRing: mode != .percent)
        Image(nsImage: image)
            .accessibilityLabel(choice.map { "Claude \($0.label.lowercased()) usage \(Int($0.percent.rounded())) percent" } ?? "Headroom")
    }
}
