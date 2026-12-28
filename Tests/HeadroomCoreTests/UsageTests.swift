// SPDX-License-Identifier: MIT
// Ported from the GNOME extension's tests/usage.test.js.

import Foundation
import XCTest
@testable import HeadroomCore

let NOW = parseISODate("2026-12-20T12:00:00Z")!

func json(_ text: String) -> Any { try! JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]) }

final class UsageTests: XCTestCase {
    func testParseUtilization() {
        XCTAssertEqual(parseUtilization(42), 42)
        XCTAssertEqual(parseUtilization(12.5), 12.5)
        XCTAssertEqual(parseUtilization(" 37% "), 37)
        XCTAssertNil(parseUtilization("abc"))
        XCTAssertNil(parseUtilization(""))
        XCTAssertNil(parseUtilization(nil))
        XCTAssertNil(parseUtilization(Double.nan))
    }

    func testTightestWeeklyIsTheOneThatRunsOutFirstElseTheFullestOrTheTotal() {
        // Half the week has passed.
        let half = NOW.addingTimeInterval(84 * 3600)
        func limit(_ name: String, _ percent: Double, _ resetsAt: Date?) -> WeeklyLimit {
            WeeklyLimit(key: name, name: name, window: UsageWindow(percent: percent, resetsAt: resetsAt))
        }
        func find(_ limits: WeeklyLimit...) -> String? {
            tightestWeekly(limits, now: NOW).map { "\($0.limit.name)\($0.runsOutAt == nil ? "" : " runs out")" }
        }
        XCTAssertNil(find())
        XCTAssertEqual(find(limit("All", 46, half), limit("Opus", 50, half)), "All", "at or under pace")
        XCTAssertEqual(find(limit("All", 60, half), limit("Opus", 76, half)), "Opus runs out")
        XCTAssertEqual(find(limit("All", 100, half), limit("Opus", 90, half)), "All runs out", "already reached")
        XCTAssertEqual(find(limit("All", 40, half), limit("Opus", 90, nil)), "Opus", "high, with no reset time")
        // 80% halfway: the rest takes a quarter as long as it took so far.
        XCTAssertEqual(tightestWeekly([limit("Opus", 80, half)], now: NOW)?.runsOutAt, NOW.addingTimeInterval(21 * 3600))
        // Early in the week the average says little.
        XCTAssertEqual(find(limit("All", 40, NOW.addingTimeInterval(150 * 3600))), "All", "too early")
    }

    func testParseResetTime() {
        XCTAssertEqual(parseResetTime("2026-12-20T15:00:00.123Z")?.timeIntervalSince1970, 1797778800.123)
        XCTAssertEqual(parseResetTime("2026-12-20T15:00:00.123456+00:00")?.timeIntervalSince1970 ?? 0, 1797778800.123, accuracy: 0.001)
        XCTAssertEqual(parseResetTime(1766242800)?.timeIntervalSince1970, 1766242800)
        XCTAssertEqual(parseResetTime(1766242800000)?.timeIntervalSince1970, 1766242800)
        XCTAssertNil(parseResetTime("not a date"))
        XCTAssertNil(parseResetTime(nil))
        XCTAssertNil(parseResetTime(NSNull()))
    }

    func testParseUsageLegacyFields() throws {
        let u = try parseUsage(json("""
        {"five_hour": {"utilization": 41, "resets_at": "2026-12-20T14:00:00Z"},
         "seven_day": {"utilization": 12.5, "resets_at": "2026-12-24T18:00:00Z"},
         "seven_day_opus": {"utilization": 30, "resets_at": null},
         "seven_day_sonnet": null}
        """))
        XCTAssertEqual(u.session?.percent, 41)
        XCTAssertEqual(u.session?.resetsAt, parseISODate("2026-12-20T14:00:00Z"))
        XCTAssertEqual(u.weekly?.percent, 12.5)
        XCTAssertEqual(u.models.map(\.key), ["opus"])
        XCTAssertEqual(u.models.map(\.percent), [30])
        XCTAssertNil(u.extra)
    }

    func testParseUsageLimitsOverrideLegacy() throws {
        let u = try parseUsage(json("""
        {"five_hour": {"utilization": 5, "resets_at": null},
         "seven_day": {"utilization": 10, "resets_at": null},
         "seven_day_opus": {"utilization": 1},
         "limits": [
           {"kind": "weekly_scoped", "percent": 73, "resets_at": "2026-12-25T00:00:00Z",
            "scope": {"model": {"id": null, "display_name": "Fable"}}},
           {"kind": "weekly_scoped", "percent": "44", "scope": {"model": {"id": "claude-opus-5-5", "display_name": "Opus"}}},
           {"kind": "weekly_scoped", "percent": 9, "scope": {"model": {"id": null, "display_name": "Unknown"}}},
           {"kind": "session", "percent": 99}
         ]}
        """))
        XCTAssertEqual(u.models.map(\.key), ["fable", "opus"])
        XCTAssertEqual(u.models.map(\.label), ["Fable", "Opus"])
        XCTAssertEqual(u.models.map(\.percent), [73, 44])
        XCTAssertEqual(u.models[0].resetsAt, parseISODate("2026-12-25T00:00:00Z"))
    }

    func testNoSessionWindow() throws {
        let u = try parseUsage(json(#"{"five_hour": null, "seven_day": {"utilization": 22}}"#))
        XCTAssertNil(u.session)
        XCTAssertEqual(primaryWindow(u)?.kind, .weekly)
        XCTAssertEqual(primaryWindow(u)?.percent, 22)
    }

    func testParseUsageRejectsNonObjects() {
        XCTAssertThrowsError(try parseUsage(nil))
        XCTAssertThrowsError(try parseUsage(json("[]")))
    }

    func testParseExtraUsage() {
        XCTAssertEqual(parseExtraUsage(json(#"{"is_enabled": true, "used_credits": 1234, "monthly_credit_limit": 5000, "currency": "EUR"}"#)),
                       ExtraUsage(used: 12.34, limit: 50, currency: "EUR"))
        XCTAssertEqual(parseExtraUsage(json(#"{"is_enabled": true, "used_credits": 0, "monthly_limit": null}"#)),
                       ExtraUsage(used: 0, limit: nil, currency: "USD"))
        XCTAssertNil(parseExtraUsage(json(#"{"is_enabled": false, "used_credits": 10}"#)))
        XCTAssertNil(parseExtraUsage(nil))
    }

    func testPrimaryWindowPrefersSession() {
        let u = Usage(session: UsageWindow(percent: 3, resetsAt: nil), weekly: UsageWindow(percent: 9, resetsAt: nil))
        XCTAssertEqual(primaryWindow(u)?.kind, .session)
        XCTAssertNil(primaryWindow(nil))
    }

    func testFormatCountdown() {
        let at = { (m: Double) in NOW.addingTimeInterval(m * 60) }
        XCTAssertEqual(formatCountdown(at(0), now: NOW), "now")
        XCTAssertEqual(formatCountdown(at(-5), now: NOW), "now")
        XCTAssertEqual(formatCountdown(at(14), now: NOW), "14m")
        XCTAssertEqual(formatCountdown(at(120), now: NOW), "2h")
        XCTAssertEqual(formatCountdown(at(134), now: NOW), "2h 14m")
        XCTAssertEqual(formatCountdown(at(3 * 1440 + 240), now: NOW), "3d 4h")
        XCTAssertEqual(formatCountdown(at(2 * 1440), now: NOW), "2d")
        XCTAssertEqual(formatCountdown(nil, now: NOW), "")
    }

    func testElapsedFraction() {
        XCTAssertEqual(elapsedFraction(NOW.addingTimeInterval(2.5 * 3600), lengthHours: 5, now: NOW), 0.5)
        XCTAssertEqual(elapsedFraction(NOW.addingTimeInterval(10 * 3600), lengthHours: 5, now: NOW), 0)
        XCTAssertEqual(elapsedFraction(NOW.addingTimeInterval(-1), lengthHours: 5, now: NOW), 1)
        XCTAssertNil(elapsedFraction(nil, lengthHours: 5, now: NOW))
    }

    func testSeverity() {
        XCTAssertEqual([0, 74.9, 75, 89, 90, 94, 95, 120].map(severity),
                       [.ok, .ok, .warn, .warn, .high, .high, .critical, .critical])
    }

    func testCrossedThresholds() {
        XCTAssertEqual(crossedThresholds(previous: 70, percent: 92, thresholds: [95, 75, 90]), [75, 90])
        XCTAssertEqual(crossedThresholds(previous: 80, percent: 85, thresholds: [75, 90]), [])
        XCTAssertEqual(crossedThresholds(previous: nil, percent: 76, thresholds: [75]), [75])
        XCTAssertEqual(crossedThresholds(previous: 96, percent: 10, thresholds: [75]), [])
        XCTAssertEqual(crossedThresholds(previous: 10, percent: 100, thresholds: [0, 100]), [100])
    }

    func testFormatPercentAndMoney() {
        XCTAssertEqual(formatPercent(41.6), "42%")
        XCTAssertEqual(formatPercent(41.6, showRemaining: true), "58%")
        XCTAssertEqual(formatPercent(130, showRemaining: true), "0%")
        XCTAssertEqual(formatMoney(12.3, currency: "USD"), "$12.30")
        XCTAssertEqual(formatMoney(5, currency: "JPY"), "5.00 JPY")
    }

    func testParseCredentials() throws {
        let future = (NOW.timeIntervalSince1970 + 3600) * 1000
        let c = try parseCredentials(#"{"claudeAiOauth": {"accessToken": "tok", "refreshToken": "r", "expiresAt": \#(Int(future)), "subscriptionType": "max"}}"#, now: NOW)
        XCTAssertEqual(c.accessToken, "tok")
        XCTAssertFalse(c.expired)
        XCTAssertEqual(c.plan, "max")

        let past = Int(NOW.timeIntervalSince1970 * 1000) - 1
        XCTAssertTrue(try parseCredentials(#"{"claudeAiOauth": {"accessToken": "t", "expiresAt": \#(past)}}"#, now: NOW).expired)

        XCTAssertThrowsError(try parseCredentials("{", now: NOW))
        XCTAssertThrowsError(try parseCredentials(#"{"claudeAiOauth":{}}"#, now: NOW))
    }

    func testPickOrganization() {
        let orgs = json(#"[{"uuid": "a", "capabilities": ["api"]}, {"uuid": "b", "capabilities": ["chat", "claude_max"]}]"#)
        XCTAssertEqual(pickOrganization(orgs)?["uuid"] as? String, "b")
        XCTAssertEqual(pickOrganization(orgs, current: "a")?["uuid"] as? String, "a")
        XCTAssertEqual(pickOrganization(orgs, current: "missing")?["uuid"] as? String, "b")
        XCTAssertEqual(pickOrganization(json(#"[{"uuid": "x"}]"#))?["uuid"] as? String, "x")
        XCTAssertNil(pickOrganization(json("[]")))
    }

    func testForecast() throws {
        let at = { (h: Double) in NOW.addingTimeInterval(h * 3600) }
        let w = { (p: Double, r: Date?) in UsageWindow(percent: p, resetsAt: r) }
        let hot = try XCTUnwrap(forecast(w(80, at(2.5)), lengthHours: 5, now: NOW))
        XCTAssertEqual(hot.state, .hot)
        XCTAssertEqual((hot.hitsLimitAt!.timeIntervalSince(NOW) / 60).rounded(), 38)
        XCTAssertEqual(forecast(w(40, at(2.5)), lengthHours: 5, now: NOW)?.state, .steady)
        XCTAssertEqual(forecast(w(10, at(2.5)), lengthHours: 5, now: NOW)?.state, .cool)
        XCTAssertEqual(forecast(w(0, at(2.5)), lengthHours: 5, now: NOW)?.state, .cool)
        XCTAssertEqual(forecast(w(100, at(2.5)), lengthHours: 5, now: NOW)?.state, .limited)
        XCTAssertNil(forecast(w(50, nil), lengthHours: 5, now: NOW))
        XCTAssertNil(forecast(w(50, at(-1)), lengthHours: 5, now: NOW))
        XCTAssertNil(forecast(w(50, at(6)), lengthHours: 5, now: NOW))
        XCTAssertEqual(forecast(w(80, at(2.5)), lengthHours: 5, now: NOW, ratePerHour: .nan)?.basis, .average)
    }

    func testForecastWithRecentRate() throws {
        let at = { (h: Double) in NOW.addingTimeInterval(h * 3600) }
        let w = { (p: Double, r: Date?) in UsageWindow(percent: p, resetsAt: r) }
        let idle = try XCTUnwrap(forecast(w(80, at(2.5)), lengthHours: 5, now: NOW, ratePerHour: 0))
        XCTAssertEqual(idle.state, .steady)
        XCTAssertEqual(idle.basis, .recent)
        let burst = try XCTUnwrap(forecast(w(20, at(2.5)), lengthHours: 5, now: NOW, ratePerHour: 40))
        XCTAssertEqual(burst.state, .hot)
        XCTAssertEqual((burst.hitsLimitAt!.timeIntervalSince(NOW) / 60).rounded(), 120)
        XCTAssertEqual(forecast(w(60, at(2.5)), lengthHours: 5, now: NOW, ratePerHour: 10)?.state, .steady)
        XCTAssertEqual(forecast(w(0, at(4.5)), lengthHours: 5, now: NOW, ratePerHour: 30)?.state, .hot)
        XCTAssertEqual(forecast(w(0, at(4.5)), lengthHours: 5, now: NOW, ratePerHour: 0)?.state, .cool)
        XCTAssertEqual(forecast(w(100, at(1)), lengthHours: 5, now: NOW, ratePerHour: 10)?.state, .limited)
    }

    func testShouldNotifyReset() {
        let ago = { (h: Double) in NOW.addingTimeInterval(-h * 3600) }
        XCTAssertTrue(shouldNotifyReset(WindowReset(peak: 92, last: 92, lastAt: ago(0.1)), minPeak: 75, lengthHours: 5, now: NOW))
        XCTAssertTrue(shouldNotifyReset(WindowReset(peak: 75, last: 70, lastAt: ago(0.1)), minPeak: 75, lengthHours: 5, now: NOW))
        XCTAssertFalse(shouldNotifyReset(WindowReset(peak: 60, last: 60, lastAt: ago(0.1)), minPeak: 75, lengthHours: 5, now: NOW))
        XCTAssertFalse(shouldNotifyReset(WindowReset(peak: 99, last: 99, lastAt: ago(6)), minPeak: 75, lengthHours: 5, now: NOW))
        XCTAssertTrue(shouldNotifyReset(WindowReset(peak: 99, last: 99, lastAt: ago(6)), minPeak: 75, lengthHours: 168, now: NOW))
        XCTAssertFalse(shouldNotifyReset(nil, minPeak: 75, lengthHours: 5, now: NOW))
    }

    func testFormatAgo() {
        let minutes: [Double] = [0.5, 4, 59, 61, 1800]
        XCTAssertEqual(minutes.map { formatAgo(NOW.addingTimeInterval(-$0 * 60), now: NOW) },
                       ["just now", "4 min ago", "59 min ago", "1 h ago", "1 d ago"])
        XCTAssertEqual(formatAgo(nil, now: NOW), "")
    }
}
