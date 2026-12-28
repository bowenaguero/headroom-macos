// SPDX-License-Identifier: MIT
//
// Turns a usage response into something the UI can draw. A port of
// lib/usage.js from the GNOME extension, with the same rules.

import Foundation

public typealias JSON = [String: Any]

/// A model family with its own weekly limit.
public struct ModelFamily: Equatable, Sendable {
    public let key: String
    public let label: String
    let match: [String]
    let legacyField: String
}

private let modelAliases: [ModelFamily] = [
    ModelFamily(key: "fable", label: "Fable", match: ["fable", "mythos"], legacyField: "seven_day_fable"),
    ModelFamily(key: "opus", label: "Opus", match: ["opus"], legacyField: "seven_day_opus"),
    ModelFamily(key: "sonnet", label: "Sonnet", match: ["sonnet"], legacyField: "seven_day_sonnet"),
    ModelFamily(key: "design", label: "Design", match: ["design", "omelette"], legacyField: "seven_day_omelette"),
]

/// Models with their own weekly limit, in display order.
public let models: [(key: String, label: String)] = modelAliases.map { ($0.key, $0.label) }

/// Window lengths in hours.
public let sessionHours: Double = 5
public let weekHours: Double = 7 * 24

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

/// The start of the next calendar month in UTC, when a monthly spend limit
/// resets. The usage response carries no reset time for it, and claude.ai
/// shows the reset at midnight UTC on the 1st.
public func nextMonthStart(after now: Date = Date()) -> Date {
    let start = utc.date(from: utc.dateComponents([.year, .month], from: now))!
    return utc.date(byAdding: .month, value: 1, to: start)!
}

/// Length in hours of the month that ends at `resetsAt`.
public func monthHours(endingAt resetsAt: Date) -> Double {
    let start = utc.date(byAdding: .month, value: -1, to: resetsAt)!
    return resetsAt.timeIntervalSince(start) / 3600
}

/// One usage window, such as the 5-hour session.
public struct UsageWindow: Equatable, Sendable {
    public var percent: Double
    public var resetsAt: Date?

    public init(percent: Double, resetsAt: Date?) {
        self.percent = percent
        self.resetsAt = resetsAt
    }
}

/// A per-model weekly window.
public struct ModelWindow: Equatable, Sendable {
    public var key: String
    public var label: String
    public var percent: Double
    public var resetsAt: Date?

    public var window: UsageWindow { UsageWindow(percent: percent, resetsAt: resetsAt) }
}

/// Pay-as-you-go spend beyond the plan, in major units.
public struct ExtraUsage: Equatable, Sendable {
    public var used: Double
    public var limit: Double?
    public var currency: String

    public init(used: Double, limit: Double?, currency: String = "USD") {
        self.used = used
        self.limit = limit
        self.currency = currency
    }
}

/// A parsed usage response.
public struct Usage: Equatable, Sendable {
    public var session: UsageWindow?
    public var weekly: UsageWindow?
    public var models: [ModelWindow]
    public var extra: ExtraUsage?

    /// The monthly spend limit, for plans whose only limit it is, such as a
    /// Claude Enterprise seat with a monthly cap. Nil when the plan has a
    /// session or weekly window: there the spend is extra usage on top.
    public func monthly(now: Date = Date()) -> UsageWindow? {
        guard session == nil, weekly == nil, let extra, let limit = extra.limit, limit > 0 else { return nil }
        return UsageWindow(percent: extra.used / limit * 100, resetsAt: nextMonthStart(after: now))
    }

    public init(session: UsageWindow? = nil, weekly: UsageWindow? = nil, models: [ModelWindow] = [], extra: ExtraUsage? = nil) {
        self.session = session
        self.weekly = weekly
        self.models = models
        self.extra = extra
    }
}

public enum UsageParseError: Error, Equatable {
    case notAnObject
    case invalidCredentials(String)
}

/// Reads a utilization that may be a number, a numeric string, or a string
/// with a trailing percent sign.
public func parseUtilization(_ value: Any?) -> Double? {
    if let n = value as? NSNumber {
        let d = n.doubleValue
        return d.isFinite ? d : nil
    }
    if let d = value as? Double { return d.isFinite ? d : nil }
    if let i = value as? Int { return Double(i) }
    if let s = value as? String {
        var cleaned = s.trimmingCharacters(in: .whitespaces)
        if cleaned.hasSuffix("%") { cleaned.removeLast() }
        guard !cleaned.isEmpty, let d = Double(cleaned), d.isFinite else { return nil }
        return d
    }
    return nil
}

private let isoFormatters: [ISO8601DateFormatter] = {
    let frac = ISO8601DateFormatter()
    frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return [frac, plain]
}()

/// Parses an ISO 8601 string, with or without fractional seconds or a zone.
public func parseISODate(_ text: String) -> Date? {
    for f in isoFormatters {
        if let d = f.date(from: text) { return d }
    }
    // Microsecond precision ("2026-12-20T15:00:00.123456+00:00") trips the
    // formatter; trim the fraction to milliseconds and retry.
    if let dot = text.firstIndex(of: ".") {
        let afterDot = text.index(after: dot)
        var end = afterDot
        while end < text.endIndex, text[end].isNumber { end = text.index(after: end) }
        let digits = text[afterDot..<end]
        if digits.count > 3 {
            let trimmed = String(text[..<afterDot]) + digits.prefix(3) + String(text[end...])
            for f in isoFormatters {
                if let d = f.date(from: trimmed) { return d }
            }
        }
    }
    return nil
}

/// Parses a reset time sent as ISO 8601 or as seconds (or ms) since the epoch.
public func parseResetTime(_ value: Any?) -> Date? {
    if let s = value as? String {
        return s.isEmpty ? nil : parseISODate(s)
    }
    if let n = value as? NSNumber {
        let d = n.doubleValue
        guard d.isFinite else { return nil }
        return Date(timeIntervalSince1970: d > 1e12 ? d / 1000 : d)
    }
    return nil
}

private func parseWindow(_ value: Any?) -> UsageWindow? {
    guard let obj = value as? JSON else { return nil }
    guard let percent = parseUtilization(obj["utilization"] ?? obj["percent"]) else { return nil }
    return UsageWindow(percent: percent, resetsAt: parseResetTime(obj["resets_at"]))
}

private func modelAlias(for model: Any?) -> ModelFamily? {
    let obj = model as? JSON
    let id = String(describing: obj?["id"] ?? "").lowercased()
    let name = String(describing: obj?["display_name"] ?? "").lowercased()
    return modelAliases.first { alias in alias.match.contains { name == $0 || id.contains($0) } }
}

/// Parses the JSON body of a usage request. Newer responses report per-model
/// windows in a `limits` array, which wins over the legacy fields.
public func parseUsage(_ json: Any?) throws -> Usage {
    guard let json = json as? JSON else { throw UsageParseError.notAnObject }

    var byKey: [String: ModelWindow] = [:]
    for alias in modelAliases {
        if let w = parseWindow(json[alias.legacyField]) {
            byKey[alias.key] = ModelWindow(key: alias.key, label: alias.label, percent: w.percent, resetsAt: w.resetsAt)
        }
    }

    if let limits = json["limits"] as? [Any] {
        for case let limit as JSON in limits {
            guard limit["kind"] as? String == "weekly_scoped" else { continue }
            let model = (limit["scope"] as? JSON)?["model"]
            guard let alias = modelAlias(for: model) else { continue }
            guard let percent = parseUtilization(limit["percent"] ?? limit["utilization"]) else { continue }
            let display = (model as? JSON)?["display_name"] as? String
            byKey[alias.key] = ModelWindow(
                key: alias.key,
                label: (display?.isEmpty == false ? display! : alias.label),
                percent: percent,
                resetsAt: parseResetTime(limit["resets_at"]) ?? byKey[alias.key]?.resetsAt)
        }
    }

    return Usage(
        session: parseWindow(json["five_hour"]),
        weekly: parseWindow(json["seven_day"]),
        models: modelAliases.compactMap { byKey[$0.key] },
        extra: parseExtraUsage(json["extra_usage"]) ?? parseSpend(json["spend"]))
}

/// Parses the newer `spend` block, whose amounts are minor units with an
/// exponent: {"used": {"amount_minor": 1802, "exponent": 2, "currency": "USD"}, ...}.
public func parseSpend(_ value: Any?) -> ExtraUsage? {
    guard let obj = value as? JSON, obj["enabled"] as? Bool != false else { return nil }
    func money(_ v: Any?) -> (amount: Double, currency: String?)? {
        guard let m = v as? JSON, let minor = number(m["amount_minor"]) else { return nil }
        let exponent = number(m["exponent"]) ?? 2
        return (minor / pow(10, exponent), m["currency"] as? String)
    }
    guard let used = money(obj["used"]) else { return nil }
    let limit = money(obj["limit"])
    let currency = [used.currency, limit?.currency].compactMap { $0 }.first { !$0.isEmpty } ?? "USD"
    return ExtraUsage(used: used.amount, limit: limit.flatMap { $0.amount > 0 ? $0.amount : nil }, currency: currency)
}

/// Parses extra usage. Amounts arrive in cents and come back in major units.
public func parseExtraUsage(_ value: Any?) -> ExtraUsage? {
    guard let obj = value as? JSON, obj["is_enabled"] as? Bool == true else { return nil }
    guard let used = number(obj["used_credits"]) else { return nil }
    let rawLimit = number(obj["monthly_credit_limit"] ?? obj["monthly_limit"])
    let currency = (obj["currency"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "USD"
    return ExtraUsage(
        used: used / 100,
        limit: rawLimit.flatMap { $0 > 0 ? $0 / 100 : nil },
        currency: currency)
}

private func number(_ value: Any?) -> Double? {
    if let n = value as? NSNumber { return n.doubleValue.isFinite ? n.doubleValue : nil }
    if let s = value as? String, let d = Double(s.trimmingCharacters(in: .whitespaces)), d.isFinite { return d }
    return nil
}

/// The window the menu leads with: the session, else the week, else the
/// monthly spend limit.
public struct PrimaryWindow: Equatable, Sendable {
    public enum Kind: String, Sendable { case session, weekly, monthly }
    public var kind: Kind
    public var percent: Double
    public var resetsAt: Date?
    /// Window length in hours.
    public var hours: Double

    public var window: UsageWindow { UsageWindow(percent: percent, resetsAt: resetsAt) }
    public var historyKey: String { kind.rawValue }
}

public func primaryWindow(_ usage: Usage?, now: Date = Date()) -> PrimaryWindow? {
    if let s = usage?.session { return PrimaryWindow(kind: .session, percent: s.percent, resetsAt: s.resetsAt, hours: sessionHours) }
    if let w = usage?.weekly { return PrimaryWindow(kind: .weekly, percent: w.percent, resetsAt: w.resetsAt, hours: weekHours) }
    if let m = usage?.monthly(now: now), let r = m.resetsAt {
        return PrimaryWindow(kind: .monthly, percent: m.percent, resetsAt: r, hours: monthHours(endingAt: r))
    }
    return nil
}

/// A short countdown such as "2h 14m", "3d 4h" or "now".
public func formatCountdown(_ date: Date?, now: Date = Date()) -> String {
    guard let date else { return "" }
    let totalMin = Int((date.timeIntervalSince(now) / 60).rounded(.toNearestOrAwayFromZero))
    if totalMin <= 0 { return "now" }
    let days = totalMin / 1440
    let hours = (totalMin % 1440) / 60
    let minutes = totalMin % 60
    if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
    if hours > 0 { return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h" }
    return "\(minutes)m"
}

/// How far through a window we are, from 0 to 1.
public func elapsedFraction(_ resetsAt: Date?, lengthHours: Double, now: Date = Date()) -> Double? {
    guard let resetsAt else { return nil }
    let f = 1 - resetsAt.timeIntervalSince(now) / (lengthHours * 3600)
    return min(1, max(0, f))
}

public enum Severity: String, Sendable {
    case ok, warn, high, critical
}

public func severity(_ percent: Double) -> Severity {
    if percent >= 95 { return .critical }
    if percent >= 90 { return .high }
    if percent >= 75 { return .warn }
    return .ok
}

/// Thresholds crossed since `previous`, lowest first, so each alert fires once per climb.
public func crossedThresholds(previous: Double?, percent: Double, thresholds: [Int]) -> [Int] {
    let prev = previous ?? 0
    return thresholds.filter { $0 > 0 }.sorted().filter { prev < Double($0) && percent >= Double($0) }
}

/// "75, 90, 95" -> [75, 90, 95]. Nil if there are none, or if any is not a
/// whole number from 1 to 100.
public func parseThresholds(_ text: String) -> [Int]? {
    let parts = text.split(whereSeparator: { $0 == "," || $0.isWhitespace })
    let values = parts.compactMap { Int($0.hasSuffix("%") ? $0.dropLast() : $0) }
    guard !values.isEmpty, values.count == parts.count, values.allSatisfy({ (1...100).contains($0) }) else { return nil }
    return Array(Set(values)).sorted()
}

public func formatPercent(_ percent: Double, showRemaining: Bool = false) -> String {
    let value = showRemaining ? max(0, 100 - percent) : percent
    return "\(Int(value.rounded(.toNearestOrAwayFromZero)))%"
}

public func formatMoney(_ amount: Double, currency: String = "USD") -> String {
    let symbols = ["USD": "$", "EUR": "€", "GBP": "£"]
    let n = String(format: "%.2f", amount)
    if let sym = symbols[currency] { return "\(sym)\(n)" }
    return "\(n) \(currency)"
}

/// Money without cents when they are zero: "$300", "$18.02".
public func formatMoneyCompact(_ amount: Double, currency: String = "USD") -> String {
    let full = formatMoney(amount, currency: currency)
    return amount == amount.rounded() ? full.replacingOccurrences(of: ".00", with: "") : full
}

/// What is left of a spend limit per remaining day, to last until the reset.
/// Nil once the limit is spent or the reset has passed.
public func dailyBudget(_ extra: ExtraUsage, resetsAt: Date, now: Date = Date()) -> Double? {
    guard let limit = extra.limit else { return nil }
    let left = limit - extra.used
    let days = resetsAt.timeIntervalSince(now) / 86400
    guard left > 0, days > 0 else { return nil }
    return left / max(1, days)
}

/// A burn rate in percent per hour as spend per day: "Spending $4.20 a day".
public func formatSpendRate(_ ratePerHour: Double?, limit: Double, currency: String = "USD") -> String {
    guard let ratePerHour else { return "" }
    let perDay = ratePerHour * 24 / 100 * limit
    if perDay < 0.005 { return "Idle lately" }
    return "Spending \(formatMoney(perDay, currency: currency)) a day"
}

/// The parts of a Claude Code login that Headroom uses.
public struct ClaudeCodeCredentials: Equatable, Sendable {
    public var accessToken: String
    public var expiresAt: Date?
    public var expired: Bool
    public var plan: String?
}

/// Reads the access token out of Claude Code's credentials JSON, which lives
/// in the macOS Keychain or in ~/.claude/.credentials.json.
public func parseCredentials(_ text: String, now: Date = Date()) throws -> ClaudeCodeCredentials {
    guard let data = text.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) else {
        throw UsageParseError.invalidCredentials("Claude Code credentials are not valid JSON")
    }
    guard let oauth = (json as? JSON)?["claudeAiOauth"] as? JSON,
          let token = oauth["accessToken"] as? String, !token.isEmpty else {
        throw UsageParseError.invalidCredentials("Claude Code credentials have no access token")
    }
    let expiresAt = parseResetTime(oauth["expiresAt"])
    return ClaudeCodeCredentials(
        accessToken: token,
        expiresAt: expiresAt,
        expired: expiresAt.map { $0 <= now } ?? false,
        plan: oauth["subscriptionType"] as? String)
}

/// Picks the claude.ai organization: the saved one if still present, else the first with chat.
public func pickOrganization(_ orgs: Any?, current: String = "") -> JSON? {
    guard let list = (orgs as? [Any])?.compactMap({ $0 as? JSON }), !list.isEmpty else { return nil }
    if !current.isEmpty, let match = list.first(where: { $0["uuid"] as? String == current }) {
        return match
    }
    return list.first { ($0["capabilities"] as? [String])?.contains("chat") == true } ?? list[0]
}

/// Whether a window will run out before it resets.
public struct Forecast: Equatable, Sendable {
    public enum State: String, Sendable { case limited, hot, steady, cool }
    public enum Basis: String, Sendable { case recent, average }
    public var state: State
    public var hitsLimitAt: Date?
    public var basis: Basis?
}

/// Forecasts a window from the recent burn rate, or the average rate so far
/// when the history is too thin.
public func forecast(_ window: UsageWindow?, lengthHours: Double, now: Date = Date(), ratePerHour: Double? = nil) -> Forecast? {
    guard let window, let resetsAt = window.resetsAt else { return nil }
    if window.percent >= 100 { return Forecast(state: .limited) }
    let lengthMs = lengthHours * 3600 * 1000
    let remainingMs = resetsAt.timeIntervalSince(now) * 1000
    let elapsedMs = lengthMs - remainingMs
    if remainingMs <= 0 || elapsedMs <= 0 || remainingMs > lengthMs { return nil }
    let recent = ratePerHour.map { $0.isFinite && $0 >= 0 } ?? false
    let basis: Forecast.Basis = recent ? .recent : .average
    if window.percent <= 0 && !(recent && ratePerHour! > 0) {
        return Forecast(state: .cool, basis: basis)
    }
    let msToLimit: Double
    if recent {
        msToLimit = ratePerHour! > 0 ? (100 - window.percent) / ratePerHour! * 3600e3 : .infinity
    } else {
        msToLimit = (100 - window.percent) * elapsedMs / window.percent
    }
    if msToLimit < remainingMs {
        return Forecast(state: .hot, hitsLimitAt: now.addingTimeInterval(msToLimit / 1000), basis: basis)
    }
    let elapsedFrac = elapsedMs / lengthMs
    return Forecast(state: window.percent / 100 < elapsedFrac * 0.6 ? .cool : .steady, basis: basis)
}

/// Whether a reset deserves a "fresh again" alert: the old window peaked at
/// or above `minPeak`, and its last reading is within one window length.
public func shouldNotifyReset(_ reset: WindowReset?, minPeak: Double, lengthHours: Double, now: Date = Date()) -> Bool {
    guard let reset, reset.peak.isFinite, reset.peak >= minPeak else { return false }
    return now.timeIntervalSince(reset.lastAt) <= lengthHours * 3600
}

/// "just now", "4 min ago", "2 h ago".
public func formatAgo(_ date: Date?, now: Date = Date()) -> String {
    guard let date else { return "" }
    let mins = Int((now.timeIntervalSince(date) / 60).rounded(.down))
    if mins < 1 { return "just now" }
    if mins < 60 { return "\(mins) min ago" }
    let hours = mins / 60
    if hours < 24 { return "\(hours) h ago" }
    return "\(hours / 24) d ago"
}

/// A weekly limit in the menu, for all models or for one.
public struct WeeklyLimit: Equatable, Sendable {
    public var key: String
    public var name: String
    public var window: UsageWindow

    public init(key: String, name: String, window: UsageWindow) {
        self.key = key
        self.name = name
        self.window = window
    }
}

/// An average over the first stretch of a week says little about the rest of
/// it, so a weekly limit is not said to run out before this much of it is used.
private let weeklyForecastFrom = 50.0

/// The one weekly limit to show in the menu: the one that runs out first if
/// any does before it resets, else the fullest once it runs high, else the
/// first. `runsOutAt` is when it runs out at the week's average rate, now if
/// it already has, or nil when it lasts until the reset.
public func tightestWeekly(_ limits: [WeeklyLimit], now: Date = Date()) -> (limit: WeeklyLimit, runsOutAt: Date?)? {
    guard let first = limits.first else { return nil }
    let short = limits.compactMap { limit -> (limit: WeeklyLimit, runsOutAt: Date)? in
        if limit.window.percent >= 100 { return (limit, now) }
        guard limit.window.percent >= weeklyForecastFrom else { return nil }
        return forecast(limit.window, lengthHours: weekHours, now: now)?.hitsLimitAt.map { (limit, $0) }
    }
    if let soonest = short.min(by: { $0.runsOutAt < $1.runsOutAt }) { return (soonest.limit, soonest.runsOutAt) }
    let fullest = limits.dropFirst().reduce(first) { $1.window.percent > $0.window.percent ? $1 : $0 }
    return (fullest.window.percent >= 75 ? fullest : first, nil)
}
