// SPDX-License-Identifier: MIT
// Ported from the GNOME extension's tests/localUsage.test.js and tests/localLogs.test.js.

import Foundation
import XCTest
@testable import HeadroomCore

private func line(id: String = "msg_1", req: String = "req_1", model: String = "claude-sonnet-4-5-20250929",
                  t: String = "2026-12-20T10:00:00.000Z", cwd: String = "/home/me/code/headroom",
                  usage: [String: Any] = [:], type: String = "assistant") -> String {
    var u: [String: Any] = ["input_tokens": 10, "output_tokens": 100, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0]
    u.merge(usage) { _, new in new }
    let obj: [String: Any] = [
        "parentUuid": NSNull(), "cwd": cwd, "sessionId": "abc", "type": type,
        "message": ["id": id, "type": "message", "role": "assistant", "model": model,
                    "content": [["type": "text", "text": "secret reply text"]], "usage": u],
        "requestId": req, "timestamp": t,
    ]
    return String(decoding: try! JSONSerialization.data(withJSONObject: obj), as: UTF8.self)
}

private func event(_ model: String, input: Double = 0, output: Double = 0, w5: Double = 0, w1: Double = 0, read: Double = 0) -> UsageEvent {
    UsageEvent(key: nil, t: 0, model: model, cwd: nil, input: input, output: output, cacheWrite5m: w5, cacheWrite1h: w1, cacheRead: read)
}

final class LocalUsageTests: XCTestCase {
    func testModelInfo() {
        XCTAssertEqual(modelInfo("claude-opus-4-5-20251101").label, "Opus 4.5")
        XCTAssertEqual(modelInfo("claude-opus-4-20250514").label, "Opus 4")
        XCTAssertEqual(modelInfo("claude-sonnet-5-5").label, "Sonnet 5.5")
        XCTAssertEqual(modelInfo("claude-3-5-haiku-20241022").label, "Haiku 3.5")
        XCTAssertEqual(modelInfo("claude-3-haiku-20240307").label, "Haiku 3")
        XCTAssertEqual(modelInfo("us.anthropic.claude-sonnet-4-6").label, "Sonnet 4.6")
        XCTAssertEqual(modelInfo("claude-opus-4-5@20251101").key, "opus-4.5")
        XCTAssertEqual(modelInfo("claude-fable-5-2").label, "Fable 5.2")
        XCTAssertNil(modelInfo("some-other-model").family)
    }

    func testPrices() {
        XCTAssertEqual(pricesFor("claude-opus-4-1-20250805")?.input, 15)
        XCTAssertEqual(pricesFor("claude-opus-4-5-20251101")?.input, 5)
        XCTAssertEqual(pricesFor("claude-opus-4-8")?.input, 5)
        XCTAssertEqual(pricesFor("claude-opus-5-5")?.input, 4)
        XCTAssertEqual(pricesFor("claude-sonnet-4-5")?.output, 15)
        XCTAssertEqual(pricesFor("claude-sonnet-5")?.output, 10)
        XCTAssertEqual(pricesFor("claude-haiku-4-5")?.input, 1)
        XCTAssertEqual(pricesFor("claude-3-5-haiku")?.input, 0.8)
        XCTAssertEqual(pricesFor("claude-mythos-5-2")?.input, 8)
        XCTAssertNil(pricesFor("gpt-4"))
    }

    func testEventCost() {
        let e = event("claude-sonnet-4-5", input: 1e6, output: 1e6, w5: 1e6, w1: 1e6, read: 1e6)
        XCTAssertEqual(e.cost!, 28.05, accuracy: 1e-9)
        XCTAssertEqual(event("claude-opus-5-5", input: 1e6, read: 1e6).cost!, 4.2, accuracy: 1e-9)
        XCTAssertNil(event("mystery", input: 1).cost)
        XCTAssertEqual(event("claude-haiku-5-5", input: 50000, output: 1e6).cost!, 0.505, accuracy: 1e-9)
        XCTAssertEqual(event("claude-haiku-5-5", input: 50000, output: 1e6, read: 100000).cost!,
                       (50000 * 0.5 + 1e6 * 2.5 + 100000 * 0.05) / 1e6, accuracy: 1e-9)
    }

    func testParseLine() throws {
        let e = try XCTUnwrap(parseLogLine(line(usage: ["cache_creation_input_tokens": 300, "cache_read_input_tokens": 4000])))
        XCTAssertEqual(e.key, "msg_1:req_1")
        XCTAssertEqual(e.t, parseISODate("2026-12-20T10:00:00.000Z")!.timeIntervalSince1970 * 1000)
        XCTAssertEqual(e.model, "claude-sonnet-4-5-20250929")
        XCTAssertEqual([e.input, e.output, e.cacheWrite5m, e.cacheWrite1h, e.cacheRead], [10, 100, 300, 0, 4000])

        let split = try XCTUnwrap(parseLogLine(line(usage: [
            "cache_creation_input_tokens": 1000,
            "cache_creation": ["ephemeral_5m_input_tokens": 200, "ephemeral_1h_input_tokens": 800],
        ])))
        XCTAssertEqual([split.cacheWrite5m, split.cacheWrite1h], [200, 800])
    }

    func testParseLineIgnoresOtherLines() {
        XCTAssertNil(parseLogLine(""))
        XCTAssertNil(parseLogLine(#"{"type":"assistant","usage""#))
        XCTAssertNil(parseLogLine(#"not json "usage" "assistant""#))
        XCTAssertNil(parseLogLine(line(type: "user")))
        XCTAssertNil(parseLogLine(line(model: "<synthetic>")))
        XCTAssertNil(parseLogLine(line(t: "yesterday")))
        XCTAssertNil(parseLogLine(line(usage: ["input_tokens": 0, "output_tokens": 0])))
        XCTAssertNil(parseLogLine(#"{"type":"summary","summary":"usage of the assistant"}"#))
        XCTAssertNil(parseLogLine("null"))
    }

    func testProjectName() {
        XCTAssertEqual(encodeProjectPath("/home/me/code/my.app"), "-home-me-code-my-app")
        XCTAssertEqual(encodeProjectPath("/Users/me/café"), "-Users-me-caf-")
        XCTAssertEqual(projectName(folder: "-home-me-code-my-app", cwd: "/home/me/code/my.app"), "my.app")
        XCTAssertEqual(projectName(folder: "-home-me-code-app", cwd: "/home/me/code/app/src"), "app")
        XCTAssertEqual(projectName(folder: "-home-me-code-app", cwd: nil), "app")
    }

    func testLedgerCountsEachReplyOnce() {
        var ledger = UsageLedger()
        let folder = "-home-me-code-headroom"
        ledger.add(folder: folder, event: parseLogLine(line(usage: ["output_tokens": 5]))!)
        ledger.add(folder: folder, event: parseLogLine(line(usage: ["output_tokens": 100]))!)
        ledger.add(folder: folder, event: parseLogLine(line(usage: ["output_tokens": 100]))!)
        ledger.add(folder: folder, event: parseLogLine(line(id: "msg_2", req: "req_2"))!)
        let s = ledger.summarize(since: 0)
        XCTAssertEqual(s.requests, 2)
        XCTAssertEqual(s.tokens, 220)
        XCTAssertEqual(ledger.size, 2)
    }

    func testSummarizeGroupsAndSorts() {
        var ledger = UsageLedger()
        let a = "-home-me-code-alpha", b = "-home-me-code-beta"
        ledger.add(folder: a, event: parseLogLine(line(id: "1", model: "claude-opus-4-5", cwd: "/home/me/code/alpha", usage: ["output_tokens": 1e6]))!)
        ledger.add(folder: b, event: parseLogLine(line(id: "2", model: "claude-haiku-4-5", cwd: "/home/me/code/beta", usage: ["output_tokens": 1e6]))!)
        ledger.add(folder: b, event: parseLogLine(line(id: "3", model: "claude-haiku-4-5", cwd: "/home/me/code/beta", usage: ["output_tokens": 1e6]))!)
        ledger.add(folder: b, event: parseLogLine(line(id: "4", model: "new-model", cwd: "/home/me/code/beta"))!)
        let s = ledger.summarize(since: 0)
        XCTAssertEqual(s.projects.map(\.label), ["beta", "alpha"])
        XCTAssertEqual(s.models.map(\.label), ["Haiku 4.5", "Opus 4.5", "new-model"])
        XCTAssertEqual(s.projects[1].cost, 25 + 10 * 5 / 1e6, accuracy: 1e-9)
        XCTAssertEqual(s.projects[0].requests, 3)
        XCTAssertEqual(s.unpriced, 1)
    }

    func testTimeBounds() {
        var ledger = UsageLedger()
        ledger.add(folder: "p", event: parseLogLine(line(id: "old", t: "2026-12-10T10:00:00Z"))!)
        ledger.add(folder: "p", event: parseLogLine(line(id: "new", t: "2026-12-20T10:00:00Z"))!)
        let cutoff = parseISODate("2026-12-15T00:00:00Z")!.timeIntervalSince1970 * 1000
        XCTAssertEqual(ledger.summarize(since: cutoff).requests, 1)
        XCTAssertEqual(ledger.summarize(since: 0, until: cutoff).requests, 1)
        ledger.prune(before: cutoff)
        XCTAssertEqual(ledger.size, 1)
        ledger.clear()
        XCTAssertEqual(ledger.summarize(since: 0).requests, 0)
    }

    func testRangeStart() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 15, minute: 30))!
        XCTAssertEqual(rangeStart(.today, now: now, calendar: cal), cal.date(from: DateComponents(year: 2026, month: 12, day: 20))!.timeIntervalSince1970 * 1000)
        XCTAssertEqual(rangeStart(.week, now: now, calendar: cal), cal.date(from: DateComponents(year: 2026, month: 12, day: 14))!.timeIntervalSince1970 * 1000)
    }

    func testFormatting() {
        XCTAssertEqual(formatTokens(950), "950")
        XCTAssertEqual(formatTokens(12345), "12.3K")
        XCTAssertEqual(formatTokens(4_500_000), "4.5M")
        XCTAssertEqual(formatTokens(123_456_789), "123M")
        XCTAssertEqual(formatTokens(1.2e9), "1.2B")
        XCTAssertEqual(formatCost(0), "$0.00")
        XCTAssertEqual(formatCost(0.004), "<$0.01")
        XCTAssertEqual(formatCost(12.3), "$12.30")
        XCTAssertEqual(formatCost(1204.4), "$1,204")
    }

    func testScannerReadsIncrementally() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let projects = root.appendingPathComponent("projects")
        let folder = projects.appendingPathComponent("-home-me-code-headroom")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("s1/subagents"), withIntermediateDirectories: true)
        let log = folder.appendingPathComponent("s1.jsonl")
        // A partly written last line is left for the next scan.
        let partial = line(id: "b")
        try (line(id: "a") + "\n" + partial.prefix(20)).write(to: log, atomically: true, encoding: .utf8)
        try (line(id: "c", usage: ["output_tokens": 7]) + "\n").write(to: folder.appendingPathComponent("s1/subagents/agent.jsonl"), atomically: true, encoding: .utf8)
        try "ignored".write(to: projects.appendingPathComponent("stray.jsonl"), atomically: true, encoding: .utf8)

        let scanner = LocalLogScanner()
        var ledger = scanner.scan(roots: [projects.path], since: 0)
        XCTAssertEqual(ledger.size, 2)

        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((partial.dropFirst(20) + "\n").utf8))
        try handle.close()
        ledger = scanner.scan(roots: [projects.path], since: 0)
        XCTAssertEqual(ledger.size, 3)
        XCTAssertEqual(ledger.summarize(since: 0).projects.map(\.label), ["headroom"])

        // Scanning again with nothing new counts nothing twice.
        XCTAssertEqual(scanner.scan(roots: [projects.path], since: 0).size, 3)
    }

    func testProjectDirs() {
        XCTAssertEqual(claudeProjectDirs(configured: "~/cc", environment: [:], home: "/Users/me"), ["/Users/me/cc/projects"])
        XCTAssertEqual(claudeProjectDirs(configured: "", environment: ["CLAUDE_CONFIG_DIR": "/a, /b"], home: "/Users/me"), ["/a/projects", "/b/projects"])
        XCTAssertEqual(claudeProjectDirs(configured: "", environment: [:], home: "/Users/me"), ["/Users/me/.claude/projects", "/Users/me/.config/claude/projects"])
        XCTAssertEqual(claudeCredentialsFile(configDir: "", environment: [:], home: "/Users/me"), "/Users/me/.claude/.credentials.json")
        XCTAssertEqual(claudeCredentialsFile(configDir: "~/x", environment: [:], home: "/Users/me"), "/Users/me/x/.credentials.json")
    }
}
