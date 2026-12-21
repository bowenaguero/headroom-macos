// SPDX-License-Identifier: MIT
// Ported from the GNOME extension's tests/history.test.js.

import Foundation
import XCTest
@testable import HeadroomCore

private let T = NOW.timeIntervalSince1970 * 1000
private func min(_ m: Double) -> Date { NOW.addingTimeInterval(m * 60) }
private let RESET = min(150)

private func build(_ readings: [(Double, Double)], resetsAt: Date? = RESET, key: String = "session", hours: Double = 5) -> (History, [WindowReset]) {
    var history = History()
    var resets: [WindowReset] = []
    for (m, p) in readings {
        let r = recordSample(history, key: key, window: UsageWindow(percent: p, resetsAt: resetsAt), lengthHours: hours, now: min(m))
        history = r.history
        if let reset = r.reset { resets.append(reset) }
    }
    return (history, resets)
}

final class HistoryTests: XCTestCase {
    func testAppendsInOrder() {
        let (h, resets) = build([(-20, 10), (-10, 15), (0, 22)])
        XCTAssertEqual(h.windows["session"]?.samples.map(\.p), [10, 15, 22])
        XCTAssertEqual(h.windows["session"]?.resetsAt, RESET.timeIntervalSince1970 * 1000)
        XCTAssertTrue(resets.isEmpty)
    }

    func testCloseReadingsReplace() {
        XCTAssertEqual(build([(-10, 10), (-0.2, 12), (0, 13)]).0.windows["session"]?.samples.map(\.p), [10, 13])
    }

    func testOldReadingsDropped() {
        XCTAssertEqual(build([(-400, 1), (-200, 5), (0, 9)]).0.windows["session"]?.samples.map(\.p), [5, 9])
    }

    func testLaterResetStartsNewWindow() throws {
        let (h, _) = build([(-30, 70), (-20, 91), (-10, 88)])
        let next = min(300)
        let r = recordSample(h, key: "session", window: UsageWindow(percent: 2, resetsAt: next), lengthHours: 5, now: NOW)
        XCTAssertEqual(r.history.windows["session"]?.samples.map(\.p), [2])
        let reset = try XCTUnwrap(r.reset)
        XCTAssertEqual(reset.peak, 91)
        XCTAssertEqual(reset.last, 88)
        XCTAssertEqual(reset.lastAt, min(-10))
    }

    func testSmallShiftIsNotReset() {
        let (h, _) = build([(-10, 40)])
        let r = recordSample(h, key: "session", window: UsageWindow(percent: 41, resetsAt: min(152)), lengthHours: 5, now: NOW)
        XCTAssertNil(r.reset)
        XCTAssertEqual(r.history.windows["session"]?.samples.count, 2)
    }

    func testExpiredWindowResets() {
        let (h, _) = build([(-30, 96)], resetsAt: min(-5))
        let r = recordSample(h, key: "session", window: UsageWindow(percent: 0, resetsAt: nil), lengthHours: 5, now: NOW)
        XCTAssertEqual(r.reset?.peak, 96)
        XCTAssertNil(r.history.windows["session"]?.resetsAt)
        let r2 = recordSample(r.history, key: "session", window: UsageWindow(percent: 3, resetsAt: min(300)), lengthHours: 5, now: min(10))
        XCTAssertNil(r2.reset)
    }

    func testLargeDropWithoutResetTimes() {
        let (h, _) = build([(-10, 60)], resetsAt: nil)
        XCTAssertNil(recordSample(h, key: "session", window: UsageWindow(percent: 55, resetsAt: nil), lengthHours: 5, now: NOW).reset)
        XCTAssertEqual(recordSample(h, key: "session", window: UsageWindow(percent: 3, resetsAt: nil), lengthHours: 5, now: NOW).reset?.peak, 60)
        XCTAssertFalse(isNewWindow(nil, percent: 5, resetsAt: nil, now: T))
    }

    func testThinSamples() {
        let samples = (0..<1000).map { Sample(t: Double($0), p: Double($0)) }
        let thin = thinSamples(samples)
        XCTAssertLessThanOrEqual(thin.count, History.maxSamples)
        XCTAssertEqual(thin.last, Sample(t: 999, p: 999))
        XCTAssertEqual(Array(thin.suffix(100)), Array(samples.suffix(100)))
        XCTAssertEqual(thinSamples(Array(samples.prefix(5)), max: 10).count, 5)
    }

    func testBoundedOverAWeek() {
        var history = History()
        let resetsAt = NOW.addingTimeInterval(7 * 86400)
        for m in stride(from: 0, to: 7 * 1440, by: 1) {
            history = recordSample(history, key: "weekly", window: UsageWindow(percent: Double(m) / 120, resetsAt: resetsAt),
                                   lengthHours: 168, now: NOW.addingTimeInterval(Double(m) * 60)).history
        }
        let n = history.windows["weekly"]!.samples.count
        XCTAssertLessThanOrEqual(n, History.maxSamples)
        XCTAssertGreaterThanOrEqual(n, History.maxSamples / 2)
        XCTAssertLessThan(history.serialized().count, 20000)
    }

    func testParseRoundTripAndJunk() {
        let (h, _) = build([(-10, 10), (0, 12)])
        XCTAssertEqual(History.parse(h.serialized()), h)
        XCTAssertEqual(History.parse(Data("not json".utf8)), History())
        XCTAssertEqual(History.parse(nil), History())
        XCTAssertEqual(History.parse(Data(#"{"version": 99, "windows": {}}"#.utf8)), History())
        let messy = History.parse(Data("""
        {"version": 1, "windows": {
          "session": {"resetsAt": "soon", "samples": [{"t": 5, "p": 2}, {"t": "x", "p": 1}, null, {"t": 1, "p": 1}]},
          "weekly": "nope"}}
        """.utf8))
        XCTAssertEqual(messy.windows.keys.sorted(), ["session"])
        XCTAssertNil(messy.windows["session"]?.resetsAt)
        XCTAssertEqual(messy.windows["session"]?.samples, [Sample(t: 1, p: 1), Sample(t: 5, p: 2)])
    }

    func testReadsGnomeHistoryFile() {
        // The GNOME extension writes the same format; a copied file still loads.
        let h = History.parse(Data(#"{"version":1,"windows":{"session":{"resetsAt":1797778800000,"samples":[{"t":1797770000000,"p":12.5}]}}}"#.utf8))
        XCTAssertEqual(h.windows["session"]?.samples.first?.p, 12.5)
    }

    func testSamplesFor() {
        let (h, _) = build([(-10, 10), (0, 12)], resetsAt: min(5))
        XCTAssertEqual(samplesFor(h, key: "session", lengthHours: 5, now: NOW).count, 2)
        XCTAssertTrue(samplesFor(h, key: "session", lengthHours: 5, now: min(6)).isEmpty)
        XCTAssertTrue(samplesFor(h, key: "weekly", lengthHours: 168, now: NOW).isEmpty)
        XCTAssertTrue(samplesFor(nil, key: "session", lengthHours: 5, now: NOW).isEmpty)
    }

    func testBurnRate() {
        let samples = [-25.0, -20, -15, -10, -5, 0].map { Sample(t: T + $0 * 60000, p: 40 + ($0 + 25) * 0.4) }
        XCTAssertEqual(burnRate(samples, now: NOW)!, 24, accuracy: 1e-6)
        XCTAssertEqual(burnRate([Sample(t: T - 90 * 60000, p: 0)] + samples, now: NOW)!, 24, accuracy: 1e-6)
        let s = { (m: Double) in Sample(t: T + m * 60000, p: 10 - m) }
        XCTAssertNil(burnRate([], now: NOW))
        XCTAssertNil(burnRate([s(-10), s(0)], now: NOW))
        XCTAssertNil(burnRate([s(-6), s(-3), s(0)], now: NOW))
        XCTAssertNil(burnRate([s(-60), s(-50), s(-40)], now: NOW))
        XCTAssertNotNil(burnRate([s(-12), s(-6), s(0)], now: NOW))
        XCTAssertEqual(burnRate([-20.0, -10, 0].map { Sample(t: T + $0 * 60000, p: 30) }, now: NOW), 0)
        XCTAssertEqual(burnRate([-20.0, -10, 0].map { Sample(t: T + $0 * 60000, p: 30 - $0) }, now: NOW), 0)
    }

    func testSparklineSegments() {
        let samples = [-150.0, -120, -115, -10, 0].map { Sample(t: T + $0 * 60000, p: 50) }
        let segs = sparklineSegments(samples, resetsAt: RESET, lengthHours: 5, gapMs: 40 * 60000, now: NOW)
        XCTAssertEqual(segs.count, 2)
        XCTAssertEqual(segs[0].map { ($0.x * 100).rounded() }, [0, 10, 12])
        XCTAssertEqual(segs[1].map { ($0.x * 100).rounded() }, [47, 50])
        XCTAssertEqual(segs[1][1].y, 0.5)

        let clamped = sparklineSegments([Sample(t: T - 3600e3, p: 120), Sample(t: T, p: -5)], resetsAt: nil, lengthHours: 5, gapMs: 3600e3, now: NOW)
        XCTAssertEqual(clamped.count, 1)
        XCTAssertEqual(clamped[0].map(\.x), [0.8, 1])
        XCTAssertEqual(clamped[0].map(\.y), [1, 0])
    }

    func testFormatRate() {
        XCTAssertEqual(formatRate(nil), "")
        XCTAssertEqual(formatRate(0), "Idle lately")
        XCTAssertEqual(formatRate(0.01), "Idle lately")
        XCTAssertEqual(formatRate(4.26), "+4.3% per hour lately")
        XCTAssertEqual(formatRate(18.4), "+18% per hour lately")
        XCTAssertEqual(formatRate(0.5, unit: "day"), "+12% per day lately")
    }
}
