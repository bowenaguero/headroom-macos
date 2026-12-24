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
    }

    @State var page = Page.general

    var body: some View {
        VStack(spacing: 0) {
            tabs
            Group {
                switch page {
                case .general: GeneralSettings()
                case .alerts: AlertSettings()
                case .account: AccountSettings()
                }
            }
            .padding(24)
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Theme.gray1000)
        .background(Theme.background200)
        .onAppear { NSApp.activate(ignoringOtherApps: true) }
    }

    /// Tabs, with a line under the open one.
    private var tabs: some View {
        HStack(spacing: 24) {
            ForEach(Page.allCases, id: \.self) { item in
                let on = item == page
                Button {
                    page = item
                } label: {
                    Text(item.rawValue)
                        .font(.geist(14, on ? .medium : .regular))
                        .foregroundStyle(on ? Theme.gray1000 : Theme.gray900)
                        .frame(height: 44)
                        .overlay(alignment: .bottom) { if on { Theme.gray1000.frame(height: 2) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .background(alignment: .bottom) { Rule() }
        .background(Theme.background100)
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(PrefKey.panelMode) private var panelMode = PanelMode.iconAndPercent.rawValue
    @AppStorage(PrefKey.panelLimit) private var panelLimit = autoPanelLimit
    @AppStorage(PrefKey.showRemaining) private var showRemaining = false
    @AppStorage(PrefKey.colorIndicator) private var colorIndicator = true
    @AppStorage(PrefKey.showModels) private var showModels = true
    @AppStorage(PrefKey.localAnalytics) private var localAnalytics = true
    @AppStorage(PrefKey.localAnalyticsRange) private var localRange = LocalRange.today.rawValue
    @AppStorage(PrefKey.toggleMenuShortcut) private var shortcut = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(spacing: 24) {
            SettingsCard(title: "Menu bar") {
                SettingsRow(title: "Style", first: true) {
                    GeistSelect(title: "Style", selection: $panelMode, options: PanelMode.allCases.map { ($0.rawValue, $0.title) })
                }
                SettingsRow(title: "Limit") {
                    GeistSelect(title: "Limit", selection: $panelLimit, options: panelLimitOptions().map { ($0.value, $0.title) })
                }
                SettingsRow(title: "Show what’s left") {
                    GeistSwitch(title: "Show what’s left", isOn: $showRemaining)
                }
                SettingsRow(title: "Warning colors") {
                    GeistSwitch(title: "Warning colors", isOn: $colorIndicator)
                }
            }
            SettingsCard(title: "Menu") {
                SettingsRow(title: "Per-model limits", first: true) {
                    GeistSwitch(title: "Per-model limits", isOn: $showModels)
                }
                SettingsRow(title: "Claude Code usage by project") {
                    GeistSwitch(title: "Claude Code usage by project", isOn: $localAnalytics)
                        .onChange(of: localAnalytics) { on in if on { model.scanLocal() } }
                }
                SettingsRow(title: "Claude Code period") {
                    GeistSegments(title: "Claude Code period", selection: $localRange,
                                  options: [(LocalRange.today.rawValue, "Today"), (LocalRange.week.rawValue, "Last 7 days")])
                        .disabled(!localAnalytics)
                        .opacity(localAnalytics ? 1 : 0.5)
                }
            }
            SettingsCard(title: "Shortcuts and login") {
                SettingsRow(title: "Open the menu", first: true) {
                    ShortcutRecorder(shortcut: $shortcut)
                }
                SettingsRow(title: "Open at login") {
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
        }
    }
}

struct AlertSettings: View {
    @AppStorage(PrefKey.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(PrefKey.notifyThresholds) private var thresholds = Preferences.defaultThresholds
    @AppStorage(PrefKey.notifyReset) private var notifyReset = true

    var body: some View {
        SettingsCard(title: "Alerts") {
            SettingsRow(title: "Usage alerts", first: true) {
                GeistSwitch(title: "Usage alerts", isOn: $notificationsEnabled)
            }
            SettingsRow(title: "Alert at",
                        help: "Percentages, separated by commas. Each alert fires once per climb, for the session and the weekly limit.") {
                TextField("Alert at", text: $thresholds, prompt: Text(Preferences.defaultThresholds))
                    .font(.geist(13).monospacedDigit())
                    .geistField()
                    .frame(width: 136)
                    .disabled(!notificationsEnabled)
            }
            SettingsRow(title: "Fresh-again alerts",
                        help: "Tells you when a limit you’d pushed past your lowest alert resets.") {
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
    @State private var hasKey = KeychainCredentialStore.shared.hasSessionKey()
    @State private var keyError: String?

    private var minutes: Int { Int(refreshInterval / 60) }

    var body: some View {
        VStack(spacing: 24) {
            SettingsCard(title: "Sign in") {
                SettingsRow(title: "Sign in with", first: true) {
                    GeistSelect(title: "Sign in with", selection: $authSource, options: [
                        (AuthSource.auto.rawValue, "Automatic"),
                        (AuthSource.claudeCode.rawValue, "Claude Code login"),
                        (AuthSource.sessionKey.rawValue, "claude.ai session key"),
                    ])
                    .onChange(of: authSource) { _ in model.settingsChanged(signIn: true) }
                }
                SettingsRow(title: "Claude Code folder",
                            help: "Headroom reads Claude Code’s login from your Keychain, or from .credentials.json in this folder. It never changes it.") {
                    TextField("Claude Code folder", text: $configDir, prompt: Text("~/.claude"))
                        .font(.geistMono(12))
                        .onSubmit { model.settingsChanged(signIn: true) }
                        .geistField()
                        .frame(width: 176)
                }
            }
            SettingsCard(title: "claude.ai session key") {
                VStack(alignment: .leading, spacing: 8) {
                    if hasKey {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green700)
                            Text("A session key is saved in your Keychain").font(.geist(13))
                            Spacer()
                            Button("Remove", role: .destructive) { removeKey() }
                                .buttonStyle(GeistButtonStyle())
                        }
                    } else {
                        HStack(spacing: 8) {
                            SecureField("Session key", text: $keyInput, prompt: Text("sk-ant-…"))
                                .font(.geistMono(12))
                                .geistField()
                            Button("Save") { saveKey() }
                                .buttonStyle(GeistButtonStyle(kind: .primary))
                                .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        SettingsHelp(text: "Copy the sessionKey cookie from claude.ai in your browser’s developer tools. Treat it like a password.")
                    }
                    if let keyError {
                        SettingsHelp(text: keyError, isError: true)
                    }
                }
                .padding(16)
            }
            SettingsCard(title: "Refresh") {
                SettingsRow(title: "Check every", first: true) {
                    GeistStepper(title: "Check every", value: $refreshInterval,
                                 range: Polling.minInterval...Polling.maxInterval, step: 60, label: "\(minutes) min")
                        .onChange(of: refreshInterval) { _ in model.settingsChanged(signIn: false) }
                }
                SettingsRow(title: "Adapt to activity",
                            help: "Checks up to 4× as often near a limit or while usage climbs, and up to 4× less often when nothing changes or you’re away.") {
                    GeistSwitch(title: "Adapt to activity", isOn: $adaptive)
                        .onChange(of: adaptive) { _ in model.settingsChanged(signIn: false) }
                }
            }
        }
    }

    private func saveKey() {
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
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
