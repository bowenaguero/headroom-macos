// SPDX-License-Identifier: MIT
// Ported from the GNOME extension's tests/activity.test.js.

import Foundation
import XCTest
@testable import HeadroomCore

private let now = 1_798_197_000.0

private func session(_ event: String, id: String = "a", tool: String = "", detail: String = "",
                     cwd: String = "/home/me/headroom", at: Double = now - 5) -> ActivitySession {
    ActivitySession(id: id, event: event, tool: tool, detail: detail, cwd: cwd, pid: 9, started: now - 72, at: at)
}

private func ordered(_ text: String) -> OrderedJSON { OrderedJSON.parse(Data(text.utf8))! }

final class ActivityTests: XCTestCase {
    private func check(_ s: ActivitySession, _ kind: ActivityKind, _ label: String, line: UInt = #line) {
        let state = describeActivity(s, now: now)
        XCTAssertEqual(state.kind, kind, line: line)
        XCTAssertEqual(state.label, label, line: line)
    }

    func testParse() {
        let text = #"{"v":1,"event":"PreToolUse","tool":"Edit","detail":"","session":"a-1","cwd":"/x/\"q\"","log":"/l.jsonl","app":"com.apple.Terminal","pid":7,"started":1,"at":2}"#
        XCTAssertEqual(ActivitySession.parse(Data(text.utf8)),
                       ActivitySession(id: "a-1", event: "PreToolUse", tool: "Edit", cwd: "/x/\"q\"", pid: 7, started: 1, at: 2,
                                       log: "/l.jsonl", app: "com.apple.Terminal"))
        for text in ["", "null", "[]", "{", #"{"v":2,"event":"Stop","session":"a","at":1}"#,
                     #"{"v":1,"event":"Stop","session":"","at":1}"#, #"{"v":1,"event":"Stop","session":"a"}"#] {
            XCTAssertNil(ActivitySession.parse(Data(text.utf8)), text)
        }
    }

    func testTools() {
        let labels = [
            "Bash": "Running command", "Edit": "Editing", "Write": "Writing", "Read": "Reading", "Grep": "Searching",
            "WebFetch": "Browsing web", "WebSearch": "Searching web", "Agent": "Delegating", "TodoWrite": "Planning",
            "mcp__thing__do": "Using tool",
        ]
        for (tool, label) in labels { check(session("PreToolUse", tool: tool), .working, label) }
    }

    func testThinking() {
        for event in ["UserPromptSubmit", "PostToolUse", "PostToolUseFailure"] {
            let state = describeActivity(session(event), now: now)
            XCTAssertEqual(state.kind, .working)
            XCTAssertTrue(thinkingWords.contains(state.label))
            check(session(event), .working, state.label)
        }
        let words = Set((0..<40).map { describeActivity(session("PostToolUse", at: now - Double($0)), now: now).label })
        XCTAssertGreaterThan(words.count, 5)
        // The same word as in the GNOME extension.
        XCTAssertEqual(thinkingWord(session("PostToolUse")), "Shaping")
    }

    func testQuietThinkingEndsButLongCommandsDoNot() {
        check(session("PostToolUse", at: now - 1000), .idle, "Idle")
        check(session("PreToolUse", tool: "Bash", at: now - 5000), .working, "Running command")
    }

    func testAttention() {
        check(session("PermissionRequest", tool: "Bash"), .attention, "Needs permission")
        check(session("PermissionRequest", tool: "AskUserQuestion"), .attention, "Has a question")
        check(session("Notification", tool: "Bash", detail: "permission_prompt"), .attention, "Needs permission")
        check(session("Notification", tool: "AskUserQuestion", detail: "permission_prompt"), .attention, "Has a question")
        check(session("Notification", tool: "mcp__x", detail: "elicitation_dialog"), .attention, "Has a question")
        // Settled at once, by a rule: nobody was needed.
        check(session("PermissionRequest", tool: "Edit", at: now - 0.4), .working, "Editing")
    }

    func testOtherStates() {
        check(session("PreCompact"), .working, "Compacting")
        check(session("PostCompact", detail: "manual"), .idle, "Idle")
        XCTAssertEqual(describeActivity(session("PostCompact", detail: "auto"), now: now).kind, .working)
        check(session("Stop"), .done, "Done")
        check(session("Stop", detail: "background"), .working, "Delegating")
        check(session("StopFailure", detail: "rate_limit"), .stopped, "Limit reached")
        check(session("StopFailure", detail: "server_error"), .stopped, "Stopped")
        for event in ["Interrupt", "SessionStart", "SomethingNew"] { check(session(event), .idle, "Idle") }
    }

    func testNamesAndTimes() {
        XCTAssertEqual(["/home/me/site/", "/", ""].map(folderName), ["site", "/", "Claude Code"])
        XCTAssertEqual([8, 72, 3840, -3].map(formatElapsed), ["8s", "1m 12s", "1h 04m", "0s"])
    }

    func testRows() {
        let rows = activityRows([
            session("Stop", id: "done", cwd: "/w/site", at: now - 240),
            session("PreToolUse", id: "old", tool: "Read", cwd: "/w/a", at: now - 50),
            session("PreToolUse", id: "new", tool: "Edit", cwd: "/w/b"),
            session("SessionStart", id: "idle", cwd: "/w/c"),
            session("PermissionRequest", id: "ask", tool: "Bash", cwd: "/w/d", at: now - 20),
        ], now: now)
        XCTAssertEqual(rows.map(\.id), ["ask", "new", "old", "done", "idle"])
        XCTAssertEqual(rows.map(\.time), ["20s", "1m 12s", "1m 12s", "4m ago", ""])
        XCTAssertEqual(rows.map(\.panelTime), [nil, "1m 12s", "1m 12s", nil, nil])
    }

    func testRowsTellFoldersOfTheSameNameApart() {
        let folders = ["/work/app", "/tmp/app/", "/x/other", "/x/other"]
        let rows = activityRows(folders.enumerated().map { session("Stop", id: "\($0)", cwd: $1) }, now: now)
        XCTAssertEqual(rows.map(\.name), ["work/app", "tmp/app", "other", "other"])
    }

    func testSessionsSummary() {
        func sum(_ sessions: [ActivitySession]) -> String {
            let s = sessionsSummary(activityRows(sessions, now: now))
            return [s.detail, s.attention ? "! \(s.text)" : s.text].filter { !$0.isEmpty }.joined(separator: " | ")
        }
        func ask(_ id: String) -> ActivitySession { session("PermissionRequest", id: id, tool: "Bash", at: now - 20) }
        XCTAssertEqual(sum([]), "None open")
        XCTAssertEqual(sum([session("Stop", id: "a"), session("SessionStart", id: "b")]), "2 open")
        XCTAssertEqual(sum([session("Stop", id: "a"), ask("b")]), "in headroom | ! Needs permission")
        XCTAssertEqual(sum([session("Stop", id: "a"), session("PreToolUse", id: "b", tool: "Edit", cwd: "/w/site")]), "editing in site | 2 open")
        XCTAssertEqual(sum([ask("a"), ask("b")]), "! 2 need you")
    }

    func testPanel() {
        func pick(_ s: ActivitySession, seen: Double = 0) -> String? {
            panelActivity(activityRows([s], now: now), now: now, seenAt: seen)?.label
        }
        XCTAssertEqual(pick(session("Stop")), "Done")
        XCTAssertNil(pick(session("Stop", at: now - 11)))
        XCTAssertNil(pick(session("Stop"), seen: now - 1))
        XCTAssertEqual(pick(session("StopFailure", detail: "rate_limit", at: now - 900)), "Limit reached")
        XCTAssertNil(pick(session("StopFailure"), seen: now - 1))
        XCTAssertEqual(pick(session("PermissionRequest"), seen: now - 1), "Needs permission")
        XCTAssertNil(pick(session("SessionStart")))

        let rows = activityRows([session("StopFailure", id: "x"), session("PreToolUse", id: "y", tool: "Read")], now: now)
        XCTAssertEqual(panelActivity(rows, now: now, seenAt: 0)?.label, "Stopped")
        XCTAssertEqual(panelActivity(rows, now: now, seenAt: now)?.label, "Reading")
    }

    func testMarksStayInsideTheirSquareAndLoop() {
        func inside(_ strokes: [ActivityStroke], _ name: String) {
            for s in strokes {
                for v in [s.x1, s.y1, s.x2, s.y2] {
                    XCTAssertGreaterThan(v - s.width / 2, -0.01, name)
                    XCTAssertLessThan(v + s.width / 2, 1.01, name)
                }
                XCTAssertTrue(s.alpha > 0 && s.alpha <= 1)
            }
        }
        for motion in ActivityMotion.allCases {
            for i in 0..<40 { inside(motion.frame(Double(i) / 40), motion.rawValue) }
            for (a, b) in zip(motion.frame(0), motion.frame(1)) {
                XCTAssertEqual(a.x1, b.x1, accuracy: 1e-6)
                XCTAssertEqual(a.y1, b.y1, accuracy: 1e-6)
                XCTAssertEqual(a.y2, b.y2, accuracy: 1e-6)
            }
        }
        for kind in [ActivityKind.attention, .stopped, .done, .idle] {
            inside(activityStrokes(kind, motion: .orbit, phase: 0), "\(kind)")
        }
    }

    // MARK: Claude Code's settings

    func testHookEventsOnlyOfferWhatAVersionKnows() {
        let base = ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "PreCompact", "Stop"]
        XCTAssertEqual(hookEvents(nil), base)
        XCTAssertEqual(hookEvents("2.0.0"), base)
        XCTAssertEqual(Array(hookEvents("2.1.100").dropFirst(base.count)),
                       ["PermissionRequest", "PostToolUseFailure", "PostCompact", "StopFailure"])
        XCTAssertEqual(hookEvents("2.1.358").last, "Interrupt")
    }

    func testOldestVersion() {
        XCTAssertEqual(oldestVersion([#"{"version":"2.1.100"}"#, #"{"version":"2.1.99"}"#, #"{"text":"\"version\":\"1.0.0\""}"#]), "2.1.99")
        XCTAssertNil(oldestVersion(["", "x"]))
    }

    func testHookCommandQuotesThePath() {
        XCTAssertEqual(hookCommand(script: "/a b/it's/activity.sh", event: "Stop"),
                       #"if [ -r '/a b/it'\''s/activity.sh' ]; then exec sh '/a b/it'\''s/activity.sh' Stop; fi"#)
    }

    private let script = "/Users/me/Library/Application Support/Headroom/activity/activity.sh"

    func testAddAndRemoveHooks() throws {
        let mine = ordered(#"{"matcher":"Bash","hooks":[{"type":"command","command":"my-linter"}]}"#)
        let before = ordered(#"{"model":"opus","hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"my-linter"}]}],"Setup":[]},"z":1}"#)
        let after = try addHooks(before, script: script, version: "2.1.358")
        XCTAssertEqual(after["hooks"]?["PreToolUse"]?.items?.first, mine)
        XCTAssertEqual(after["hooks"]?["PreToolUse"]?.items?.count, 2)
        XCTAssertEqual(after.members?.map(\.key), ["model", "hooks", "z"])
        XCTAssertEqual(try addHooks(after, script: script, version: "2.1.358"), after)
        XCTAssertEqual(try removeHooks(after), before)

        let older = try addHooks(after, script: script, version: "2.1.100")
        XCTAssertNil(older["hooks"]?["Interrupt"])
        XCTAssertNotNil(older["hooks"]?["Stop"])
    }

    func testRemoveHooksLeavesTheRestAlone() throws {
        for text in ["{}", #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/opt/other/activity.sh"}]}]}}"#] {
            XCTAssertEqual(try removeHooks(ordered(text)), ordered(text))
        }
        XCTAssertEqual(try removeHooks(addHooks(ordered("{}"), script: script, version: nil)), ordered("{}"))
        // Someone moved another hook into the same group.
        let beep = ordered(#"{"type":"command","command":"beep"}"#)
        let ours = ordered("{}").setting("command", to: .string(hookCommand(script: script, event: "Stop")))
        func settings(_ hooks: [OrderedJSON]) -> OrderedJSON {
            ordered(#"{"hooks":{}}"#).setting("hooks", to: ordered("{}").setting("Stop", to: .array([ordered("{}").setting("hooks", to: .array(hooks))])))
        }
        XCTAssertEqual(try removeHooks(settings([beep, ours])), settings([beep]))
    }

    func testUnknownSettingsAreRefused() {
        for text in ["[]", "null", "\"x\"", #"{"hooks":[]}"#, #"{"hooks":{"Stop":{}}}"#] {
            XCTAssertThrowsError(try addHooks(ordered(text), script: script, version: nil), text)
        }
    }

    // MARK: Ordered JSON

    func testOrderedJSONKeepsOrderNumbersAndText() {
        let text = """
        {
          "z": 1.50,
          "a": [
            -0,
            1e+400,
            true,
            null,
            {},
            []
          ],
          "é\\"\\\\\\n\\u0001": "😀/"
        }

        """
        XCTAssertEqual(String(decoding: ordered(text).serialized(), as: UTF8.self), text)
        XCTAssertEqual(ordered(#""\ud83d\ude00\u00e9\/""#), .string("😀é/"))
    }

    func testOrderedJSONRefusesWhatIsNotJSON() {
        for text in ["", "{", "{a:1}", "[1,]", #"{"a":1,}"#, "01", "1.", "+1", "nul", "\"a", "\"\t\"", #""\x""#, #""\ud83d""#,
                     "{} {}", "// x\n{}", String(repeating: "[", count: 100_000)] {
            XCTAssertNil(OrderedJSON.parse(Data(text.utf8)), String(text.prefix(20)))
        }
        XCTAssertNil(OrderedJSON.parse(Data([0x22, 0xff, 0x22])))
    }
}
