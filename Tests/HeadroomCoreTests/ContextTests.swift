// SPDX-License-Identifier: MIT
// Ported from the GNOME extension's tests/context.test.js and windows.test.js.

import Foundation
import XCTest
@testable import HeadroomCore

private let start = 1_798_218_000.0 // 2026-12-25T17:00:00Z

private func reply(read: Int = 0, w5: Int = 0, w1: Int = 0, input: Int = 0, at: Double = start, side: Bool = false) -> String {
    let time = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: at))
    return #"{"type":"assistant","isSidechain":\#(side),"timestamp":"\#(time)","message":{"id":"m\#(at)","model":"claude-opus-5-6","# +
        #""usage":{"input_tokens":\#(input),"output_tokens":900,"cache_read_input_tokens":\#(read),"cache_creation_input_tokens":\#(w5 + w1),"# +
        #""cache_creation":{"ephemeral_5m_input_tokens":\#(w5),"ephemeral_1h_input_tokens":\#(w1)}}}}"#
}

private func read(_ lines: String...) -> SessionContext? { SessionContext.read(Data(lines.joined(separator: "\n").utf8)) }

final class ContextTests: XCTestCase {
    func testAddsUpWhatTheLastReplyWasSent() {
        XCTAssertEqual(read(reply(w1: 500, at: start - 60), reply(read: 148_000, w1: 1998, input: 2), #"{"type":"user"}"#, ""),
                       SessionContext(tokens: 150_000, expiresAt: start + 3600, ttl: 3600))
        XCTAssertEqual(read(reply(w5: 100)), SessionContext(tokens: 100, expiresAt: start + 300, ttl: 300))
    }

    func testLooksBackForHowLongTheCacheLasts() {
        XCTAssertEqual(read(reply(w1: 500, at: start - 60), reply(read: 500)),
                       SessionContext(tokens: 500, expiresAt: start + 3600, ttl: 3600), "reading keeps it for as long again")
        XCTAssertEqual(read(reply(read: 500)), SessionContext(tokens: 500))
        XCTAssertEqual(read(reply(w1: 500, at: start - 60), reply(input: 40)), SessionContext(tokens: 40), "not cached")
    }

    func testSkipsSubagentsAndCutOffLines() {
        XCTAssertEqual(read(String(reply(w1: 500).dropFirst(40)), reply(w1: 700), reply(w5: 9, side: true))?.tokens, 700)
        XCTAssertNil(read(""))
    }

    func testKnowsNothingRightAfterCompacting() {
        let boundary = #"{"type":"system","subtype":"compact_boundary"}"#
        XCTAssertNil(read(reply(w1: 700), boundary))
        XCTAssertEqual(read(reply(w1: 700), boundary, reply(w1: 30))?.tokens, 30)
        XCTAssertEqual(read(reply(w1: 700), #"{"type":"user","text":["compact_boundary"]}"#)?.tokens, 700)
    }

    func testNoteCountsTheCacheDownOnceClaudeStops() {
        func note(_ left: Double, _ kind: ActivityKind = .done, ttl: Double = 3600) -> ContextNote? {
            contextNote(SessionContext(tokens: 148_200, expiresAt: start + left, ttl: ttl), kind: kind, now: start)
        }
        XCTAssertEqual(note(3599), ContextNote(text: "148K context", cache: "cache lasts 59m"))
        XCTAssertEqual(note(299), ContextNote(text: "148K context", cache: "cache expires in 4m", warn: true))
        XCTAssertEqual(note(20, .attention), ContextNote(text: "148K context", cache: "cache expires in under 1m", warn: true))
        XCTAssertEqual(note(299, ttl: 300), ContextNote(text: "148K context", cache: "cache lasts 4m"))
        XCTAssertEqual(note(59, ttl: 300)?.warn, true)
        XCTAssertEqual(note(0), ContextNote(text: "148K context", cache: "cache expired"))
        XCTAssertEqual(note(20, .working), ContextNote(text: "148K context"))
        XCTAssertEqual(contextNote(SessionContext(tokens: 10), kind: .done, now: start)?.cache, "")
        XCTAssertNil(contextNote(nil, kind: .done, now: start))
    }

    func testProcessChainStopsAtTheTopAndAtALoop() {
        let parents: [Int32: Int32] = [9: 7, 7: 3, 3: 1]
        XCTAssertEqual(processChain(9) { parents[$0] ?? 0 }, [9, 7, 3])
        XCTAssertEqual(processChain(5) { $0 == 5 ? 6 : 5 }, [5, 6])
        XCTAssertEqual(processChain(0) { _ in 0 }, [])
        #if canImport(Darwin)
        XCTAssertEqual(parentProcess(ProcessInfo.processInfo.processIdentifier), getppid())
        #endif
    }
}
