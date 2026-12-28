// SPDX-License-Identifier: MIT
//
// The app's state: the latest reading, scheduling the next check, the usage
// history, alerts and Claude Code's local usage. The SwiftUI views only read it.

import AppKit
import CoreGraphics
import Foundation
import HeadroomCore
import Network
import UserNotifications

/// Claude's status is read along with the usual checks, but no more often than
/// this, or sooner when there is a reason to ask. A reading too old to trust is
/// dropped.
private let statusSeconds = 5 * 60.0
private let statusSoonSeconds = 60.0
private let statusStaleSeconds = 60 * 60.0

/// A message shown in place of the usage, such as "Sign in".
struct MenuMessage {
    enum Tone { case accent, warn, neutral }
    enum Action { case openSettings, retry }
    var symbol: String
    var tone: Tone
    var title: String
    var body: String = ""
    var detail: String = ""
    var action: (label: String, kind: Action)?
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var result: UsageResult?
    @Published private(set) var error: UsageError?
    @Published private(set) var updatedAt: Date?
    @Published private(set) var busy = false
    @Published private(set) var history = History()
    @Published private(set) var ledger: UsageLedger?
    /// What Claude's status page says is wrong with Claude Code, or nil.
    @Published private(set) var problem: ServiceProblem?
    /// Ticks so countdowns and "updated 2 min ago" stay current.
    @Published private(set) var now = Date()
    /// The menu shows its details page, until it closes.
    @Published var showsDetails = false

    let prefs = Preferences.shared
    let credentials = KeychainCredentialStore.shared
    let updates = UpdateModel()
    let activity = ActivityModel()
    private lazy var client = UsageClient(settings: prefs, credentials: credentials)

    private var poll = PollState()
    private var lastPercents: [String: Double] = [:]
    private var lastCheckAt: Date?
    private var lastPlan: PollPlan?
    private var fetchTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var statusTriedAt = Date.distantPast
    private var statusAt = Date.distantPast
    private var observers: [NSObjectProtocol] = []
    private let pathMonitor = NWPathMonitor()
    private var online = true

    private let statusItemEvents = StatusItemEvents()

    private let scanner = LocalLogScanner()
    private let scanQueue = DispatchQueue(label: "Headroom.logs", qos: .utility)
    private var scanning = false
    private let ioQueue = DispatchQueue(label: "Headroom.history", qos: .utility)

    static let historyURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Headroom", isDirectory: true).appendingPathComponent("history.json")
    }()

    /// Notifications only work from inside an app bundle.
    private var canNotify: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app" }

    init() {
        history = History.parse(try? Data(contentsOf: Self.historyURL))
        watchSystem()
        HotKeyCenter.shared.action = { Task { @MainActor in MenuBarToggle.toggle() } }
        HotKeyCenter.shared.register(prefs.toggleMenuShortcut)
        let prefs = self.prefs
        statusItemEvents.scrollEnabled = { prefs.scrollToSwitch }
        statusItemEvents.middleClickEnabled = { prefs.middleClickRefresh }
        statusItemEvents.onScroll = { [weak self] in self?.cyclePanel($0) }
        statusItemEvents.onMiddleClick = { [weak self] in self?.refresh() }
        statusItemEvents.start()
        requestNotifications()
        // A request that failed may be the first sign of an outage.
        activity.onFailure = { [weak self] in self?.checkStatus(after: statusSoonSeconds) }
        activity.start()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                self?.tick()
            }
        }
        refresh()
    }

    /// A model that shows a fixed reading and never checks, for snapshots.
    private(set) var isPreview = false

    init(preview result: UsageResult?, history: History = History(), error: UsageError? = nil, ledger: UsageLedger? = nil,
         sessions: [ActivitySession]? = nil, problem: ServiceProblem? = nil) {
        isPreview = true
        self.result = result
        self.history = history
        self.error = error
        self.ledger = ledger
        self.problem = problem
        if let sessions { activity.preview(sessions) }
        updatedAt = result == nil ? nil : Date().addingTimeInterval(error == nil ? 0 : -14 * 60)
        lastCheckAt = Date()
    }

    // MARK: Checking

    /// Checks usage now.
    func refresh() {
        scanLocal()
        checkStatus()
        fetchTask?.cancel()
        timerTask?.cancel()
        busy = true
        let client = self.client
        fetchTask = Task { [weak self] in
            let outcome: Result<UsageResult, Error>
            do {
                outcome = .success(try await client.fetch())
            } catch {
                outcome = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            self.finish(outcome)
        }
    }

    private func finish(_ outcome: Result<UsageResult, Error>) {
        switch outcome {
        case .success(let r):
            result = r
            error = nil
            updatedAt = Date()
            poll = poll.observe(r.usage)
            let resets = recordHistory(r.usage)
            maybeNotify(r.usage, resets: resets)
        case .failure(let e):
            if e is CancellationError { return }
            error = (e as? UsageError) ?? UsageError(e.localizedDescription)
            poll = poll.observeFailure()
        }
        lastCheckAt = Date()
        busy = false
        now = Date()
        replan()
    }

    /// Reads Claude's status page, unless that was done in the last `seconds`.
    func checkStatus(after seconds: Double = statusSeconds) {
        guard !isPreview, prefs.statusCheck, Date().timeIntervalSince(statusTriedAt) >= seconds else { return }
        statusTriedAt = Date()
        let client = self.client
        Task { [weak self] in
            let outcome: Result<ServiceProblem?, Error>
            do {
                outcome = .success(try await client.fetchStatus())
            } catch {
                outcome = .failure(error)
            }
            guard let self, self.prefs.statusCheck else { return }
            switch outcome {
            case .success(let problem):
                self.statusAt = Date()
                if problem != self.problem { self.problem = problem }
            case .failure:
                // Not being able to ask says nothing about Claude Code.
                if Date().timeIntervalSince(self.statusAt) > statusStaleSeconds { self.problem = nil }
            }
        }
    }

    /// Checking Claude's status was turned on or off.
    func statusSettingChanged() {
        problem = nil
        checkStatus(after: 0)
    }

    /// Opening the menu refreshes a reading older than the normal pace.
    func menuOpened() {
        guard !isPreview else { return }
        now = Date()
        activity.menuOpened()
        checkStatus(after: statusSoonSeconds)
        scanLocal()
        guard !busy, error?.rateLimited != true else { return }
        let age = lastCheckAt.map { Date().timeIntervalSince($0) } ?? .infinity
        if age >= prefs.refreshInterval { refresh() }
    }

    func menuClosed() {
        showsDetails = false
        guard !isPreview else { return }
        activity.menuClosed()
    }

    /// Something the user changed in the settings that affects what is fetched.
    func settingsChanged(signIn: Bool) {
        if signIn {
            // Another account's readings would read as a reset or a spike.
            result = nil
            error = nil
            lastPercents = [:]
            poll = PollState()
            history = History()
            saveHistory()
            refresh()
            // It may have been the Claude Code folder.
            activity.sync()
        } else {
            objectWillChange.send()
            replan()
        }
    }

    private func plan() -> PollPlan {
        let base = prefs.refreshInterval
        if let error {
            let seconds = errorInterval(base: base, failures: poll.failures, auth: error.auth,
                                        rateLimited: error.rateLimited, retryAfter: error.retryAfter)
            return PollPlan(seconds: seconds, reason: .error)
        }
        return nextInterval(base: base, adaptive: prefs.adaptiveRefresh, state: poll, usage: result?.usage,
                            thresholds: prefs.thresholds, idleSeconds: Self.idleSeconds())
    }

    private func replan() {
        guard !busy else { return }
        let pace = plan()
        lastPlan = pace
        let since = lastCheckAt.map { Date().timeIntervalSince($0) } ?? pace.seconds
        let wait = max(5, pace.seconds - since)
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    private func tick() {
        now = Date()
        // Back from being away: return to the normal pace.
        if lastPlan?.reason == .away && Self.idleSeconds() < Polling.awayAfter { replan() }
    }

    /// Seconds since the last keyboard or mouse input.
    static func idleSeconds() -> Double {
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }

    private func watchSystem() {
        let center = NSWorkspace.shared.notificationCenter
        // The Mac slept through scheduled checks: look again shortly after waking.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    self?.refresh()
                }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.objectWillChange.send() }
        })
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let cameBack = up && !self.online
                self.online = up
                // Network errors recheck as soon as the network is back.
                if cameBack, let e = self.error, !e.auth, !e.rateLimited { self.refresh() }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "Headroom.network"))
    }

    // MARK: History and alerts

    private func recordHistory(_ usage: Usage) -> [String: WindowReset] {
        var resets: [String: WindowReset] = [:]
        let monthly = usage.monthly()
        let windows: [(String, UsageWindow?, Double)] = [
            ("session", usage.session, sessionHours),
            ("weekly", usage.weekly, weekHours),
            ("monthly", monthly, monthly?.resetsAt.map { monthHours(endingAt: $0) } ?? 31 * 24),
        ]
        for (key, window, hours) in windows {
            guard let window else { continue }
            let r = recordSample(history, key: key, window: window, lengthHours: hours)
            history = r.history
            if let reset = r.reset { resets[key] = reset }
        }
        saveHistory()
        return resets
    }

    private func saveHistory() {
        let data = history.serialized()
        let url = Self.historyURL
        ioQueue.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Asks macOS to allow alerts, if they are on. It only prompts once.
    func requestNotifications() {
        guard canNotify, prefs.notificationsEnabled else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func maybeNotify(_ usage: Usage, resets: [String: WindowReset]) {
        guard prefs.notificationsEnabled else { return }
        let thresholds = prefs.thresholds
        let monthly = usage.monthly()
        if prefs.notifyReset {
            let minPeak = Double(thresholds.min() ?? 75)
            let windows: [(String, Double, UsageWindow?, String, String)] = [
                ("session", sessionHours, usage.session, "Your Claude session is fresh again", "session"),
                ("weekly", weekHours, usage.weekly, "Your weekly Claude limit has reset", "weekly limit"),
                ("monthly", 31 * 24, monthly, "Your monthly Claude limit has reset", "monthly limit"),
            ]
            for (key, hours, window, title, name) in windows {
                guard let window, shouldNotifyReset(resets[key], minPeak: minPeak, lengthHours: hours),
                      let reset = resets[key] else { continue }
                notify(title, "You'd used \(Int(reset.peak.rounded()))% of your \(name). You're back to \(Int(window.percent.rounded()))%.")
            }
        }
        let windows: [(String, String, UsageWindow?)] = [
            ("session", "session", usage.session),
            ("weekly", "weekly limit", usage.weekly),
            ("monthly", "monthly limit", monthly),
        ]
        for (key, name, window) in windows {
            guard let window else { continue }
            let crossed = crossedThresholds(previous: lastPercents[key], percent: window.percent, thresholds: thresholds)
            // The first reading only sets the baseline.
            if let top = crossed.last, lastPercents[key] != nil {
                let left = max(0, 100 - Int(window.percent.rounded()))
                let when = formatCountdown(window.resetsAt)
                notify("Claude \(name): \(left)% left",
                       "You've used \(top)% of your \(name).\(when.isEmpty ? "" : " It resets in \(when).")")
            }
            lastPercents[key] = window.percent
        }
    }

    private func notify(_ title: String, _ body: String) {
        guard canNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: Claude Code logs

    func scanLocal() {
        guard prefs.localAnalytics, !scanning else { return }
        scanning = true
        let roots = claudeProjectDirs(configured: prefs.claudeConfigDir)
        let since = rangeStart(.week)
        let scanner = self.scanner
        scanQueue.async { [weak self] in
            let ledger = scanner.scan(roots: roots, since: since)
            DispatchQueue.main.async {
                self?.ledger = ledger
                self?.scanning = false
            }
        }
    }

    func setLocalRange(_ range: LocalRange) {
        prefs.localRange = range
        objectWillChange.send()
    }

    // MARK: What the views show

    var usage: Usage? { result?.usage }
    var primary: PrimaryWindow? { primaryWindow(usage) }

    var panelChoice: PanelChoice? {
        resolvePanelChoice(panelChoices(usage, includeModels: prefs.showModels), selected: prefs.panelLimit)
    }

    /// The week inside the session's ring in the menu bar.
    var innerWeek: UsageWindow? { panelChoice?.key == "session" ? usage?.weekly : nil }

    func cyclePanel(_ step: Int) {
        if let next = cycleChoice(panelChoices(usage, includeModels: prefs.showModels), selected: prefs.panelLimit, step: step) {
            prefs.panelLimit = next
            objectWillChange.send()
        }
    }

    var samples: [Sample] {
        guard let p = primary else { return [] }
        return samplesFor(history, key: p.historyKey, lengthHours: p.hours, now: now)
    }

    /// The recent rate of climb. A month is measured over the last day, not
    /// the last half hour, so one busy hour doesn't read as running out.
    var rate: Double? {
        primary?.kind == .monthly
            ? burnRate(samples, now: now, spanMinutes: 24 * 60, minSpanMinutes: 6 * 60)
            : burnRate(samples, now: now)
    }

    /// Longest gap between readings that the chart bridges.
    var chartGapMs: Double {
        let base = prefs.refreshInterval
        let slowest = prefs.adaptiveRefresh ? slowestInterval(base: base) : base
        let gap = max(3 * base, 1.5 * slowest) * 1000
        // Over a month, a night with the Mac asleep isn't a gap worth showing.
        return primary?.kind == .monthly ? max(gap, 24 * 3600 * 1000) : gap
    }

    var message: MenuMessage? {
        if primary != nil { return nil }
        if let error, error.auth {
            return MenuMessage(symbol: "key.fill", tone: .accent, title: "Sign in to see your usage",
                               body: error.message, action: ("Open settings", .openSettings))
        }
        if let error {
            return error.rateLimited
                ? MenuMessage(symbol: "clock", tone: .warn, title: "Claude asked Headroom to slow down",
                              body: "Headroom will check again when Claude allows it.")
                : MenuMessage(symbol: "wifi.slash", tone: .warn, title: "Can’t reach Claude right now",
                              body: "Headroom keeps trying in the background.", detail: error.message,
                              action: ("Try again", .retry))
        }
        if result != nil {
            return MenuMessage(symbol: "face.smiling", tone: .neutral, title: "No limits to show",
                               body: "Your plan didn’t report any usage windows.")
        }
        return MenuMessage(symbol: "hourglass", tone: .neutral, title: "Checking your usage…")
    }

    /// An old reading stays on screen, flagged, rather than disappearing.
    var stale: Bool { error != nil && usage != nil }

    var footer: String {
        var parts: [String] = []
        if let updatedAt {
            parts.append("\(stale ? "Last updated" : "Updated") \(formatAgo(updatedAt, now: now))")
        } else if error?.auth == true {
            parts.append("Not signed in")
        } else {
            parts.append(busy ? "Checking…" : "Not updated yet")
        }
        if let source = result?.source { parts.append(source) }
        return parts.joined(separator: " · ")
    }
}
