// SPDX-License-Identifier: MIT
// Ported from the GNOME extension's tests/activityStore.test.js.
//
// Runs the real hook script with events like the ones Claude Code sends, and
// turns the hooks on and off in a made-up Claude Code folder.

import Foundation
import XCTest
@testable import HeadroomCore

final class ActivityStoreTests: XCTestCase {
    private var temp: URL!
    private var claude: URL!
    private var settings: URL!
    private var store: ActivityStore!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-\(UUID().uuidString)")
        claude = temp.appendingPathComponent("claude")
        settings = claude.appendingPathComponent("settings.json")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        // A space and a quote, since both can be in a home folder's name.
        store = ActivityStore(source: root.appendingPathComponent("Resources/activity.sh"),
                              folder: temp.appendingPathComponent("it's here/Headroom/activity"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: temp)
    }

    private func read(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }
    private func write(_ text: String, to url: URL) throws { try Data(text.utf8).write(to: url) }
    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    private func file(_ id: String) -> URL { store.sessions.appendingPathComponent("\(id).json") }
    private func hooks() throws -> OrderedJSON? { OrderedJSON.parse(try Data(contentsOf: settings))?["hooks"] }

    /// Runs a hook the way Claude Code does, and returns what it left behind.
    @discardableResult
    private func fire(_ event: String, _ extra: String = "", id: String = "s-1", environment: [String: String] = [:]) throws -> ActivitySession? {
        let input = temp.appendingPathComponent("input.json")
        try write(#"{"session_id":"\#(id)","transcript_path":"/t.jsonl","cwd":"/home/me/my \"app\"","prompt_id":"p","hook_event_name":"\#(event)""#
            + (extra.isEmpty ? "}" : ",\(extra)}"), to: input)
        let output = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", hookCommand(script: store.script.path, event: event)]
        process.environment = ["PATH": "/usr/bin:/bin"].merging(environment) { $1 }
        process.standardInput = try FileHandle(forReadingFrom: input)
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, event)
        XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "", event)
        return (try? Data(contentsOf: file(id))).flatMap(ActivitySession.parse)
    }

    func testMissingScriptDoesNothing() throws {
        XCTAssertNil(try fire("Stop"))
    }

    func testInstallAddsHooksAndKeepsABackup() throws {
        let before = #"{"model": "opus", "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "beep"}]}]}}"#
        try write(before, to: settings)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settings.path)
        try store.install(claudeFolder: claude.path)
        XCTAssertEqual(try hooks()?["Stop"]?.items?.count, 2)
        XCTAssertNil(try hooks()?["Interrupt"], "no version known")
        XCTAssertEqual(try read(URL(fileURLWithPath: settings.path + ".headroom-backup")), before)
        let mode = try FileManager.default.attributesOfItem(atPath: settings.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)

        // The oldest version in the recent logs decides which hooks go in.
        let project = claude.appendingPathComponent("projects/-x")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try write("{\"type\":\"mode\"}\n{\"type\":\"user\",\"version\":\"2.1.358\"}\n", to: project.appendingPathComponent("1.jsonl"))
        try store.install(claudeFolder: claude.path)
        XCTAssertNotNil(try hooks()?["Interrupt"])
        try write("{\"type\":\"user\",\"version\":\"2.1.90\"}\n", to: project.appendingPathComponent("2.jsonl"))
        try store.install(claudeFolder: claude.path)
        XCTAssertNil(try hooks()?["Interrupt"])
        XCTAssertNotNil(try hooks()?["StopFailure"])
        XCTAssertEqual(try hooks()?["Stop"]?.items?.count, 2)
    }

    func testScriptFollowsATurn() throws {
        try store.install(claudeFolder: claude.path)
        var s = try XCTUnwrap(fire("SessionStart", #""source":"startup""#))
        XCTAssertEqual([s.event, s.cwd, s.log], ["SessionStart", "/home/me/my \"app\"", "/t.jsonl"])
        XCTAssertEqual(s.started, 0)
        XCTAssertEqual(s.pid, ProcessInfo.processInfo.processIdentifier, "the hook's parent is what ran it")
        s = try XCTUnwrap(fire("UserPromptSubmit", #""prompt":"secret \"session_id\":\"other\"""#))
        let started = s.started
        XCTAssertGreaterThan(started, 1e9)
        s = try XCTUnwrap(fire("PreToolUse", #""tool_name":"Edit","tool_input":{"tool_name":"Fake","file_path":"/secret"}"#))
        XCTAssertEqual(s.tool, "Edit")
        XCTAssertEqual(s.started, started)
        XCTAssertFalse(try read(file("s-1")).contains("secret"))
        XCTAssertEqual(try fire("SessionStart", #""source":"compact""#)?.event, "PreToolUse", "a restart after compacting is not a new session")
        XCTAssertEqual(try fire("StopFailure", #""error":"rate_limit""#)?.detail, "rate_limit")
        XCTAssertNil(try fire("SessionEnd", #""reason":"other""#))
    }

    func testScriptRemembersWhatANotificationIsAbout() throws {
        try store.install(claudeFolder: claude.path)
        try fire("PermissionRequest", #""tool_name":"AskUserQuestion","tool_input":{}"#)
        let s = try XCTUnwrap(fire("Notification", #""message":"x","notification_type":"permission_prompt""#))
        XCTAssertEqual([s.event, s.tool, s.detail], ["Notification", "AskUserQuestion", "permission_prompt"])
        XCTAssertEqual(try fire("Notification", #""message":"x","notification_type":"idle_prompt""#)?.detail, "permission_prompt")
    }

    func testScriptSeesSubagentsButNotADevServer() throws {
        try store.install(claudeFolder: claude.path)
        func stop(_ tasks: String) throws -> String? {
            try fire("Stop", #""last_assistant_message":"\#(String(repeating: "x", count: 20000))","background_tasks":[\#(tasks)]"#)?.detail
        }
        XCTAssertEqual(try stop(#"{"id":"1","type":"shell","description":"npm start"}"#), "")
        XCTAssertEqual(try stop(#"{"id":"1","type":"shell"},{"id":"2","type":"subagent"}"#), "background")
        XCTAssertEqual(try stop(""), "")
    }

    func testScriptCopesWithLargeAndBrokenInput() throws {
        try store.install(claudeFolder: claude.path)
        XCTAssertEqual(try fire("PostToolUse", #""tool_name":"Read","tool_response":"\#(String(repeating: "é", count: 1_000_000))""#)?.tool, "Read")
        XCTAssertEqual(try fire("PreToolUse", #""tool_name":"a b\"c""#)?.tool, "")
        XCTAssertNil(try fire("Stop", id: "../../evil"))
    }

    func testScriptNotesTheApp() throws {
        try store.install(claudeFolder: claude.path)
        let app = ["__CFBundleIdentifier": "com.googlecode.iterm2"]
        XCTAssertEqual(try fire("Stop")?.app, "")
        XCTAssertEqual(try fire("Stop", environment: app)?.app, "com.googlecode.iterm2")
        XCTAssertEqual(try fire("Stop", environment: app.merging(["TMUX": "/tmp/x,1,0"]) { $1 })?.app, "", "tmux may have moved on")
        XCTAssertEqual(try fire("Stop", environment: ["__CFBundleIdentifier": "a\"b"])?.app, "")
    }

    func testLoadAddsTheContextFromTheEndOfALog() throws {
        try store.makeFolder()
        let log = temp.appendingPathComponent("log.jsonl")
        func reply(_ id: String, _ tokens: Int) -> String {
            #"{"type":"assistant","timestamp":"2026-12-25T17:00:00Z","message":{"id":"\#(id)","model":"claude-opus-5-6","usage":{"output_tokens":5,"cache_read_input_tokens":\#(tokens)}}}"# + "\n"
        }
        // Far enough back that the first, shorter read misses it.
        let start = reply("a", 1000) + #"{"type":"user","x":"\#(String(repeating: "x", count: 400_000))"}"# + "\n"
        try write(start, to: log)
        try write(#"{"v":1,"event":"Stop","session":"live","log":"\#(log.path)","pid":\#(ProcessInfo.processInfo.processIdentifier),"at":2}"#, to: file("live"))
        XCTAssertEqual(store.load().map(\.context), [SessionContext(tokens: 1000)])
        try write(start + reply("b", 2000), to: log)
        XCTAssertEqual(store.load().map(\.context), [SessionContext(tokens: 2000)])
        try FileManager.default.removeItem(at: log)
        XCTAssertEqual(store.load().map(\.context), [nil])
    }

    func testLoadDropsSessionsWhoseProcessIsGone() throws {
        try store.makeFolder()
        func add(_ id: String, pid: Int32) throws {
            try write(#"{"v":1,"event":"Stop","tool":"","detail":"","session":"\#(id)","cwd":"/x","pid":\#(pid),"started":1,"at":2}"#, to: file(id))
        }
        try add("live", pid: ProcessInfo.processInfo.processIdentifier)
        try add("gone", pid: 1 << 30)
        try write("nope", to: file("bad"))
        XCTAssertEqual(store.load().map(\.id), ["live"])
        XCTAssertFalse(exists(file("gone")))
    }

    func testUninstallTakesOnlyItsOwnHooksOutThroughALink() throws {
        let target = temp.appendingPathComponent("dotfiles.json")
        let before = "{\n  \"model\": \"opus\",\n  \"hooks\": {\n    \"Stop\": []\n  },\n  \"a\": 1.0\n}\n"
        try write(before, to: target)
        try FileManager.default.createSymbolicLink(at: settings, withDestinationURL: target)
        try store.install(claudeFolder: claude.path)
        XCTAssertNotNil(try hooks()?["PreToolUse"])
        try fire("UserPromptSubmit")
        XCTAssertEqual(store.load().count, 1)
        try store.uninstall(claudeFolder: claude.path)
        // Stop was empty before; it isn't worth telling apart from ours.
        XCTAssertEqual(try read(target), before.replacingOccurrences(of: "  \"hooks\": {\n    \"Stop\": []\n  },\n", with: ""))
        XCTAssertNoThrow(try FileManager.default.destinationOfSymbolicLink(atPath: settings.path))
        XCTAssertEqual(store.load(), [])
    }

    func testBrokenSettingsAreLeftAlone() throws {
        try write("{oops", to: settings)
        XCTAssertThrowsError(try store.install(claudeFolder: claude.path)) {
            XCTAssertTrue($0.localizedDescription.contains("left it alone"), $0.localizedDescription)
        }
        XCTAssertEqual(try read(settings), "{oops")
    }

    func testMissingClaudeFolderIsAnErrorAndNoneIsMade() {
        let none = temp.appendingPathComponent("none")
        XCTAssertThrowsError(try store.install(claudeFolder: none.path))
        XCTAssertFalse(exists(none))
    }

    func testClaudeFolder() {
        XCTAssertEqual(claudeFolder(configured: " ~/work ", environment: [:], home: "/Users/me"), "/Users/me/work")
        XCTAssertEqual(claudeFolder(configured: "", environment: ["CLAUDE_CONFIG_DIR": "/a, /b"], home: "/Users/me"), "/a")
        XCTAssertEqual(claudeFolder(configured: "", environment: ["CLAUDE_CONFIG_DIR": ""], home: "/Users/me"), "/Users/me/.claude")
    }

    #if canImport(Darwin)
    func testWatcherReportsAHook() throws {
        try store.install(claudeFolder: claude.path)
        let changed = expectation(description: "change")
        changed.assertForOverFulfill = false
        let watcher = FolderWatcher(store.sessions) { changed.fulfill() }
        XCTAssertNotNil(watcher)
        try fire("UserPromptSubmit")
        wait(for: [changed], timeout: 5)
    }
    #endif
}
