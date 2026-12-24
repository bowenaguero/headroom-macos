// SPDX-License-Identifier: MIT
//
// The Settings window: General, Alerts and Account, as in the GNOME
// extension's preferences.

import AppKit
import HeadroomCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            AlertSettings().tabItem { Label("Alerts", systemImage: "bell") }
            AccountSettings().tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
        .frame(width: 480)
        .onAppear { NSApp.activate(ignoringOtherApps: true) }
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
    @AppStorage(PrefKey.scrollToSwitch) private var scrollToSwitch = true
    @AppStorage(PrefKey.middleClickRefresh) private var middleClickRefresh = true
    @AppStorage(PrefKey.toggleMenuShortcut) private var shortcut = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Menu bar") {
                Picker("Style", selection: $panelMode) {
                    ForEach(PanelMode.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Limit", selection: $panelLimit) {
                    ForEach(panelLimitOptions(), id: \.value) { Text($0.title).tag($0.value) }
                }
                Toggle("Show what’s left", isOn: $showRemaining)
                Toggle("Warning colors", isOn: $colorIndicator)
            }
            Section("Menu") {
                Toggle("Per-model limits", isOn: $showModels)
                Toggle("Claude Code usage by project", isOn: $localAnalytics)
                    .onChange(of: localAnalytics) { on in if on { model.scanLocal() } }
                Picker("Claude Code period", selection: $localRange) {
                    Text("Today").tag(LocalRange.today.rawValue)
                    Text("Last 7 days").tag(LocalRange.week.rawValue)
                }
                .disabled(!localAnalytics)
            }
            Section {
                Toggle("Scroll over the icon to switch limits", isOn: $scrollToSwitch)
                Toggle("Middle-click the icon to refresh", isOn: $middleClickRefresh)
                LabeledContent("Open the menu") {
                    ShortcutRecorder(shortcut: $shortcut)
                }
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct AlertSettings: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(PrefKey.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(PrefKey.notifyThresholds) private var thresholds = Preferences.defaultThresholds
    @AppStorage(PrefKey.notifyReset) private var notifyReset = true
    /// What is typed in the field; saved only once it is valid.
    @State private var draft = Preferences.shared.thresholds.map(String.init).joined(separator: ", ")

    private var draftIsValid: Bool { parseThresholds(draft) != nil }

    var body: some View {
        Form {
            Section {
                Toggle("Usage alerts", isOn: $notificationsEnabled)
                    .onChange(of: notificationsEnabled) { _ in model.requestNotifications() }
                TextField("Alert at", text: $draft, prompt: Text(Preferences.defaultThresholds))
                    .onChange(of: draft) { text in
                        if parseThresholds(text) != nil { thresholds = text }
                    }
                    .disabled(!notificationsEnabled)
                if !draftIsValid {
                    Text("Enter whole numbers from 1 to 100, separated by commas.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Text("Percentages, separated by commas. Each alert fires once per climb, for the session and the weekly limit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Fresh-again alerts", isOn: $notifyReset)
                    .disabled(!notificationsEnabled)
                Text("Tells you when a limit you’d pushed past your lowest alert resets.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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

    var body: some View {
        Form {
            Section("Sign in") {
                Picker("Sign in with", selection: $authSource) {
                    Text("Automatic").tag(AuthSource.auto.rawValue)
                    Text("Claude Code login").tag(AuthSource.claudeCode.rawValue)
                    Text("claude.ai session key").tag(AuthSource.sessionKey.rawValue)
                }
                .onChange(of: authSource) { _ in model.settingsChanged(signIn: true) }
                TextField("Claude Code folder", text: $configDir, prompt: Text("~/.claude"))
                    .onSubmit { model.settingsChanged(signIn: true) }
                Text("Headroom reads Claude Code’s login from your Keychain, or from .credentials.json in this folder. It never changes it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("claude.ai session key") {
                if hasKey {
                    HStack {
                        Label("A session key is saved in your Keychain", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Theme.accent)
                        Spacer()
                        Button("Remove", role: .destructive) { removeKey() }
                    }
                } else {
                    HStack {
                        SecureField("sk-ant-…", text: $keyInput)
                        Button("Save") { saveKey() }
                            .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Text("Copy the sessionKey cookie from claude.ai in your browser’s developer tools. Treat it like a password.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let keyError {
                    Text(keyError).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Refresh") {
                Stepper(value: $refreshInterval, in: Polling.minInterval...Polling.maxInterval, step: 60) {
                    Text("Check every \(Int(refreshInterval / 60)) min")
                }
                .onChange(of: refreshInterval) { _ in model.settingsChanged(signIn: false) }
                Toggle("Adapt to activity", isOn: $adaptive)
                    .onChange(of: adaptive) { _ in model.settingsChanged(signIn: false) }
                Text("Checks up to 4× as often near a limit or while usage climbs, and up to 4× less often when nothing changes or you’re away.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func saveKey() {
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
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
