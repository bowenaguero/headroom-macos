// SPDX-License-Identifier: MIT
//
// What Claude Code is doing right now, from the small files that
// Resources/activity.sh writes: which state each session is in, which one the
// menu bar shows, and how the animations move. Also adds and removes
// Headroom's entries in Claude Code's settings. ActivityStore does the file
// access. A port of the GNOME extension's lib/activity.js.

import Foundation

/// Labels for the tools Claude Code uses. Any other tool is "Using tool".
private let toolLabels = [
    "Bash": "Running command",
    "PowerShell": "Running command",
    "Edit": "Editing",
    "MultiEdit": "Editing",
    "NotebookEdit": "Editing",
    "Write": "Writing",
    "Read": "Reading",
    "Grep": "Searching",
    "Glob": "Searching",
    "ToolSearch": "Searching",
    "WebFetch": "Browsing web",
    "WebSearch": "Searching web",
    "Agent": "Delegating",
    "Task": "Delegating",
    "TodoWrite": "Planning",
    "TaskCreate": "Planning",
    "TaskUpdate": "Planning",
    "EnterPlanMode": "Planning",
]

/// Shown while Claude thinks, one per stretch of thinking.
public let thinkingWords = [
    "Thinking", "Pondering", "Tinkering", "Untangling", "Sketching", "Mulling", "Puzzling",
    "Weighing", "Brewing", "Plotting", "Digging", "Mapping", "Musing", "Reasoning",
    "Scheming", "Shaping", "Sifting", "Tracing", "Whittling", "Wondering",
]

private let questionTool = "AskUserQuestion"
/// "Done" stays in the menu bar this long.
private let doneSeconds = 10.0
/// A permission request that is settled within this long, by a rule or another
/// hook, never needed anyone.
private let settleSeconds = 1.0
/// Older versions of Claude Code don't say when someone interrupts them, so
/// thinking that goes quiet for this long is taken to be over.
private let quietSeconds = 15.0 * 60

/// What a session is up to, most urgent first.
public enum ActivityKind: Int, Sendable {
    case attention, stopped, working, done, idle
}

/// One session file. Times are in seconds.
public struct ActivitySession: Equatable, Sendable {
    public var id: String
    public var event: String
    public var tool: String
    public var detail: String
    public var cwd: String
    public var pid: Int32
    public var started: Double
    public var at: Double
    /// Path of the session's log.
    public var log: String
    /// Bundle identifier of the app it was started from, or "".
    public var app: String
    /// What the session carries, once ActivityStore has read its log.
    public var context: SessionContext?

    public init(id: String, event: String, tool: String = "", detail: String = "", cwd: String = "",
                pid: Int32 = 0, started: Double = 0, at: Double, log: String = "", app: String = "",
                context: SessionContext? = nil) {
        self.id = id
        self.event = event
        self.tool = tool
        self.detail = detail
        self.cwd = cwd
        self.pid = pid
        self.started = started
        self.at = at
        self.log = log
        self.app = app
        self.context = context
    }

    private struct File: Decodable {
        var v: Int
        var event: String
        var session: String
        var tool: String?
        var detail: String?
        var cwd: String?
        var pid: Int32?
        var started: Double?
        var at: Double
        var log: String?
        var app: String?
    }

    /// Reads one session file; nil if it makes no sense.
    public static func parse(_ data: Data) -> ActivitySession? {
        guard let f = try? JSONDecoder().decode(File.self, from: data), f.v == 1, !f.session.isEmpty else { return nil }
        return ActivitySession(id: f.session, event: f.event, tool: f.tool ?? "", detail: f.detail ?? "", cwd: f.cwd ?? "",
                               pid: f.pid ?? 0, started: f.started ?? 0, at: f.at, log: f.log ?? "", app: f.app ?? "")
    }
}

/// The word for a stretch of thinking: always the same for the same stretch,
/// and usually a new one for the next.
func thinkingWord(_ session: ActivitySession) -> String {
    var h = 7
    for c in "\(session.id)\(Int(session.at))".unicodeScalars {
        h = (h * 31 + Int(c.value)) % 1_000_003
    }
    return thinkingWords[h % thinkingWords.count]
}

/// Turns a session's last event into what to show.
public func describeActivity(_ session: ActivitySession, now: Double) -> (kind: ActivityKind, label: String) {
    let age = now - session.at
    let idle = (ActivityKind.idle, "Idle")
    let thinking = age > quietSeconds ? idle : (.working, thinkingWord(session))
    let usingTool = (ActivityKind.working, toolLabels[session.tool] ?? "Using tool")
    let asking = session.tool == questionTool || session.detail.hasPrefix("elicitation")
        ? (ActivityKind.attention, "Has a question")
        : (ActivityKind.attention, "Needs permission")

    switch session.event {
    case "UserPromptSubmit", "PostToolUse", "PostToolUseFailure":
        return thinking
    case "PreToolUse":
        return usingTool
    case "PermissionRequest":
        return age < settleSeconds ? usingTool : asking
    case "Notification":
        return asking
    case "PreCompact":
        return (.working, "Compacting")
    case "PostCompact":
        // Claude carries on after compacting by itself, but not after /compact.
        return session.detail == "manual" ? idle : thinking
    case "Stop":
        return session.detail == "background" ? (.working, "Delegating") : (.done, "Done")
    case "StopFailure":
        return (.stopped, session.detail == "rate_limit" ? "Limit reached" : "Stopped")
    default:
        return idle
    }
}

/// The folder a session works in, as a short name.
func folderName(_ cwd: String) -> String {
    cwd.split(separator: "/").last.map(String.init) ?? (cwd.isEmpty ? "Claude Code" : cwd)
}

/// A process and its parents, nearest first, without the first process of all.
///
/// - Parameter parentOf: gives a process's parent, or 0
public func processChain(_ pid: Int32, parentOf: (Int32) -> Int32) -> [Int32] {
    var chain: [Int32] = []
    var pid = pid
    while pid > 1, chain.count < 32, !chain.contains(pid) {
        chain.append(pid)
        pid = parentOf(pid)
    }
    return chain
}

/// Formats time spent: "8s", "1m 12s", "1h 04m".
func formatElapsed(_ seconds: Double) -> String {
    let s = max(0, Int(seconds.rounded(.down)))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m \(s % 60)s" }
    return "\(s / 3600)h \(String(format: "%02d", s % 3600 / 60))m"
}

/// An open session, as the menu lists it.
public struct ActivityRow: Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: ActivityKind
    public var label: String
    public var name: String
    public var time: String
    public var at: Double
    /// Its context and cache, or nil when they aren't known.
    public var note: ContextNote?

    /// The time the menu bar shows after the label, or nil for none.
    public var panelTime: String? { kind == .working && !time.isEmpty ? time : nil }
}

/// Lists the open sessions for the menu, most urgent first, then the most
/// recently active. Sessions in folders of the same name get the parent folder
/// too.
public func activityRows(_ sessions: [ActivitySession], now: Double) -> [ActivityRow] {
    let names = sessions.map { folderName($0.cwd) }
    return sessions.enumerated().map { i, s in
        let (kind, label) = describeActivity(s, now: now)
        let age = now - s.at
        let time: String
        switch kind {
        case .working: time = s.started > 0 ? formatElapsed(now - s.started) : ""
        case .attention: time = formatElapsed(age)
        case .stopped, .done:
            time = age < 60 ? "just now" : "\(formatElapsed(age).split(separator: " ")[0]) ago"
        case .idle: time = ""
        }
        let twin = sessions.indices.contains { $0 != i && names[$0] == names[i] && sessions[$0].cwd != s.cwd }
        let parent = twin ? s.cwd.split(separator: "/").dropLast().last : nil
        return ActivityRow(id: s.id, kind: kind, label: label, name: parent.map { "\($0)/\(names[i])" } ?? names[i],
                           time: time, at: s.at, note: contextNote(s.context, kind: kind, now: now))
    }
    .sorted { a, b in
        if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
        return a.at != b.at ? a.at > b.at : a.id < b.id
    }
}

/// Sums up the open sessions: what the first is doing and where, and a count.
public func sessionsSummary(_ rows: [ActivityRow]) -> (detail: String, text: String, attention: Bool) {
    let waiting = rows.filter { $0.kind == .attention }
    if let first = waiting.first {
        return waiting.count == 1 ? ("in \(first.name)", first.label, true) : ("", "\(waiting.count) need you", true)
    }
    let busy = rows.first { $0.kind == .working }
    return (busy.map { "\($0.label.lowercased()) in \($0.name)" } ?? "", rows.isEmpty ? "None open" : "\(rows.count) open", false)
}

/// Picks what the menu bar shows, or nil for nothing. Done goes away by
/// itself, and like a stop it also goes once the menu has been opened.
public func panelActivity(_ rows: [ActivityRow], now: Double, seenAt: Double) -> ActivityRow? {
    rows.first { r in
        switch r.kind {
        case .attention, .working: return true
        case .stopped: return r.at > seenAt
        case .done: return r.at > seenAt && now - r.at < doneSeconds
        case .idle: return false
        }
    }
}

// MARK: Animation

/// A line with round ends on a 1 by 1 square, from the top left. A dot is a
/// line with no length.
public struct ActivityStroke: Equatable, Sendable {
    public var x1: Double
    public var y1: Double
    public var x2: Double
    public var y2: Double
    public var width: Double
    public var alpha = 1.0
}

public enum ActivityMotion: String, CaseIterable, Sendable {
    case orbit, burst, wave

    public var title: String {
        switch self {
        case .orbit: return "Orbit"
        case .burst: return "Burst"
        case .wave: return "Wave"
        }
    }

    /// Seconds the animation takes to repeat.
    public var seconds: Double {
        switch self {
        case .orbit: return 1.5
        case .burst: return 2.4
        case .wave: return 1.8
        }
    }

    /// One frame of the animation.
    ///
    /// - Parameter t: how far through the loop, 0 to 1
    public func frame(_ t: Double) -> [ActivityStroke] {
        // Eases back and forth between 0 and 1.
        func swing(_ t: Double) -> Double { (1 - cos(2 * .pi * t)) / 2 }
        switch self {
        case .burst:
            // Eight rays, growing one after another. They leave the center
            // open, since they would run into a blob there at this size.
            return (0..<8).map { i in
                let a = Double(i) * .pi / 4
                let (x, y) = (sin(a), -cos(a))
                let r = 0.24 + 0.2 * swing(t - Double(i) / 8)
                return ActivityStroke(x1: 0.5 + 0.17 * x, y1: 0.5 + 0.17 * y, x2: 0.5 + r * x, y2: 0.5 + r * y, width: 0.1)
            }
        case .wave:
            return (0..<3).map { i in
                let h = 0.08 + 0.27 * swing(t - Double(i) * 0.18)
                let x = 0.2 + 0.3 * Double(i)
                return ActivityStroke(x1: x, y1: 0.5 - h, x2: x, y2: 0.5 + h, width: 0.16)
            }
        case .orbit:
            // Three dots circling, the leading one largest.
            return [(0.32, 1.0), (0.25, 0.7), (0.18, 0.45)].enumerated().map { i, dot in
                let a = 2 * .pi * (t - Double(i) / 3)
                let (x, y) = (0.5 + 0.32 * sin(a), 0.5 - 0.32 * cos(a))
                return ActivityStroke(x1: x, y1: y, x2: x, y2: y, width: dot.0, alpha: dot.1)
            }
        }
    }
}

/// How far through its loop an animation stands when it doesn't move.
public let stillPhase = 0.12

/// The mark for a state: a frame of the animation while Claude works, and a
/// still mark otherwise.
public func activityStrokes(_ kind: ActivityKind, motion: ActivityMotion, phase: Double) -> [ActivityStroke] {
    switch kind {
    case .working:
        return motion.frame(phase)
    case .attention:
        return [ActivityStroke(x1: 0.5, y1: 0.5, x2: 0.5, y2: 0.5, width: 0.56)]
    case .stopped:
        return [ActivityStroke(x1: 0.5, y1: 0.18, x2: 0.5, y2: 0.54, width: 0.18),
                ActivityStroke(x1: 0.5, y1: 0.83, x2: 0.5, y2: 0.83, width: 0.19)]
    case .done:
        return [ActivityStroke(x1: 0.2, y1: 0.53, x2: 0.41, y2: 0.73, width: 0.12),
                ActivityStroke(x1: 0.41, y1: 0.73, x2: 0.8, y2: 0.29, width: 0.12)]
    case .idle:
        return [ActivityStroke(x1: 0.5, y1: 0.5, x2: 0.5, y2: 0.5, width: 0.28)]
    }
}

// MARK: Claude Code's settings

/// The hooks Headroom uses, and the first version of Claude Code with each.
/// A version that meets a name it doesn't know ignores every hook in the file,
/// so only the ones it has may be added.
private let hookVersions: [(name: String, since: String)] = [
    ("SessionStart", "0"),
    ("SessionEnd", "0"),
    ("UserPromptSubmit", "0"),
    ("PreToolUse", "0"),
    ("PostToolUse", "0"),
    ("Notification", "0"),
    ("PreCompact", "0"),
    ("Stop", "0"),
    ("PermissionRequest", "2.1.2"),
    ("PostToolUseFailure", "2.1.2"),
    ("PostCompact", "2.1.76"),
    ("StopFailure", "2.1.78"),
    ("Interrupt", "2.1.335"),
]

public struct ActivityError: LocalizedError, Equatable {
    public var message: String
    public var errorDescription: String? { message }

    static let unknownSettings = ActivityError(message: "Claude Code’s settings aren’t in a form Headroom knows")
}

/// Whether version `a`, such as "2.1.78", is older than `b`.
func isOlder(_ a: String, than b: String) -> Bool {
    func parts(_ v: String) -> [Int] {
        let numbers = v.split(separator: ".").prefix(3).map { Int($0) ?? 0 }
        return numbers + Array(repeating: 0, count: 3 - numbers.count)
    }
    return parts(a).lexicographicallyPrecedes(parts(b))
}

/// The oldest version of Claude Code named in the starts of some session logs.
func oldestVersion(_ texts: [String]) -> String? {
    texts.compactMap { text -> String? in
        guard let match = text.range(of: #""version":"\d+\.\d+\.\d+"#, options: .regularExpression) else { return nil }
        return String(text[match].dropFirst(#""version":""#.count))
    }
    .min { isOlder($0, than: $1) }
}

/// Hooks that a version of Claude Code knows.
///
/// - Parameter version: the oldest version in use, or nil if not known
func hookEvents(_ version: String?) -> [String] {
    hookVersions.filter { !isOlder(version ?? "0", than: $0.since) }.map(\.name)
}

/// The shell command for a hook. It does nothing if the script is gone, and
/// otherwise replaces the shell, so the script's parent is Claude Code itself.
func hookCommand(script: String, event: String) -> String {
    let quoted = "'\(script.replacingOccurrences(of: "'", with: "'\\''"))'"
    return "if [ -r \(quoted) ]; then exec sh \(quoted) \(event); fi"
}

private func isOurs(_ hook: OrderedJSON) -> Bool {
    // Both have to be in a command for it to be taken as Headroom's own.
    guard let command = hook["command"]?.text else { return false }
    return command.range(of: "headroom", options: .caseInsensitive) != nil && command.contains("activity.sh")
}

/// Takes Headroom's hooks out of Claude Code's settings and leaves the rest.
func removeHooks(_ settings: OrderedJSON) throws -> OrderedJSON {
    guard settings.members != nil else { throw ActivityError.unknownSettings }
    guard let hooks = settings["hooks"] else { return settings }
    guard let events = hooks.members else { throw ActivityError.unknownSettings }
    var kept: [OrderedJSON.Member] = []
    var found = false
    for event in events {
        guard let groups = event.value.items else { throw ActivityError.unknownSettings }
        let rest = groups.compactMap { group -> OrderedJSON? in
            guard let list = group["hooks"]?.items, list.contains(where: isOurs) else { return group }
            found = true
            let others = list.filter { !isOurs($0) }
            return others.isEmpty ? nil : group.setting("hooks", to: .array(others))
        }
        if !rest.isEmpty || groups.isEmpty { kept.append(.init(key: event.key, value: .array(rest))) }
    }
    guard found else { return settings }
    return settings.setting("hooks", to: kept.isEmpty ? nil : .object(kept))
}

/// Puts Headroom's hooks into Claude Code's settings, replacing any it added
/// before.
///
/// - Parameters:
///   - script: path of the installed script
///   - version: the oldest version of Claude Code in use, or nil if not known
func addHooks(_ settings: OrderedJSON, script: String, version: String?) throws -> OrderedJSON {
    let clean = try removeHooks(settings)
    var hooks = clean["hooks"] ?? .object([])
    for event in hookEvents(version) {
        let ours = OrderedJSON.object([.init(key: "hooks", value: .array([.object([
            .init(key: "type", value: .string("command")),
            .init(key: "command", value: .string(hookCommand(script: script, event: event))),
            .init(key: "timeout", value: .number("5")),
        ])]))])
        hooks = hooks.setting(event, to: .array((hooks[event]?.items ?? []) + [ours]))
    }
    return clean.setting("hooks", to: hooks)
}
