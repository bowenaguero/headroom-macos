// SPDX-License-Identifier: MIT
//
// Decides how long to wait before the next usage check. The user's refresh
// interval is the base pace; adaptive refresh checks more often near a limit
// or while usage climbs, and less often when nothing changes or the user is away.

import Foundation

public enum Polling {
    public static let minInterval: Double = 60
    public static let maxInterval: Double = 3600
    public static let speedup: Double = 4
    public static let slowdown: Double = 4
    public static let nearMargin: Double = 5
    public static let quietReadings = 3
    public static let veryQuietReadings = 6
    public static let awayAfter: Double = 10 * 60
    public static let resetGrace: Double = 30
    public static let errorBase: Double = 60
    public static let errorMax: Double = 15 * 60
    public static let rateLimitBase: Double = 5 * 60
}

private func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, v)) }

/// The tracked windows of a reading, as (key, percent, resetsAt).
public func windowsOf(_ usage: Usage?) -> [(key: String, percent: Double, resetsAt: Date?)] {
    guard let usage else { return [] }
    var out: [(String, Double, Date?)] = []
    if let s = usage.session { out.append(("session", s.percent, s.resetsAt)) }
    if let w = usage.weekly { out.append(("weekly", w.percent, w.resetsAt)) }
    for m in usage.models { out.append(("model:\(m.key)", m.percent, m.resetsAt)) }
    if let e = usage.extra, let limit = e.limit, limit > 0 { out.append(("extra", e.used / limit * 100, nil)) }
    return out.filter { $0.1.isFinite }.map { (key: $0.0, percent: $0.1, resetsAt: $0.2) }
}

public struct PollState: Equatable, Sendable {
    public var percents: [String: Double]?
    /// Readings in a row that matched the one before.
    public var unchanged: Int
    public var failures: Int
    /// Usage moved since the previous reading.
    public var changed: Bool

    public init(percents: [String: Double]? = nil, unchanged: Int = 0, failures: Int = 0, changed: Bool = false) {
        self.percents = percents
        self.unchanged = unchanged
        self.failures = failures
        self.changed = changed
    }

    /// Folds a successful reading into the state.
    public func observe(_ usage: Usage) -> PollState {
        var next: [String: Double] = [:]
        for w in windowsOf(usage) { next[w.key] = (w.percent * 10).rounded() / 10 }
        var unchanged = 0
        if let prev = percents {
            unchanged = prev == next ? self.unchanged + 1 : 0
        }
        return PollState(percents: next, unchanged: unchanged, failures: 0, changed: percents != nil && unchanged == 0)
    }

    /// Folds a failed check into the state.
    public func observeFailure() -> PollState {
        var s = self
        s.failures += 1
        return s
    }
}

/// Whether any window is within a few points below an alert threshold or 100%.
public func isNearLimit(_ usage: Usage?, thresholds: [Int] = []) -> Bool {
    let marks: [Double] = thresholds.filter { $0 > 0 && $0 < 100 }.map { Double($0) } + [100]
    return windowsOf(usage).contains { w in
        w.percent < 100 && marks.contains { w.percent >= $0 - Polling.nearMargin && w.percent < $0 }
    }
}

/// The slowest pace adaptive refresh will choose for a base interval.
public func slowestInterval(base: Double) -> Double {
    clamp(base * Polling.slowdown, base, Polling.maxInterval)
}

public struct PollPlan: Equatable, Sendable {
    public enum Reason: String, Sendable { case near, active, steady, quiet, away, reset, error }
    public var seconds: Double
    public var reason: Reason

    public init(seconds: Double, reason: Reason) {
        self.seconds = seconds
        self.reason = reason
    }
}

/// How long to wait before the next check after a successful reading.
public func nextInterval(base rawBase: Double, adaptive: Bool = true, state: PollState, usage: Usage?,
                         thresholds: [Int] = [], idleSeconds: Double = 0, now: Date = Date()) -> PollPlan {
    let base = clamp(rawBase.rounded(), Polling.minInterval, Polling.maxInterval)
    guard adaptive else { return PollPlan(seconds: base, reason: .steady) }

    let fast = max(Polling.minInterval, (base / Polling.speedup).rounded())
    let brisk = max(Polling.minInterval, (base / 2).rounded())
    let slow = slowestInterval(base: base)
    let away = idleSeconds >= Polling.awayAfter
    // Usage that moves while the user is away (a coding agent) still counts as activity.
    let changed = state.changed

    var plan: PollPlan
    if isNearLimit(usage, thresholds: thresholds) && (changed || !away) {
        plan = PollPlan(seconds: fast, reason: .near)
    } else if changed {
        plan = PollPlan(seconds: brisk, reason: .active)
    } else if away {
        plan = PollPlan(seconds: slow, reason: .away)
    } else if state.unchanged >= Polling.veryQuietReadings {
        plan = PollPlan(seconds: slow, reason: .quiet)
    } else if state.unchanged >= Polling.quietReadings {
        plan = PollPlan(seconds: clamp(base * 2, base, Polling.maxInterval), reason: .quiet)
    } else {
        plan = PollPlan(seconds: base, reason: .steady)
    }

    // Check soon after a window with usage in it resets.
    for w in windowsOf(usage) {
        guard let resetsAt = w.resetsAt, w.percent > 0 else { continue }
        let untilReset = resetsAt.timeIntervalSince(now)
        if untilReset > 0 && untilReset + Polling.resetGrace < plan.seconds {
            plan = PollPlan(seconds: max(Polling.minInterval, (untilReset + Polling.resetGrace).rounded(.up)), reason: .reset)
        }
    }
    return plan
}

/// How long to wait before retrying after a failed check.
public func errorInterval(base rawBase: Double, failures: Int, auth: Bool = false, rateLimited: Bool = false, retryAfter: Double? = nil) -> Double {
    let base = clamp(rawBase.rounded(), Polling.minInterval, Polling.maxInterval)
    let doublings = Double(min(max(0, failures - 1), 10))
    if auth { return base }
    if rateLimited {
        if let retryAfter, retryAfter.isFinite, retryAfter > 0 {
            return clamp(retryAfter.rounded(.up), Polling.minInterval, Polling.maxInterval)
        }
        return clamp(max(base, Polling.rateLimitBase) * pow(2, doublings), Polling.minInterval, Polling.maxInterval)
    }
    return clamp(Polling.errorBase * pow(2, doublings), Polling.minInterval, max(base, Polling.errorMax))
}

private let httpDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "GMT")
    f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    return f
}()

/// Parses a Retry-After header: seconds, or an HTTP date.
public func parseRetryAfter(_ value: String?, now: Date = Date()) -> Double? {
    guard let text = value?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
    if text.allSatisfy({ $0.isASCII && $0.isNumber }) { return Double(text) }
    guard let when = httpDateFormatter.date(from: text) else { return nil }
    return max(0, when.timeIntervalSince(now).rounded(.up))
}
