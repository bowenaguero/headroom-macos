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
    let frames = ActivityFrames()

    private let prefs = Preferences.shared
    private let store = ActivityStore(source: ActivityModel.script,
                                      folder: AppModel.historyURL.deletingLastPathComponent().appendingPathComponent("activity", isDirectory: true))
    private let queue = DispatchQueue(label: "Headroom.activity", qos: .utility)
    private var sessions: [ActivitySession] = []
    private var seenAt = 0.0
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
            self.sessions = sessions
            self.render()
        }
    }

    func menuOpened() {
        menuOpen = true
        seenAt = Date().timeIntervalSince1970
        render()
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
