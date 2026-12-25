// SPDX-License-Identifier: MIT
//
// How much each open Claude Code session carries with it, and how long its
// prompt cache lasts, from the end of the session's log. ActivityStore reads
// the files. A port of the GNOME extension's lib/context.js.
//
// Both are estimates: the log has token counts, but not the size of the
// context window or the moment the cache expires.

import Foundation

private let hour = 3600.0
private let fiveMinutes = 300.0

/// What a session carries, from its last reply.
public struct SessionContext: Equatable, Sendable {
    public var tokens: Double
    /// In seconds, or nil if nothing was cached.
    public var expiresAt: Double?
    /// How long the cache lasts after a reply, in seconds.
    public var ttl = 0.0

    public init(tokens: Double, expiresAt: Double? = nil, ttl: Double = 0) {
        self.tokens = tokens
        self.expiresAt = expiresAt
        self.ttl = ttl
    }

    private static let newline = UInt8(ascii: "\n")
    private static let usage = Data(#""usage""#.utf8)
    private static let boundary = Data(#""compact_boundary""#.utf8)

    /// Finds the last reply in the end of a session log and works out what the
    /// session carries. Subagents have their own context, so theirs are
    /// skipped.
    ///
    /// - Parameter log: the end of a log; the first line may be cut off
    /// - Returns: nil when there is no reply to go by, or the conversation was
    ///   compacted after it
    public static func read(_ log: Data) -> SessionContext? {
        var last: (tokens: Double, at: Double, cached: Bool)?
        for line in log.split(separator: newline).reversed() {
            if line.range(of: boundary) != nil, isBoundary(line) { break }
            // Most lines are prompts and tool output, and can be large.
            guard line.range(of: usage) != nil,
                  let event = parseLogLine(String(decoding: line, as: UTF8.self)), !event.sidechain else { continue }
            let reply = last ?? (event.tokens - event.output, event.t / 1000, event.cacheRead > 0)
            last = reply
            // Reading the cache keeps it for as long again, but only a reply
            // that wrote to it says how long that is.
            let ttl = event.cacheWrite1h > 0 ? hour : event.cacheWrite5m > 0 ? fiveMinutes : 0
            if ttl > 0 { return SessionContext(tokens: reply.tokens, expiresAt: reply.at + ttl, ttl: ttl) }
            if !reply.cached { break }
        }
        return last.map { SessionContext(tokens: $0.tokens) }
    }

    private static func isBoundary(_ line: Data) -> Bool {
        let json = (try? JSONSerialization.jsonObject(with: Data(line))) as? JSON
        return json?["type"] as? String == "system" && json?["subtype"] as? String == "compact_boundary"
    }
}

/// The line under a session in the menu.
public struct ContextNote: Equatable, Sendable {
    /// Such as "148K context".
    public var text: String
    /// Such as "cache lasts 42m", or "" when there is nothing to say about it.
    public var cache = ""
    /// The cache is about to expire.
    public var warn = false
}

/// Puts a session's context into words. The cache only runs down while Claude
/// is not working, so it is left out until then.
public func contextNote(_ context: SessionContext?, kind: ActivityKind, now: Double) -> ContextNote? {
    guard let context else { return nil }
    let text = "\(formatTokens(context.tokens)) context"
    guard kind != .working, let expiresAt = context.expiresAt else { return ContextNote(text: text) }
    let left = expiresAt - now
    if left <= 0 { return ContextNote(text: text, cache: "cache expired") }
    let time = left < 60 ? "under 1m" : "\(Int(left / 60))m"
    // The last five minutes of an hour, or the last one of five.
    let warn = left <= max(60, context.ttl / 12)
    return ContextNote(text: text, cache: warn ? "cache expires in \(time)" : "cache lasts \(time)", warn: warn)
}
