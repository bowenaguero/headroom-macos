// SPDX-License-Identifier: MIT
//
// Reads the session files that activity.sh writes, and turns the hooks in
// Claude Code's settings on and off. Everything is on this Mac:
// ~/Library/Application Support/Headroom/activity holds the script and the
// session files. A port of the GNOME extension's lib/activityStore.js.

import Foundation

private let maxFileBytes = 16 * 1024
// Versions of Claude Code are looked up in the logs of the last week.
private let versionDays = 7.0
private let versionFiles = 20
private let versionBytes = 64 * 1024
// How much of the end of a session's log to read for its last reply. Large
// tool results can push it further back, so a miss tries once more.
private let tailBytes: [UInt64] = [256 * 1024, 4 * 1024 * 1024]

/// The Claude Code folder whose settings to change.
public func claudeFolder(configured: String, environment: [String: String] = ProcessInfo.processInfo.environment,
                         home: String = NSHomeDirectory()) -> String {
    let dir = configured.trimmingCharacters(in: .whitespaces)
    if !dir.isEmpty { return expandHome(dir, home: home) }
    let first = environment["CLAUDE_CONFIG_DIR"]?.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
    return first.flatMap { $0.isEmpty ? nil : $0 } ?? home + "/.claude"
}

/// Call it from one queue at a time, so changes to the settings never overlap.
public final class ActivityStore: Sendable {
    /// The script in the app, which gets copied out so the hooks survive the
    /// app moving.
    let source: URL
    let script: URL
    public let sessions: URL
    private let contexts = ContextReader()

    public init(source: URL, folder: URL) {
        self.source = source
        script = folder.appendingPathComponent("activity.sh")
        sessions = folder.appendingPathComponent("sessions", isDirectory: true)
    }

    public func makeFolder() throws {
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    /// Reads the open sessions, and deletes the files of those whose Claude
    /// Code process is gone. Each one comes with its context.
    public func load() -> [ActivitySession] {
        let files = (try? FileManager.default.contentsOfDirectory(at: sessions, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let open: [ActivitySession] = files.compactMap { file in
            guard file.pathExtension == "json", !file.lastPathComponent.hasPrefix("."),
                  let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxFileBytes,
                  let data = try? Data(contentsOf: file), let session = ActivitySession.parse(data) else { return nil }
            guard Self.isRunning(session) else {
                try? FileManager.default.removeItem(at: file)
                return nil
            }
            return session
        }
        return contexts.fill(open)
    }

    /// Whether a session's Claude Code process still exists.
    public static func isRunning(_ session: ActivitySession) -> Bool {
        session.pid > 1 && (kill(session.pid, 0) == 0 || errno == EPERM)
    }

    /// Installs the script and adds the hooks to a Claude Code folder.
    public func install(claudeFolder folder: String) throws {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
            throw ActivityError(message: "There’s no Claude Code folder at \(folder)")
        }
        try makeFolder()
        try Data(contentsOf: source).write(to: script, options: .atomic)
        let version = Self.version(claudeFolder: folder)
        try edit(folder) { try addHooks($0, script: script.path, version: version) }
    }

    /// Takes the hooks out again, and forgets the sessions.
    public func uninstall(claudeFolder folder: String) throws {
        try edit(folder, removeHooks)
        for session in load() {
            try? FileManager.default.removeItem(at: sessions.appendingPathComponent("\(session.id).json"))
        }
    }

    /// Changes settings.json, keeping a copy of how it was.
    private func edit(_ folder: String, _ change: (OrderedJSON) throws -> OrderedJSON) throws {
        let url = URL(fileURLWithPath: folder).appendingPathComponent("settings.json")
        // A settings.json that links to a file elsewhere stays a link.
        let file = url.resolvingSymlinksInPath()
        var before: Data?
        if FileManager.default.fileExists(atPath: file.path) { before = try Data(contentsOf: file) }
        let empty = before.map { String(decoding: $0, as: UTF8.self).allSatisfy(\.isWhitespace) } ?? true
        guard let settings = empty ? OrderedJSON.object([]) : OrderedJSON.parse(before!) else {
            throw ActivityError(message: "Claude Code’s settings.json isn’t valid JSON, so Headroom left it alone")
        }
        let next = try change(settings)
        if next == settings { return }

        let mode = before == nil ? nil : try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]
        func write(_ data: Data, to url: URL) throws {
            try data.write(to: url, options: .atomic)
            if let mode { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path) }
        }
        if let before {
            try write(before, to: URL(fileURLWithPath: url.path + ".headroom-backup"))
            guard try Data(contentsOf: file) == before else {
                throw ActivityError(message: "Claude Code’s settings changed at the same moment. Try again")
            }
        }
        try write(next.serialized(), to: file)
    }

    /// The oldest version of Claude Code used in the last week, from its logs.
    static func version(claudeFolder folder: String, now: Date = Date()) -> String? {
        let fm = FileManager.default
        let since = now.addingTimeInterval(-versionDays * 86400)
        let projects = URL(fileURLWithPath: folder).appendingPathComponent("projects")
        var logs: [(modified: Date, url: URL)] = []
        for project in (try? fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? [] {
            let files = (try? fm.contentsOfDirectory(at: project, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for file in files where file.pathExtension == "jsonl" {
                if let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   modified >= since {
                    logs.append((modified, file))
                }
            }
        }
        logs.sort { $0.modified > $1.modified }
        return oldestVersion(logs.prefix(versionFiles).compactMap { log in
            guard let handle = try? FileHandle(forReadingFrom: log.url) else { return nil }
            defer { try? handle.close() }
            return (try? handle.read(upToCount: versionBytes)).map { String(decoding: $0, as: UTF8.self) }
        })
    }
}

/// Reads the end of each session's log, unless it is as it was last time.
private final class ContextReader: @unchecked Sendable {
    private var known: [String: (size: UInt64, context: SessionContext?)] = [:]

    func fill(_ sessions: [ActivitySession]) -> [ActivitySession] {
        let filled = sessions.map { session in
            var session = session
            session.context = context(session.log)
            return session
        }
        let used = Set(sessions.map(\.log))
        known = known.filter { used.contains($0.key) }
        return filled
    }

    private func context(_ log: String) -> SessionContext? {
        guard log.hasPrefix("/"), log.hasSuffix(".jsonl"), let handle = FileHandle(forReadingAtPath: log) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        if let last = known[log], last.size == size { return last.context }
        var context: SessionContext?
        for length in tailBytes {
            guard (try? handle.seek(toOffset: size > length ? size - length : 0)) != nil,
                  let data = try? handle.read(upToCount: Int(length)) else { break }
            context = SessionContext.read(data)
            if context != nil || length >= size { break }
        }
        known[log] = (size, context)
        return context
    }
}

#if canImport(Darwin)
/// The process that started another one, or 0.
public func parentProcess(_ pid: Int32) -> Int32 {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0, size > 0 else { return 0 }
    return info.kp_eproc.e_ppid
}

/// Reports when files in a folder are added, replaced or removed.
public final class FolderWatcher {
    private static let settle = DispatchTimeInterval.milliseconds(60)
    private let source: DispatchSourceFileSystemObject

    /// - Parameter onChange: called on the main queue, at most every few
    ///   milliseconds
    public init?(_ folder: URL, onChange: @escaping () -> Void) {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        var waiting = false
        source.setEventHandler {
            guard !waiting else { return }
            waiting = true
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle) {
                waiting = false
                onChange()
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    deinit { source.cancel() }
}
#endif
