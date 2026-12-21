// SPDX-License-Identifier: MIT
//
// A small local log of usage readings, one series per window, for the
// history chart, the recent burn rate and spotting resets. The JSON format
// matches the GNOME extension's history.json.

import Foundation

public struct Sample: Codable, Equatable, Sendable {
    /// Time in ms since the epoch.
    public var t: Double
    /// Percent used.
    public var p: Double

    public init(t: Double, p: Double) {
        self.t = t
        self.p = p
    }

    public init(date: Date, percent: Double) {
        self.init(t: date.timeIntervalSince1970 * 1000, p: percent)
    }
}

public struct HistoryWindow: Codable, Equatable, Sendable {
    /// Reset time in ms, if known.
    public var resetsAt: Double?
    public var samples: [Sample]
}

public struct History: Codable, Equatable, Sendable {
    public static let version = 1
    /// Most samples kept per window.
    public static let maxSamples = 400
    static let minSpacingMs: Double = 30 * 1000
    static let resetShiftMs: Double = 15 * 60 * 1000
    static let resetDrop: Double = 10

    public var version: Int = History.version
    public var windows: [String: HistoryWindow] = [:]

    public init() {}

    /// Reads a history file; anything unreadable gives an empty history.
    public static func parse(_ data: Data?) -> History {
        guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? JSON,
              json["version"] as? Int == version, let windows = json["windows"] as? JSON else {
            return History()
        }
        var history = History()
        for (key, value) in windows {
            guard let w = value as? JSON, let raw = w["samples"] as? [Any] else { continue }
            let samples = raw.compactMap { item -> Sample? in
                guard let s = item as? JSON, let t = (s["t"] as? NSNumber)?.doubleValue,
                      let p = (s["p"] as? NSNumber)?.doubleValue, t.isFinite, p.isFinite else { return nil }
                return Sample(t: t, p: p)
            }.sorted { $0.t < $1.t }
            let resetsAt = (w["resetsAt"] as? NSNumber)?.doubleValue
            history.windows[key] = HistoryWindow(resetsAt: resetsAt.flatMap { $0.isFinite ? $0 : nil }, samples: samples)
        }
        return history
    }

    public func serialized() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }
}

/// Thins samples to at most `max`, keeping the newest at full detail.
public func thinSamples(_ samples: [Sample], max: Int = History.maxSamples) -> [Sample] {
    var out = samples
    while out.count > max && max >= 2 {
        let half = out.count / 2
        let old = out[..<half].enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        out = old + out[half...]
    }
    return out
}

/// Whether a new reading belongs to a different window than the stored one.
public func isNewWindow(_ stored: HistoryWindow?, percent: Double, resetsAt: Double?, now: Double) -> Bool {
    guard let stored, let last = stored.samples.last else { return false }
    if let storedReset = stored.resetsAt {
        if now >= storedReset { return true }
        if let resetsAt, resetsAt - storedReset > History.resetShiftMs { return true }
    }
    return last.p - percent >= History.resetDrop
}

/// What the previous window looked like, when a reading starts a new one.
public struct WindowReset: Equatable, Sendable {
    public var peak: Double
    public var last: Double
    public var lastAt: Date

    public init(peak: Double, last: Double, lastAt: Date) {
        self.peak = peak
        self.last = last
        self.lastAt = lastAt
    }
}

/// Adds a reading. Samples older than the window length are dropped.
public func recordSample(_ history: History, key: String, window: UsageWindow, lengthHours: Double, now: Date = Date()) -> (history: History, reset: WindowReset?) {
    let t = now.timeIntervalSince1970 * 1000
    let resetsAt = window.resetsAt.map { $0.timeIntervalSince1970 * 1000 }
    let stored = history.windows[key] ?? HistoryWindow(resetsAt: nil, samples: [])
    var samples = stored.samples
    var reset: WindowReset?

    if isNewWindow(stored, percent: window.percent, resetsAt: resetsAt, now: t), let last = samples.last {
        reset = WindowReset(peak: samples.map(\.p).max() ?? last.p, last: last.p, lastAt: Date(timeIntervalSince1970: last.t / 1000))
        samples = []
    }

    let maxAge = lengthHours * 3600 * 1000
    samples = samples.filter { $0.t <= t && t - $0.t <= maxAge }
    if let last = samples.last, t - last.t < History.minSpacingMs {
        samples.removeLast()
    }
    samples = thinSamples(samples + [Sample(t: t, p: window.percent)])

    var next = history
    next.windows[key] = HistoryWindow(resetsAt: resetsAt, samples: samples)
    return (next, reset)
}

/// Samples of a window that are still current, oldest first.
public func samplesFor(_ history: History?, key: String, lengthHours: Double, now: Date = Date()) -> [Sample] {
    guard let stored = history?.windows[key] else { return [] }
    let t = now.timeIntervalSince1970 * 1000
    if let r = stored.resetsAt, t >= r { return [] }
    let maxAge = lengthHours * 3600 * 1000
    return stored.samples.filter { $0.t <= t && t - $0.t <= maxAge }
}

/// Recent rate of climb in points per hour, from a least-squares fit to the
/// last `spanMinutes` of readings. Nil when there is too little data.
public func burnRate(_ samples: [Sample], now: Date = Date(), spanMinutes: Double = 30, minSpanMinutes: Double = 10, minSamples: Int = 3) -> Double? {
    let t = now.timeIntervalSince1970 * 1000
    let recent = samples.filter { $0.t <= t && t - $0.t <= spanMinutes * 60000 }
    guard recent.count >= minSamples, let first = recent.first, let last = recent.last,
          last.t - first.t >= minSpanMinutes * 60000 else { return nil }
    let xs = recent.map { ($0.t - first.t) / 3600e3 }
    let ys = recent.map(\.p)
    let n = Double(xs.count)
    let mx = xs.reduce(0, +) / n
    let my = ys.reduce(0, +) / n
    var num = 0.0
    var den = 0.0
    for i in xs.indices {
        num += (xs[i] - mx) * (ys[i] - my)
        den += (xs[i] - mx) * (xs[i] - mx)
    }
    guard den != 0 else { return nil }
    return max(0, num / den)
}

/// Line segments for drawing, with x and y from 0 to 1. A gap longer than
/// `gapMs` starts a new segment.
public func sparklineSegments(_ samples: [Sample], resetsAt: Date?, lengthHours: Double, gapMs: Double, now: Date = Date()) -> [[(x: Double, y: Double)]] {
    let lengthMs = lengthHours * 3600 * 1000
    let end = (resetsAt ?? now).timeIntervalSince1970 * 1000
    let start = end - lengthMs
    var segments: [[(x: Double, y: Double)]] = []
    var prevT: Double?
    for s in samples where s.t >= start && s.t <= end {
        if segments.isEmpty || prevT.map({ s.t - $0 > gapMs }) == true {
            segments.append([])
        }
        segments[segments.count - 1].append((x: (s.t - start) / lengthMs, y: min(1, max(0, s.p / 100))))
        prevT = s.t
    }
    return segments
}

/// "+12% per hour lately", or "Idle lately".
public func formatRate(_ ratePerHour: Double?, unit: String = "hour") -> String {
    guard let ratePerHour else { return "" }
    let value = unit == "day" ? ratePerHour * 24 : ratePerHour
    let rounded = value >= 10 ? value.rounded() : (value * 10).rounded() / 10
    if rounded <= 0 { return "Idle lately" }
    let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    return "+\(text)% per \(unit) lately"
}
