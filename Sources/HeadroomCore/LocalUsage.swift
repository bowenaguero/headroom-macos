// SPDX-License-Identifier: MIT
//
// Token usage and estimated cost from Claude Code's local session logs
// (<config>/projects/<project>/<session>.jsonl). Only token counts, model
// names, times and project folder names are kept; prompts, replies and file
// contents are never stored.

import Foundation

private let mtok = 1e6

/// List prices in US dollars per million tokens.
struct Price {
    var from: Double
    var input: Double
    var output: Double
    var cacheRead: Double?
    var longInput: Double?
    var longOutput: Double?
    var longAbove: Double?
}

private let fablePrices = [
    Price(from: 5.2, input: 8, output: 40, cacheRead: 0.2),
    Price(from: 5.1, input: 10, output: 50, cacheRead: 0.25),
    Price(from: 5, input: 10, output: 50, cacheRead: 1),
]

private let prices: [String: [Price]] = [
    "fable": fablePrices,
    "opus": [
        Price(from: 5.5, input: 4, output: 20, cacheRead: 0.2),
        Price(from: 4.5, input: 5, output: 25),
        Price(from: 3, input: 15, output: 75),
    ],
    "sonnet": [
        Price(from: 5.5, input: 2, output: 10, cacheRead: 0.1),
        Price(from: 5, input: 2, output: 10),
        Price(from: 3, input: 3, output: 15),
    ],
    "haiku": [
        Price(from: 5.5, input: 0.1, output: 0.5, longInput: 0.5, longOutput: 2.5, longAbove: 100_000),
        Price(from: 4.5, input: 1, output: 5),
        Price(from: 3.5, input: 0.8, output: 4),
        Price(from: 3, input: 0.25, output: 1.25),
    ],
    // Mythos models are priced like the Fable release of the same number.
    "mythos": fablePrices,
]

private let families = ["fable", "opus", "sonnet", "haiku", "mythos"]

public struct ModelInfo: Equatable, Sendable {
    public var key: String
    public var label: String
    public var family: String?
    public var version: Double?
}

private let newForm = try! NSRegularExpression(pattern: "claude-(\(families.joined(separator: "|")))-(\\d+)(?:[-.](\\d)(?!\\d))?")
private let oldForm = try! NSRegularExpression(pattern: "claude-(\\d+)(?:[-.](\\d))?-(\(families.joined(separator: "|")))")

private func group(_ m: NSTextCheckingResult, _ i: Int, in s: String) -> String? {
    let r = m.range(at: i)
    guard r.location != NSNotFound, let range = Range(r, in: s) else { return nil }
    return String(s[range])
}

/// Family and version of a model id, in the current form ("claude-opus-4-5-20251101")
/// or the older one ("claude-3-5-haiku-20241022").
public func modelInfo(_ model: String?) -> ModelInfo {
    let raw = model ?? ""
    let id = raw.lowercased()
    let full = NSRange(id.startIndex..., in: id)
    var family: String?, major: String?, minor: String?
    if let m = newForm.firstMatch(in: id, range: full) {
        family = group(m, 1, in: id); major = group(m, 2, in: id); minor = group(m, 3, in: id)
    } else if let m = oldForm.firstMatch(in: id, range: full) {
        major = group(m, 1, in: id); minor = group(m, 2, in: id); family = group(m, 3, in: id)
    }
    guard let family, let major, let majorN = Double(major) else {
        let key = id.range(of: "claude-").map { String(id[$0.lowerBound...]) } ?? (id.isEmpty ? "unknown" : id)
        return ModelInfo(key: key, label: raw.isEmpty ? "Unknown" : raw, family: nil, version: nil)
    }
    let version = majorN + (minor.flatMap(Double.init) ?? 0) / 10
    let versionText = minor.map { "\(major).\($0)" } ?? major
    return ModelInfo(key: "\(family)-\(versionText)", label: "\(family.prefix(1).uppercased())\(family.dropFirst()) \(versionText)",
                     family: family, version: version)
}

func pricesFor(_ model: String) -> Price? {
    let info = modelInfo(model)
    guard let family = info.family, let version = info.version else { return nil }
    return prices[family]?.first { version >= $0.from - 1e-9 }
}

/// One assistant reply that reported token usage.
public struct UsageEvent: Equatable, Sendable {
    public var key: String?
    /// Time in ms.
    public var t: Double
    public var model: String
    public var cwd: String?
    public var input: Double
    public var output: Double
    public var cacheWrite5m: Double
    public var cacheWrite1h: Double
    public var cacheRead: Double
    /// A subagent's reply.
    public var sidechain = false
    public var folder: String = ""

    public var tokens: Double { input + output + cacheWrite5m + cacheWrite1h + cacheRead }

    /// Estimated cost in US dollars at API list prices, or nil for an unknown model.
    public var cost: Double? {
        guard let p = pricesFor(model) else { return nil }
        let prompt = input + cacheWrite5m + cacheWrite1h + cacheRead
        let long = p.longAbove.map { prompt > $0 } ?? false
        let inPrice = long ? p.longInput! : p.input
        let outPrice = long ? p.longOutput! : p.output
        let readPrice = p.cacheRead ?? inPrice * 0.1
        return (input * inPrice + output * outPrice + cacheWrite5m * inPrice * 1.25 +
                cacheWrite1h * inPrice * 2 + cacheRead * readPrice) / mtok
    }
}

private func count(_ v: Any?) -> Double {
    guard let n = (v as? NSNumber)?.doubleValue, n.isFinite, n > 0 else { return 0 }
    return n
}

/// Reads one line of a session log. Returns an event for an assistant reply
/// that reports token usage, and nil for anything else.
public func parseLogLine(_ line: Substring) -> UsageEvent? {
    // Most lines are prompts and tool output; skip them before parsing.
    guard line.contains("\"usage\""), line.contains("\"assistant\"") else { return nil }
    guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? JSON,
          json["type"] as? String == "assistant",
          let message = json["message"] as? JSON,
          let usage = message["usage"] as? JSON,
          let model = message["model"] as? String, !model.isEmpty, !model.hasPrefix("<"),
          let ts = json["timestamp"] as? String, let date = parseISODate(ts) else { return nil }

    let cacheWrite = count(usage["cache_creation_input_tokens"])
    let split = usage["cache_creation"] as? JSON ?? [:]
    let cacheWrite1h = count(split["ephemeral_1h_input_tokens"])
    let cacheWrite5m = max(count(split["ephemeral_5m_input_tokens"]), cacheWrite - cacheWrite1h)

    let event = UsageEvent(
        key: (message["id"] as? String).map { "\($0):\(json["requestId"] as? String ?? "")" },
        t: date.timeIntervalSince1970 * 1000,
        model: model,
        cwd: json["cwd"] as? String,
        input: count(usage["input_tokens"]),
        output: count(usage["output_tokens"]),
        cacheWrite5m: cacheWrite5m,
        cacheWrite1h: cacheWrite1h,
        cacheRead: count(usage["cache_read_input_tokens"]),
        sidechain: json["isSidechain"] as? Bool ?? false)
    return event.tokens > 0 ? event : nil
}

public func parseLogLine(_ line: String) -> UsageEvent? { parseLogLine(Substring(line)) }

/// Claude Code names each project folder after the working directory with
/// every character other than an ASCII letter or digit replaced by "-".
public func encodeProjectPath(_ path: String) -> String {
    String(path.unicodeScalars.map { s -> Character in
        (s.isASCII && (CharacterSet.alphanumerics.contains(s))) ? Character(s) : "-"
    })
}

/// A short, readable project name.
public func projectName(folder: String, cwd: String?) -> String {
    if let cwd {
        var trimmed = cwd
        while trimmed.hasSuffix("/") || trimmed.hasSuffix("\\") { trimmed.removeLast() }
        let base = trimmed.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init)
        if let base, !base.isEmpty, encodeProjectPath(cwd) == folder { return base }
    }
    let parts = folder.split(separator: "-").filter { !$0.isEmpty }
    if let last = parts.last { return String(last) }
    return folder.isEmpty ? "Unknown" : folder
}

public struct UsageRow: Equatable, Sendable {
    public var key: String
    public var label: String
    public var tokens: Double
    public var cost: Double
    public var requests: Int
}

public struct UsageSummary: Equatable, Sendable {
    public var tokens: Double = 0
    public var cost: Double = 0
    public var requests = 0
    public var unpriced = 0
    public var projects: [UsageRow] = []
    public var models: [UsageRow] = []
}

/// Collects usage events, keeping one per reply.
public struct UsageLedger: Sendable {
    private var byKey: [String: UsageEvent] = [:]
    private var unkeyed: [UsageEvent] = []
    private var names: [String: String] = [:]

    public init() {}

    public var size: Int { byKey.count + unkeyed.count }

    /// Adds an event logged under a project folder. A reply seen again keeps
    /// whichever copy reports more tokens.
    public mutating func add(folder: String, event: UsageEvent) {
        var e = event
        e.folder = folder
        if let cwd = e.cwd, names[folder] == nil, encodeProjectPath(cwd) == folder {
            names[folder] = projectName(folder: folder, cwd: cwd)
        }
        guard let key = e.key else {
            unkeyed.append(e)
            return
        }
        if let seen = byKey[key], seen.tokens >= e.tokens { return }
        byKey[key] = e
    }

    public mutating func clear() {
        byKey.removeAll()
        unkeyed.removeAll()
        names.removeAll()
    }

    /// Drops events older than `cutoff` (ms).
    public mutating func prune(before cutoff: Double) {
        byKey = byKey.filter { $0.value.t >= cutoff }
        unkeyed = unkeyed.filter { $0.t >= cutoff }
    }

    /// Totals in [since, until), by project and by model, sorted by cost then tokens.
    public func summarize(since: Double, until: Double = .infinity) -> UsageSummary {
        var total = UsageSummary()
        var projects: [String: UsageRow] = [:]
        var modelRows: [String: UsageRow] = [:]
        func bump(_ map: inout [String: UsageRow], _ key: String, _ label: String, _ tokens: Double, _ cost: Double?) {
            var row = map[key] ?? UsageRow(key: key, label: label, tokens: 0, cost: 0, requests: 0)
            row.tokens += tokens
            row.cost += cost ?? 0
            row.requests += 1
            map[key] = row
        }
        for e in Array(byKey.values) + unkeyed where e.t >= since && e.t < until {
            let tokens = e.tokens
            let cost = e.cost
            total.tokens += tokens
            total.requests += 1
            if let cost { total.cost += cost } else { total.unpriced += 1 }
            bump(&projects, e.folder, names[e.folder] ?? projectName(folder: e.folder, cwd: e.cwd), tokens, cost)
            let info = modelInfo(e.model)
            bump(&modelRows, info.key, info.label, tokens, cost)
        }
        let order: (UsageRow, UsageRow) -> Bool = { a, b in
            if a.cost != b.cost { return a.cost > b.cost }
            if a.tokens != b.tokens { return a.tokens > b.tokens }
            return a.label.localizedCompare(b.label) == .orderedAscending
        }
        total.projects = projects.values.sorted(by: order)
        total.models = modelRows.values.sorted(by: order)
        return total
    }
}

public enum LocalRange: String, CaseIterable, Sendable {
    case today, week
}

/// Start of the range in ms: local midnight today, or six days before that.
public func rangeStart(_ range: LocalRange, now: Date = Date(), calendar: Calendar = .current) -> Double {
    var start = calendar.startOfDay(for: now)
    if range == .week {
        start = calendar.date(byAdding: .day, value: -6, to: start) ?? start
    }
    return start.timeIntervalSince1970 * 1000
}

/// 950, 12.3K, 4.5M, 1.2B.
public func formatTokens(_ n: Double) -> String {
    for (size, unit) in [(1e9, "B"), (1e6, "M"), (1e3, "K")] where n >= size {
        let v = n / size
        let r = v >= 100 ? v.rounded() : (v * 10).rounded() / 10
        let text = r == r.rounded() ? String(Int(r)) : String(r)
        return "\(text)\(unit)"
    }
    return String(Int(n.rounded()))
}

/// "$0.42", "$12.30", "$1,204", "<$0.01".
public func formatCost(_ usd: Double) -> String {
    if usd > 0 && usd < 0.01 { return "<$0.01" }
    if usd >= 1000 {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return "$" + (f.string(from: NSNumber(value: usd.rounded())) ?? String(Int(usd.rounded())))
    }
    return String(format: "$%.2f", usd)
}
