// SPDX-License-Identifier: MIT
//
// Reads Claude Code's session logs incrementally: each file is read from
// where the last scan stopped, so a refresh only parses what was written
// since. Nothing is written or sent anywhere.

import Foundation

/// Folders that may hold Claude Code's projects/ folder: the configured one,
/// else $CLAUDE_CONFIG_DIR (comma-separated), else ~/.claude and ~/.config/claude.
public func claudeProjectDirs(configured: String, environment: [String: String] = ProcessInfo.processInfo.environment,
                              home: String = NSHomeDirectory()) -> [String] {
    let dirs: [String]
    let trimmed = configured.trimmingCharacters(in: .whitespaces)
    if !trimmed.isEmpty {
        dirs = [expandHome(trimmed, home: home)]
    } else if let env = environment["CLAUDE_CONFIG_DIR"], !env.isEmpty {
        dirs = env.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    } else {
        dirs = [home + "/.claude", home + "/.config/claude"]
    }
    return dirs.map { ($0 as NSString).appendingPathComponent("projects") }
}

func expandHome(_ path: String, home: String) -> String {
    path.hasPrefix("~/") ? (home as NSString).appendingPathComponent(String(path.dropFirst(2))) : path
}

/// Scans log folders. Not thread-safe: call it from one task at a time.
public final class LocalLogScanner: @unchecked Sendable {
    static let chunkBytes = 512 * 1024
    static let maxLineBytes = 16 * 1024 * 1024
    /// projects/<project>/<session>.jsonl, plus <session>/subagents/*.jsonl.
    static let maxDepth = 3

    private var roots: [String] = []
    private var offsets: [String: UInt64] = [:]
    public private(set) var ledger = UsageLedger()
    public private(set) var lastScan: Date?

    public init() {}

    public func reset() {
        offsets.removeAll()
        ledger.clear()
        lastScan = nil
    }

    /// Reads what was added since the last scan. Files not modified since
    /// `since` (ms) are skipped, and older events are dropped.
    @discardableResult
    public func scan(roots newRoots: [String], since: Double) -> UsageLedger {
        if newRoots != roots {
            reset()
            roots = newRoots
        }
        var files: [(path: String, folder: String, size: UInt64, mtime: Double)] = []
        for root in roots { collect(root, folder: nil, depth: 0, into: &files) }

        var present = Set<String>()
        for f in files {
            present.insert(f.path)
            if f.mtime < since { continue }
            readNew(path: f.path, folder: f.folder, size: f.size)
        }
        offsets = offsets.filter { present.contains($0.key) }
        ledger.prune(before: since)
        lastScan = Date()
        return ledger
    }

    private func collect(_ dir: String, folder: String?, depth: Int, into out: inout [(path: String, folder: String, size: UInt64, mtime: Double)]) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return }
        for name in names {
            let path = (dir as NSString).appendingPathComponent(name)
            guard let attrs = try? fm.attributesOfItem(atPath: path) else { continue }
            let type = attrs[.type] as? FileAttributeType
            if type == .typeDirectory {
                if depth < Self.maxDepth { collect(path, folder: folder ?? name, depth: depth + 1, into: &out) }
            } else if let folder, type == .typeRegular, name.hasSuffix(".jsonl") {
                let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
                let mtime = ((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) * 1000
                out.append((path, folder, size, mtime))
            }
        }
    }

    private func readNew(path: String, folder: String, size: UInt64) {
        var offset = offsets[path] ?? 0
        // A shorter file was rewritten: read it again. Replies seen before are
        // recognized by their ids and not counted twice.
        if size < offset { offset = 0 }
        if size == offset { return }
        guard let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: offset)
            var pending = Data()
            while true {
                guard let chunk = try handle.read(upToCount: Self.chunkBytes), !chunk.isEmpty else { break }
                pending.append(chunk)
                guard let nl = pending.lastIndex(of: 0x0a) else {
                    if pending.count > Self.maxLineBytes {
                        // Drop an overlong line; its tail is not valid JSON on its own.
                        offset += UInt64(pending.count)
                        pending.removeAll()
                    }
                    continue
                }
                let complete = pending[pending.startIndex..<nl]
                for line in String(decoding: complete, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true) {
                    if let event = parseLogLine(line) { ledger.add(folder: folder, event: event) }
                }
                let consumed = nl - pending.startIndex + 1
                offset += UInt64(consumed)
                pending = Data(pending[(nl + 1)...])
            }
        } catch {
            return
        }
        offsets[path] = offset
    }
}
