// SPDX-License-Identifier: MIT
//
// Settings, kept in UserDefaults under the same names as the GNOME
// extension's GSettings keys (camelCased). Views bind to them with
// @AppStorage; the model reads them through this class.

import Foundation
import HeadroomCore

enum PrefKey {
    static let authSource = "authSource"
    static let claudeConfigDir = "claudeConfigDir"
    static let organizationId = "organizationId"
    static let refreshInterval = "refreshInterval"
    static let adaptiveRefresh = "adaptiveRefresh"
    static let panelMode = "panelMode"
    static let panelLimit = "panelLimit"
    static let showRemaining = "showRemaining"
    static let showModels = "showModels"
    static let colorIndicator = "colorIndicator"
    static let notificationsEnabled = "notificationsEnabled"
    static let notifyThresholds = "notifyThresholds"
    static let notifyReset = "notifyReset"
    static let localAnalytics = "localAnalytics"
    static let localAnalyticsRange = "localAnalyticsRange"
    static let toggleMenuShortcut = "toggleMenuShortcut"
}

enum PanelMode: String, CaseIterable {
    case iconAndPercent = "icon-and-percent"
    case percent
    case icon

    var title: String {
        switch self {
        case .iconAndPercent: return "Ring and percentage"
        case .percent: return "Percentage only"
        case .icon: return "Ring only"
        }
    }
}

final class Preferences: UsageClientSettings, @unchecked Sendable {
    static let shared = Preferences()
    static let defaultThresholds = "75, 90, 95"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            PrefKey.authSource: AuthSource.auto.rawValue,
            PrefKey.claudeConfigDir: "",
            PrefKey.organizationId: "",
            PrefKey.refreshInterval: 300,
            PrefKey.adaptiveRefresh: true,
            PrefKey.panelMode: PanelMode.iconAndPercent.rawValue,
            PrefKey.panelLimit: autoPanelLimit,
            PrefKey.showRemaining: false,
            PrefKey.showModels: true,
            PrefKey.colorIndicator: true,
            PrefKey.notificationsEnabled: true,
            PrefKey.notifyThresholds: Preferences.defaultThresholds,
            PrefKey.notifyReset: true,
            PrefKey.localAnalytics: true,
            PrefKey.localAnalyticsRange: LocalRange.today.rawValue,
            PrefKey.toggleMenuShortcut: "",
        ])
    }

    var authSource: AuthSource {
        AuthSource(rawValue: defaults.string(forKey: PrefKey.authSource) ?? "") ?? .auto
    }

    var claudeConfigDir: String { defaults.string(forKey: PrefKey.claudeConfigDir) ?? "" }

    var organizationId: String {
        get { defaults.string(forKey: PrefKey.organizationId) ?? "" }
        set { defaults.set(newValue, forKey: PrefKey.organizationId) }
    }

    var refreshInterval: Double {
        min(Polling.maxInterval, max(Polling.minInterval, defaults.double(forKey: PrefKey.refreshInterval)))
    }

    var adaptiveRefresh: Bool { defaults.bool(forKey: PrefKey.adaptiveRefresh) }
    var panelMode: PanelMode { PanelMode(rawValue: defaults.string(forKey: PrefKey.panelMode) ?? "") ?? .iconAndPercent }

    var panelLimit: String {
        get { defaults.string(forKey: PrefKey.panelLimit) ?? autoPanelLimit }
        set { defaults.set(newValue, forKey: PrefKey.panelLimit) }
    }

    var showRemaining: Bool { defaults.bool(forKey: PrefKey.showRemaining) }
    var showModels: Bool { defaults.bool(forKey: PrefKey.showModels) }
    var colorIndicator: Bool { defaults.bool(forKey: PrefKey.colorIndicator) }
    var notificationsEnabled: Bool { defaults.bool(forKey: PrefKey.notificationsEnabled) }
    var notifyReset: Bool { defaults.bool(forKey: PrefKey.notifyReset) }
    var localAnalytics: Bool { defaults.bool(forKey: PrefKey.localAnalytics) }

    var localRange: LocalRange {
        get { LocalRange(rawValue: defaults.string(forKey: PrefKey.localAnalyticsRange) ?? "") ?? .today }
        set { defaults.set(newValue.rawValue, forKey: PrefKey.localAnalyticsRange) }
    }

    var toggleMenuShortcut: Shortcut? { Shortcut(serialized: defaults.string(forKey: PrefKey.toggleMenuShortcut) ?? "") }

    var thresholds: [Int] { Preferences.parseThresholds(defaults.string(forKey: PrefKey.notifyThresholds) ?? "") }

    /// "75, 90, 95" -> [75, 90, 95]; anything outside 1-100 is dropped.
    static func parseThresholds(_ text: String) -> [Int] {
        let values = text.split(whereSeparator: { $0 == "," || $0 == " " })
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")) }
            .filter { (1...100).contains($0) }
        return Array(Set(values)).sorted()
    }
}
