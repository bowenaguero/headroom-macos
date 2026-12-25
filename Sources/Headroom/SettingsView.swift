// SPDX-License-Identifier: MIT
//
// The Settings window: General, Alerts and Account, as in the GNOME
// extension's preferences.

import AppKit
import HeadroomCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    enum Page: String, CaseIterable {
        case general = "General", alerts = "Alerts", account = "Account"

        var symbol: String {
            switch self {
            case .general: return "wrench.and.screwdriver.fill"
            case .alerts: return "bell"
            case .account: return "person.2.fill"
            }
        }
    }

    @State var page = Page.general
    var height: CGFloat = 640

    var body: some View {
        VStack(spacing: 0) {
            tabs
            ScrollView {
                Group {
                    switch page {
                    case .general: GeneralSettings()
                    case .alerts: AlertSettings()
                    case .account: AccountSettings()
                    }
                }
                .padding(28)
            }
        }
        .frame(width: 596, height: height)
        .foregroundStyle(Theme.gray1000)
        .background(Theme.background200)
        .onAppear { NSApp.activate(ignoringOtherApps: true) }
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            ForEach(Page.allCases, id: \.self) { item in
                let on = item == page
                Button {
                    page = item
                } label: {
                    Label(item.rawValue, systemImage: item.symbol)
                        .font(.geist(14, .medium))
                        .frame(width: 116, height: 32)
                        .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(on ? Theme.gray200 : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .background(alignment: .bottom) { Rule() }
        .background(Theme.background100)
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(PrefKey.panelMode) private var panelMode = PanelMode.iconAndPercent.rawValue
    @AppStorage(PrefKey.panelLimit) private var panelLimit = autoPanelLimit
    @AppStorage(PrefKey.panelWeekRing) private var weekRing = false
    @AppStorage(PrefKey.statusCheck) private var statusCheck = true
    @AppStorage(PrefKey.showRemaining) private var showRemaining = false
    @AppStorage(PrefKey.colorIndicator) private var colorIndicator = true
    @AppStorage(PrefKey.showModels) private var showModels = true
    @AppStorage(PrefKey.localAnalytics) private var localAnalytics = true
    @AppStorage(PrefKey.localAnalyticsRange) private var localRange = LocalRange.today.rawValue
    @AppStorage(PrefKey.scrollToSwitch) private var scrollToSwitch = true
    @AppStorage(PrefKey.middleClickRefresh) private var middleClickRefresh = true
    @AppStorage(PrefKey.toggleMenuShortcut) private var shortcut = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(spacing: 32) {
            SettingsCard(title: "Menu bar") {
                SettingsRow(title: "Style", first: true) {
                    GeistSelect(title: "Style", selection: $panelMode, options: PanelMode.allCases.map { ($0.rawValue, $0.title) })
                }
                SettingsRow(title: "Limit", help: "Automatic shows the session") {
                    GeistSelect(title: "Limit", selection: $panelLimit, options: panelLimitOptions().map { ($0.value, $0.title) })
                }
                SettingsRow(title: "Week inside the ring", help: "A second ring for the weekly limit, while the menu bar shows the session") {
                    GeistSwitch(title: "Week inside the ring", isOn: $weekRing)
                        .disabled(panelMode == PanelMode.percent.rawValue)
                        .opacity(panelMode == PanelMode.percent.rawValue ? 0.5 : 1)
                }
                SettingsRow(title: "Show what’s left", help: "Count down from 100% instead of up from 0%") {
                    GeistSwitch(title: "Show what’s left", isOn: $showRemaining)
                }
                SettingsRow(title: "Warning colors", help: "Turn amber, orange and red from 75%, here and in the menu") {
                    GeistSwitch(title: "Warning colors", isOn: $colorIndicator)
                }
                SettingsRow(title: "Claude Code problems", help: "Show when Claude’s status page, status.claude.com, reports one") {
                    GeistSwitch(title: "Claude Code problems", isOn: $statusCheck)
                        .onChange(of: statusCheck) { _ in model.statusSettingChanged() }
                }
            }
            ActivitySettings(activity: model.activity)
            SettingsCard(title: "Menu") {
                SettingsRow(title: "Per-model limits", help: "List the weekly limit of each model under the weekly total", first: true) {
                    GeistSwitch(title: "Per-model limits", isOn: $showModels)
                }
                SettingsRow(title: "Claude Code usage",
                            help: "Tokens and estimated cost by project, read from Claude Code’s logs. Only counts and names are kept, and nothing leaves this Mac") {
                    GeistSwitch(title: "Claude Code usage", isOn: $localAnalytics)
                        .onChange(of: localAnalytics) { on in if on { model.scanLocal() } }
                }
                SettingsRow(title: "Claude Code period") {
                    GeistSegments(title: "Claude Code period", selection: $localRange,
                                  options: [(LocalRange.today.rawValue, "Today"), (LocalRange.week.rawValue, "Last 7 days")])
                        .disabled(!localAnalytics)
                        .opacity(localAnalytics ? 1 : 0.5)
                }
            }
            SettingsCard(title: "Shortcuts") {
                SettingsRow(title: "Scroll to switch limits",
                            help: "Scroll over the icon to show the session, weekly or a per-model limit", first: true) {
                    GeistSwitch(title: "Scroll to switch limits", isOn: $scrollToSwitch)
                }
                SettingsRow(title: "Middle-click to refresh", help: "Check your usage now without opening the menu") {
                    GeistSwitch(title: "Middle-click to refresh", isOn: $middleClickRefresh)
                }
                SettingsRow(title: "Open the menu", help: "Keyboard shortcut, from anywhere") {
                    ShortcutRecorder(shortcut: $shortcut)
                }
            }
            SettingsCard(title: "Startup") {
                SettingsRow(title: "Open at login", first: true) {
                    GeistSwitch(title: "Open at login", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { on in
                            do {
                                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                                loginError = nil
                            } catch {
                                loginError = error.localizedDescription
                            }
                        }
                }
                if let loginError {
                    SettingsHelp(text: loginError, isError: true)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
            }
            SettingsCard(title: "About") {
                UpdateRow(updates: model.updates)
            }
        }
    }
}

/// What Claude Code is doing, in the menu bar and the menu.
struct ActivitySettings: View {
    @ObservedObject var activity: ActivityModel
    @AppStorage(PrefKey.activityEnabled) private var enabled = false
    @AppStorage(PrefKey.activityLabels) private var labels = true
    @AppStorage(PrefKey.activityMotion) private var motion = ActivityMotion.orbit.rawValue

    var body: some View {
        SettingsCard(title: "Claude activity",
                     help: "See when Claude Code is working, done or needs you. This adds hooks to Claude Code’s settings that note each session’s state on this Mac, never your prompts or code. Turning it off removes them.") {
            SettingsRow(title: "Show Claude activity", first: true) {
                GeistSwitch(title: "Show Claude activity", isOn: $enabled)
                    .onChange(of: enabled) { _ in activity.sync() }
            }
            if let problem = activity.problem {
                SettingsHelp(text: problem, isError: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            Group {
                SettingsRow(title: "Label and timer", help: "Show “Editing 1m 12s” in the menu bar, not only the animation") {
                    GeistSwitch(title: "Label and timer", isOn: $labels)
                }
                SettingsRow(title: "Animation") {
                    // It plays next to its name, which alone says little.
                    HStack(spacing: 8) {
                        ActivityIcon(kind: .working, motion: ActivityMotion(rawValue: motion) ?? .orbit)
                        GeistSelect(title: "Animation", selection: $motion, options: ActivityMotion.allCases.map { ($0.rawValue, $0.title) })
                    }
                    .onChange(of: motion) { _ in activity.render() }
                    .opacity(enabled ? 1 : 0.5)
                }
            }
            .disabled(!enabled)
        }
    }
}

/// The running version, and a button that looks for a newer one.
struct UpdateRow: View {
    @ObservedObject var updates: UpdateModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        SettingsRow(title: "Version \(UpdateModel.version)", help: help, first: true) {
            HStack(spacing: 8) {
                if let page {
                    Button("Release page ↗") { openURL(page) }
                        .buttonStyle(GeistButtonStyle(kind: .link))
                        .accessibilityAddTraits(.isLink)
                }
                button
            }
            .fixedSize()
        }
    }

    private var help: String {
        switch updates.state {
        case .idle: return "Asks GitHub for a newer version, only when you press the button"
        case .checking: return "Checking…"
        case .current: return "You’re up to date"
        case .available(let release):
            let found = "Version \(release.version) is available"
            return updates.canInstall ? found : "\(found). To update it here, move Headroom to Applications and open it from there"
        case .installing(let release): return "Installing version \(release.version)…"
        case .failed(let message): return message
        }
    }

    private var page: URL? {
        switch updates.state {
        case .available(let release): return release.page
        case .failed: return UpdateClient.releasesPage
        default: return nil
        }
    }

    @ViewBuilder
    private var button: some View {
        switch updates.state {
        case .idle, .checking, .current, .failed:
            Button(isFailed ? "Try again" : "Check for updates") { updates.check() }
                .buttonStyle(GeistButtonStyle())
                .disabled(isChecking)
        case .available(let release):
            if updates.canInstall {
                Button("Update and restart") { updates.install(release) }
                    .buttonStyle(GeistButtonStyle(kind: .primary))
            }
        case .installing:
            Button("Update and restart") {}
                .buttonStyle(GeistButtonStyle())
                .disabled(true)
        }
    }

    private var isFailed: Bool { if case .failed = updates.state { return true } else { return false } }
    private var isChecking: Bool { if case .checking = updates.state { return true } else { return false } }
}

struct AlertSettings: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(PrefKey.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(PrefKey.notifyThresholds) private var thresholds = Preferences.defaultThresholds
    @AppStorage(PrefKey.notifyReset) private var notifyReset = true
    /// What is typed in the field; saved only once it is valid.
    @State private var draft = Preferences.shared.thresholds.map(String.init).joined(separator: ", ")

    var body: some View {
        SettingsCard(title: "Notifications", help: "For the session and the weekly limit. Each alert fires once per climb.") {
            SettingsRow(title: "Usage alerts", help: "Notify as usage crosses each threshold", first: true) {
                GeistSwitch(title: "Usage alerts", isOn: $notificationsEnabled)
                    .onChange(of: notificationsEnabled) { _ in model.requestNotifications() }
            }
            SettingsField(title: "Thresholds, in percent", text: $draft, prompt: Preferences.defaultThresholds)
                .disabled(!notificationsEnabled)
                .onChange(of: draft) { text in
                    if parseThresholds(text) != nil { thresholds = text }
                }
            if parseThresholds(draft) == nil {
                SettingsHelp(text: "Enter whole numbers from 1 to 100, separated by commas.", isError: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            SettingsRow(title: "Fresh-again alerts", help: "Notify when a limit resets after you passed the lowest threshold") {
                GeistSwitch(title: "Fresh-again alerts", isOn: $notifyReset)
                    .disabled(!notificationsEnabled)
            }
        }
    }
}

struct AccountSettings: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(PrefKey.authSource) private var authSource = AuthSource.auto.rawValue
    @AppStorage(PrefKey.claudeConfigDir) private var configDir = ""
    @AppStorage(PrefKey.refreshInterval) private var refreshInterval = 300.0
    @AppStorage(PrefKey.adaptiveRefresh) private var adaptive = true
    @State private var keyInput = ""
    @State private var showKey = false
    @State private var hasKey = KeychainCredentialStore.shared.hasSessionKey()
    @State private var keyError: String?

    private var minutes: Int { Int(refreshInterval / 60) }

    var body: some View {
        VStack(spacing: 32) {
            SettingsCard(title: "Sign in",
                         help: "Automatic uses your Claude Code login when there is one, and a claude.ai session key otherwise.") {
                SettingsRow(title: "Sign in with", first: true) {
                    GeistSelect(title: "Sign in with", selection: $authSource, options: [
                        (AuthSource.auto.rawValue, "Automatic"),
                        (AuthSource.claudeCode.rawValue, "Claude Code login"),
                        (AuthSource.sessionKey.rawValue, "claude.ai session key"),
                    ])
                    .onChange(of: authSource) { _ in model.settingsChanged(signIn: true) }
                }
            }
            SettingsCard(title: "Claude Code",
                         help: "Headroom reads your login from the Keychain, or from .credentials.json in this folder, and never changes it. Leave it blank for ~/.claude.") {
                SettingsField(title: "Claude Code folder", text: $configDir, prompt: "~/.claude", first: true) {
                    model.settingsChanged(signIn: true)
                }
            }
            SettingsCard(title: "claude.ai session key",
                         help: "Sign in at claude.ai, open the browser’s developer tools, and copy the value of the “sessionKey” cookie. The key is kept in your Keychain. Treat it like a password.") {
                if hasKey {
                    SettingsRow(title: "Session key", help: "Saved in your Keychain", first: true) {
                        Button("Remove", role: .destructive) { removeKey() }
                            .buttonStyle(GeistButtonStyle())
                    }
                } else {
                    SettingsField(title: "Session key", text: $keyInput, prompt: "sk-ant-…", first: true, secure: !showKey, onSubmit: saveKey) {
                        Button { showKey.toggle() } label: { Image(systemName: showKey ? "eye.slash" : "eye") }
                            .buttonStyle(GeistButtonStyle(kind: .icon))
                            .accessibilityLabel(showKey ? "Hide the key" : "Show the key")
                        if !keyInput.trimmingCharacters(in: .whitespaces).isEmpty {
                            Button("Save") { saveKey() }
                                .buttonStyle(GeistButtonStyle(kind: .primary))
                        }
                    }
                }
                if let keyError {
                    SettingsHelp(text: keyError, isError: true)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
            }
            SettingsCard(title: "Checking",
                         help: "After a failed check Headroom waits longer each time, and it waits out a rate limit from Claude.") {
                SettingsRow(title: "Check every", help: "Time between checks, at the normal pace", first: true) {
                    GeistStepper(title: "Check every", value: $refreshInterval,
                                 range: Polling.minInterval...Polling.maxInterval, step: 60, label: "\(minutes) min")
                        .onChange(of: refreshInterval) { _ in model.settingsChanged(signIn: false) }
                }
                SettingsRow(title: "Adapt to activity",
                            help: "Check up to 4× as often near a limit or while usage climbs, and up to 4× less often when nothing changes or you’re away. Never more than once a minute") {
                    GeistSwitch(title: "Adapt to activity", isOn: $adaptive)
                        .onChange(of: adaptive) { _ in model.settingsChanged(signIn: false) }
                }
            }
        }
    }

    private func saveKey() {
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        guard key.hasPrefix("sk-ant-") else {
            keyError = "Session keys start with “sk-ant-”."
            return
        }
        do {
            try KeychainCredentialStore.shared.saveSessionKey(key)
            Preferences.shared.organizationId = ""
            keyInput = ""
            keyError = nil
            hasKey = true
            model.settingsChanged(signIn: true)
        } catch {
            keyError = error.localizedDescription
        }
    }

    private func removeKey() {
        do {
            try KeychainCredentialStore.shared.deleteSessionKey()
            Preferences.shared.organizationId = ""
            keyError = nil
            hasKey = false
            model.settingsChanged(signIn: true)
        } catch {
            keyError = error.localizedDescription
        }
    }
}
