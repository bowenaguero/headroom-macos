// SPDX-License-Identifier: MIT
//
// What Claude Code is doing, for the menu bar and the menu: keeps the hooks in
// line with the settings, follows the session files, and times the animation.

import AppKit
import HeadroomCore

/// How far the menu bar's animation is through its loop. It is kept apart
/// from ActivityModel so that a new frame only redraws the menu bar.
@MainActor
final class ActivityFrames: ObservableObject {
    private static let interval = 1.0 / 15

    @Published private(set) var phase = stillPhase
    private var timer: Timer?

    /// Moves at the given animation's pace, or stands still for nil.
    func run(_ motion: ActivityMotion?) {
        timer?.invalidate()
        timer = nil
        guard let motion else {
            if phase != stillPhase { phase = stillPhase }
            return
        }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.phase = (ProcessInfo.processInfo.systemUptime / motion.seconds).truncatingRemainder(dividingBy: 1)
            }
        }
        timer.tolerance = Self.interval / 4
        // Common modes, so it keeps moving while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

@MainActor
final class ActivityModel: ObservableObject {
    @Published private(set) var enabled = false
    /// Open sessions, most urgent first.
    @Published private(set) var rows: [ActivityRow] = []
    /// What the menu bar shows, or nil for nothing.
    @Published private(set) var top: ActivityRow?
    /// Why turning it on didn't work.
    @Published private(set) var problem: String?
    /// The sessions whose terminal or editor is known, while the menu is open.
    @Published private(set) var reachable: Set<String> = []
    /// Called when a request to Claude failed for a reason other than a limit.
    var onFailure: (() -> Void)?
    let frames = ActivityFrames()

    private let prefs = Preferences.shared
    private let store = ActivityStore(source: ActivityModel.script,
                                      folder: AppModel.historyURL.deletingLastPathComponent().appendingPathComponent("activity", isDirectory: true))
    private let queue = DispatchQueue(label: "Headroom.activity", qos: .utility)
    private var sessions: [ActivitySession] = []
    private var seenAt = 0.0
    /// Each session process and its parents.
    private var chains: [Int32: [Int32]] = [:]
    private var menuOpen = false
    private var asleep = false
    private var moving: ActivityMotion?
    private var watcher: FolderWatcher?
    private var syncTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?

    private static let script: URL = {
        #if DEBUG
        // `swift run` has no app bundle; read it from the source tree.
        if Bundle.main.bundleURL.pathExtension != "app" {
            return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources/activity.sh")
        }
        #endif
        return (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("activity.sh")
    }()

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.asleep = asleep
                    self?.render()
                }
            }
        }
        center.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.render() }
        }
        enabled = prefs.activityEnabled
        sync()
    }

    /// Shows fixed sessions and never reads any, for snapshots.
    func preview(_ sessions: [ActivitySession]) {
        enabled = true
        self.sessions = sessions
        let now = Date().timeIntervalSince1970
        rows = activityRows(sessions, now: now)
        top = panelActivity(rows, now: now, seenAt: 0)
        reachable = Set(sessions.map(\.id))
    }

    func turnOn() {
        prefs.activityEnabled = true
        sync()
    }

    /// Brings Claude Code's hooks in line with the settings. One change
    /// finishes before the next starts, so quick clicks can't leave hooks
    /// behind.
    func sync() {
        let previous = syncTask
        syncTask = Task { [weak self] in
            await previous?.value
            await self?.syncNow()
        }
    }

    private func syncNow() async {
        let store = self.store
        let folder = claudeFolder(configured: prefs.claudeConfigDir)
        let installed = prefs.activityFolder
        let on = prefs.activityEnabled
        if on { problem = nil }
        do {
            if !installed.isEmpty, !on || installed != folder {
                try await offMain { try store.uninstall(claudeFolder: installed) }
                prefs.activityFolder = ""
            }
            if on {
                // Every time, for a new version of the script or Claude Code.
                try await offMain { try store.install(claudeFolder: folder) }
                prefs.activityFolder = folder
            }
        } catch {
            NSLog("Headroom: changing Claude Code's hooks failed: %@", error.localizedDescription)
            // Already working hooks are not worth giving up over one failure.
            if on, prefs.activityFolder.isEmpty {
                problem = error.localizedDescription
                prefs.activityEnabled = false
            }
        }
        enabled = prefs.activityEnabled
        if enabled {
            if watcher == nil {
                try? store.makeFolder()
                watcher = FolderWatcher(store.sessions) { [weak self] in
                    MainActor.assumeIsolated { self?.load() }
                }
            }
            load()
        } else {
            watcher = nil
            sessions = []
            render()
        }
    }

    private func offMain<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    private func load() {
        let store = self.store
        Task { [weak self] in
            guard let sessions = try? await self?.offMain({ store.load() }), let self, self.enabled else { return }
            let before = self.sessions
            self.sessions = sessions
            self.render()
            if sessions.contains(where: { s in
                s.event == "StopFailure" && s.detail != "rate_limit" && !before.contains { $0.id == s.id && $0.at == s.at }
            }) { self.onFailure?() }
        }
    }

    // MARK: Jumping to a session

    /// The app a session runs in: the nearest of its parent processes that is
    /// one, or the one the session said it was started from.
    private func app(of session: ActivitySession) -> NSRunningApplication? {
        let chain = chains[session.pid] ?? processChain(session.pid, parentOf: parentProcess)
        chains[session.pid] = chain
        for pid in chain {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { return app }
        }
        guard !session.app.isEmpty else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: session.app).first { $0.activationPolicy == .regular }
    }

    /// Brings the app a session runs in to the front.
    func jump(to id: String) {
        guard let session = sessions.first(where: { $0.id == id }), let app = app(of: session) else { return }
        guard let url = app.bundleURL else {
            app.activate(options: [])
            return
        }
        // Since macOS 14 an app in the background can't bring another one
        // forward by itself, but it can ask for it to be opened.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    func menuOpened() {
        menuOpen = true
        seenAt = Date().timeIntervalSince1970
        render()
        // A reply can reach a session's log after its last event.
        if enabled { load() }
    }

    func menuClosed() {
        menuOpen = false
        render()
    }

    /// Works out what to show, and when to look again.
    func render() {
        let now = Date().timeIntervalSince1970
        let rows = activityRows(sessions, now: now)
        let top = panelActivity(rows, now: now, seenAt: seenAt)
        if rows != self.rows { self.rows = rows }
        if top != self.top { self.top = top }
        if menuOpen {
            let reachable = Set(sessions.filter { app(of: $0) != nil }.map(\.id))
            if reachable != self.reachable { self.reachable = reachable }
            chains = chains.filter { pid, _ in sessions.contains { $0.pid == pid } }
        }

        let still = asleep || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let motion = top?.kind == .working && !still ? prefs.activityMotion : nil
        if motion != moving {
            moving = motion
            frames.run(motion)
        }

        // Timers only need to move while one is on show.
        tickTask?.cancel()
        tickTask = nil
        guard !rows.isEmpty else { return }
        let seconds: UInt64 = !asleep && (top != nil || menuOpen) ? 1 : 15
        tickTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.sessions = self.sessions.filter(ActivityStore.isRunning)
            self.render()
        }
    }
}
