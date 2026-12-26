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
    static let panelWeekRing = "panelWeekRing"
    static let statusCheck = "statusCheck"
    static let showRemaining = "showRemaining"
    static let showModels = "showModels"
    static let colorIndicator = "colorIndicator"
    static let notificationsEnabled = "notificationsEnabled"
    static let notifyThresholds = "notifyThresholds"
    static let notifyReset = "notifyReset"
    static let localAnalytics = "localAnalytics"
    static let localAnalyticsRange = "localAnalyticsRange"
    static let expandedSections = "expandedSections"
    static let activityEnabled = "activityEnabled"
    static let activityLabels = "activityLabels"
    static let activityMotion = "activityMotion"
    static let activityOffer = "activityOffer"
    static let activityFolder = "activityFolder"
    static let scrollToSwitch = "scrollToSwitch"
    static let middleClickRefresh = "middleClickRefresh"
    static let toggleMenuShortcut = "toggleMenuShortcut"
}

/// The parts of the menu that open and close. The open ones are kept as a
/// comma-separated list; the rest show only their title and a summary.
enum MenuPart: String, CaseIterable {
    case sessions, weekly, extra, projects

    static func parse(_ text: String) -> Set<MenuPart> {
        Set(text.split(separator: ",").compactMap { MenuPart(rawValue: String($0)) })
    }

    static func serialize(_ parts: Set<MenuPart>) -> String {
        allCases.filter(parts.contains).map(\.rawValue).joined(separator: ",")
    }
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
            PrefKey.panelWeekRing: false,
            PrefKey.statusCheck: true,
            PrefKey.showRemaining: false,
            PrefKey.showModels: true,
            PrefKey.colorIndicator: true,
            PrefKey.notificationsEnabled: true,
            PrefKey.notifyThresholds: Preferences.defaultThresholds,
            PrefKey.notifyReset: true,
            PrefKey.localAnalytics: true,
            PrefKey.localAnalyticsRange: LocalRange.today.rawValue,
            PrefKey.expandedSections: "",
            PrefKey.activityEnabled: false,
            PrefKey.activityLabels: true,
            PrefKey.activityMotion: ActivityMotion.orbit.rawValue,
            PrefKey.activityOffer: true,
            PrefKey.activityFolder: "",
            PrefKey.scrollToSwitch: true,
            PrefKey.middleClickRefresh: true,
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
    var scrollToSwitch: Bool { defaults.bool(forKey: PrefKey.scrollToSwitch) }
    var middleClickRefresh: Bool { defaults.bool(forKey: PrefKey.middleClickRefresh) }
    var statusCheck: Bool { defaults.bool(forKey: PrefKey.statusCheck) }
    var localAnalytics: Bool { defaults.bool(forKey: PrefKey.localAnalytics) }

    var localRange: LocalRange {
        get { LocalRange(rawValue: defaults.string(forKey: PrefKey.localAnalyticsRange) ?? "") ?? .today }
        set { defaults.set(newValue.rawValue, forKey: PrefKey.localAnalyticsRange) }
    }

    var activityEnabled: Bool {
        get { defaults.bool(forKey: PrefKey.activityEnabled) }
        set { defaults.set(newValue, forKey: PrefKey.activityEnabled) }
    }

    var activityMotion: ActivityMotion { ActivityMotion(rawValue: defaults.string(forKey: PrefKey.activityMotion) ?? "") ?? .orbit }

    /// The Claude Code folder whose settings have Headroom's hooks, or "".
    var activityFolder: String {
        get { defaults.string(forKey: PrefKey.activityFolder) ?? "" }
        set { defaults.set(newValue, forKey: PrefKey.activityFolder) }
    }

    var toggleMenuShortcut: Shortcut? { Shortcut(serialized: defaults.string(forKey: PrefKey.toggleMenuShortcut) ?? "") }

    /// The saved thresholds. The settings only save valid ones; anything else
    /// (an older version saved text as typed) falls back to the defaults.
    var thresholds: [Int] {
        parseThresholds(defaults.string(forKey: PrefKey.notifyThresholds) ?? "")
            ?? parseThresholds(Preferences.defaultThresholds)!
    }
}
