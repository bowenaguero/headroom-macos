// SPDX-License-Identifier: MIT
// Ported from the GNOME extension's tests/polling.test.js and tests/panel.test.js.

import Foundation
import XCTest
@testable import HeadroomCore

private let T = NOW
private func hoursFromNow(_ h: Double) -> Date { T.addingTimeInterval(h * 3600) }
private let THRESHOLDS = [75, 90, 95]

private func usage(_ session: Double?, _ weekly: Double = 20, models: [ModelWindow] = [], extra: ExtraUsage? = nil) -> Usage {
    Usage(session: session.map { UsageWindow(percent: $0, resetsAt: hoursFromNow(3)) },
          weekly: UsageWindow(percent: weekly, resetsAt: hoursFromNow(72)),
          models: models, extra: extra)
}

private func after(_ readings: Usage...) -> PollState {
    readings.reduce(PollState()) { $0.observe($1) }
}

private func plan(_ state: PollState, _ u: Usage, base: Double = 300, adaptive: Bool = true, idle: Double = 0) -> PollPlan {
    nextInterval(base: base, adaptive: adaptive, state: state, usage: u, thresholds: THRESHOLDS, idleSeconds: idle, now: T)
}

final class PollingTests: XCTestCase {
    func testWindowsOf() {
        let u = usage(10, 20, models: [ModelWindow(key: "opus", label: "Opus", percent: 30, resetsAt: nil)],
                      extra: ExtraUsage(used: 5, limit: 20, currency: "USD"))
        XCTAssertEqual(windowsOf(u).map(\.key), ["session", "weekly", "model:opus", "extra"])
        XCTAssertEqual(windowsOf(u).map(\.percent), [10, 20, 30, 25])
        XCTAssertEqual(windowsOf(usage(10, 20, extra: ExtraUsage(used: 5, limit: nil, currency: "USD"))).count, 2)
        XCTAssertTrue(windowsOf(nil).isEmpty)
    }

    func testObserve() {
        var s = after(usage(10))
        XCTAssertEqual(s.unchanged, 0)
        XCTAssertFalse(s.changed)
        s = after(usage(10), usage(10), usage(10))
        XCTAssertEqual(s.unchanged, 2)
        s = s.observe(usage(11))
        XCTAssertEqual(s.unchanged, 0)
        XCTAssertTrue(s.changed)
        XCTAssertTrue(after(usage(10), usage(nil)).changed)
    }

    func testFailures() {
        var s = after(usage(10)).observeFailure().observeFailure()
        XCTAssertEqual(s.failures, 2)
        XCTAssertEqual(s.percents?["session"], 10)
        s = s.observe(usage(10))
        XCTAssertEqual(s.failures, 0)
        XCTAssertEqual(s.unchanged, 1)
    }

    func testIsNearLimit() {
        XCTAssertTrue(isNearLimit(usage(70), thresholds: THRESHOLDS))
        XCTAssertTrue(isNearLimit(usage(74.9), thresholds: THRESHOLDS))
        XCTAssertFalse(isNearLimit(usage(69.9), thresholds: THRESHOLDS))
        XCTAssertFalse(isNearLimit(usage(80), thresholds: THRESHOLDS))
        XCTAssertTrue(isNearLimit(usage(96), thresholds: THRESHOLDS))
        XCTAssertTrue(isNearLimit(usage(10, 88), thresholds: THRESHOLDS))
        XCTAssertFalse(isNearLimit(usage(100), thresholds: THRESHOLDS))
        XCTAssertTrue(isNearLimit(usage(97), thresholds: []))
        XCTAssertFalse(isNearLimit(usage(72), thresholds: []))
    }

    func testNextInterval() {
        XCTAssertEqual(plan(after(usage(10), usage(20)), usage(90), adaptive: false), PollPlan(seconds: 300, reason: .steady))
        XCTAssertEqual(plan(after(usage(10)), usage(10)), PollPlan(seconds: 300, reason: .steady))
        XCTAssertEqual(plan(after(usage(10), usage(12)), usage(12)), PollPlan(seconds: 150, reason: .active))
        XCTAssertEqual(plan(after(usage(70)), usage(70)), PollPlan(seconds: 75, reason: .near))
        XCTAssertEqual(plan(after(usage(70)), usage(70), base: 60).seconds, Polling.minInterval)
        XCTAssertEqual(plan(after(usage(10), usage(12)), usage(12), base: 90).seconds, Polling.minInterval)
    }

    func testQuietAndAway() {
        let u = usage(10)
        XCTAssertEqual(plan(after(u, u, u, u), u), PollPlan(seconds: 600, reason: .quiet))
        XCTAssertEqual(plan(after(u, u, u, u, u, u, u), u), PollPlan(seconds: 1200, reason: .quiet))
        XCTAssertEqual(plan(after(u, u, u, u, u, u, u), u, base: 1800).seconds, Polling.maxInterval)
        XCTAssertEqual(slowestInterval(base: 300), 1200)
        XCTAssertEqual(slowestInterval(base: 3600), 3600)
        XCTAssertEqual(plan(after(u), u, idle: Polling.awayAfter), PollPlan(seconds: 1200, reason: .away))
        XCTAssertEqual(plan(after(u), u, idle: Polling.awayAfter - 1).reason, .steady)
        XCTAssertEqual(plan(after(usage(72), usage(72)), usage(72), idle: 3600).reason, .away)
        XCTAssertEqual(plan(after(usage(10), usage(15)), usage(15), idle: 3600).reason, .active)
        XCTAssertEqual(plan(after(usage(70), usage(72)), usage(72), idle: 3600).reason, .near)
    }

    func testResetPullsCheckIn() {
        var u = usage(40)
        u.session?.resetsAt = T.addingTimeInterval(200)
        XCTAssertEqual(plan(after(u, u, u, u), u), PollPlan(seconds: 230, reason: .reset))
        u.session?.resetsAt = T.addingTimeInterval(5)
        XCTAssertEqual(plan(after(u, u, u, u), u).seconds, Polling.minInterval)
        var z = usage(0)
        z.session?.resetsAt = T.addingTimeInterval(100)
        XCTAssertEqual(plan(after(z), z).reason, .steady)
        var v = usage(40)
        v.session?.resetsAt = T.addingTimeInterval(-100)
        XCTAssertEqual(plan(after(v), v).reason, .steady)
        XCTAssertEqual(plan(after(usage(10)), usage(10), base: 5).seconds, Polling.minInterval)
        XCTAssertEqual(plan(after(usage(10)), usage(10), base: 99999).seconds, Polling.maxInterval)
    }

    func testErrorInterval() {
        XCTAssertEqual([1, 2, 3, 4].map { errorInterval(base: 300, failures: $0) }, [60, 120, 240, 480])
        XCTAssertEqual(errorInterval(base: 300, failures: 10), 900)
        XCTAssertEqual(errorInterval(base: 1800, failures: 10), 1800)
        XCTAssertEqual(errorInterval(base: 300, failures: 3, auth: true), 300)
        XCTAssertEqual(errorInterval(base: 300, failures: 1, rateLimited: true, retryAfter: 120), 120)
        XCTAssertEqual(errorInterval(base: 300, failures: 1, rateLimited: true, retryAfter: 1), Polling.minInterval)
        XCTAssertEqual(errorInterval(base: 300, failures: 1, rateLimited: true, retryAfter: 86400), Polling.maxInterval)
        XCTAssertEqual([1, 2, 3, 4, 5].map { errorInterval(base: 120, failures: $0, rateLimited: true) }, [300, 600, 1200, 2400, 3600])
        XCTAssertEqual(errorInterval(base: 900, failures: 1, rateLimited: true), 900)
    }

    func testParseRetryAfter() {
        XCTAssertEqual(parseRetryAfter("120", now: T), 120)
        XCTAssertEqual(parseRetryAfter(" 0 ", now: T), 0)
        XCTAssertEqual(parseRetryAfter("Sun, 20 Dec 2026 12:02:00 GMT", now: T), 120)
        XCTAssertEqual(parseRetryAfter("Sun, 20 Dec 2026 11:00:00 GMT", now: T), 0)
        XCTAssertNil(parseRetryAfter(nil, now: T))
        XCTAssertNil(parseRetryAfter("soon", now: T))
    }

    // Panel

    func testPanelChoices() {
        let u = usage(10, 20, models: [ModelWindow(key: "opus", label: "Opus", percent: 30, resetsAt: nil)])
        let choices = panelChoices(u)
        XCTAssertEqual(choices.map(\.key), ["session", "weekly", "model:opus"])
        XCTAssertEqual(choices.map(\.tag), ["", "Week", "Opus"])
        XCTAssertEqual(panelChoices(u, includeModels: false).count, 2)
        XCTAssertEqual(resolvePanelChoice(choices, selected: "model:opus")?.percent, 30)
        XCTAssertEqual(resolvePanelChoice(choices, selected: "model:fable")?.key, "session")
        XCTAssertEqual(resolvePanelChoice(choices, selected: autoPanelLimit)?.key, "session")
        XCTAssertNil(resolvePanelChoice([], selected: "weekly"))
    }

    func testCycleChoice() {
        let u = usage(10, 20, models: [ModelWindow(key: "opus", label: "Opus", percent: 30, resetsAt: nil)])
        let choices = panelChoices(u)
        XCTAssertEqual(cycleChoice(choices, selected: "auto", step: 1), "weekly")
        XCTAssertEqual(cycleChoice(choices, selected: "model:opus", step: 1), "session")
        XCTAssertEqual(cycleChoice(choices, selected: "session", step: -1), "model:opus")
        XCTAssertNil(cycleChoice(Array(choices.prefix(1)), selected: "session", step: 1))
        XCTAssertNil(cycleChoice(choices, selected: "session", step: 0))
    }

    func testAccumulateScroll() {
        XCTAssertEqual(accumulateScroll(pending: 0, delta: 1).steps, 1)
        let a = accumulateScroll(pending: 0, delta: 0.4)
        XCTAssertEqual(a.steps, 0)
        let b = accumulateScroll(pending: a.pending, delta: 0.7)
        XCTAssertEqual(b.steps, 1)
        XCTAssertEqual(b.pending, 0.1, accuracy: 1e-9)
        XCTAssertEqual(accumulateScroll(pending: 0, delta: -2.5).steps, -2)
    }

    func testScrollStepper() {
        var s = ScrollStepper()
        // One step per wheel notch, whatever its speed; down is the next limit.
        XCTAssertEqual(s.add(deltaY: -0.1, precise: false), 1)
        XCTAssertEqual(s.add(deltaY: 7, precise: false), -1)
        XCTAssertEqual(s.add(deltaY: 0, precise: false), 0)
        // Trackpad travel adds up, and a new gesture starts over.
        XCTAssertEqual(s.add(deltaY: -20, precise: true), 0)
        XCTAssertEqual(s.add(deltaY: -20, precise: true), 1)
        s.reset()
        XCTAssertEqual(s.add(deltaY: -20, precise: true), 0)
    }

    func testParseThresholds() {
        XCTAssertEqual(parseThresholds("95, 75 90%,75"), [75, 90, 95])
        XCTAssertNil(parseThresholds(""))
        XCTAssertNil(parseThresholds("75, abc"))
        XCTAssertNil(parseThresholds("0, 90"))
        XCTAssertNil(parseThresholds("101"))
        XCTAssertNil(parseThresholds("7.5"))
    }
}
