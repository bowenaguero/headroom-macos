// SPDX-License-Identifier: MIT
// A plan whose only limit is a monthly spend cap, such as a Claude Enterprise seat.

import Foundation
import XCTest
@testable import HeadroomCore

/// The shape of /api/oauth/usage for an Enterprise seat with only a monthly
/// cap ($18.02 of $300.00), trimmed to the fields that matter.
private let enterprise = """
{
  "five_hour": null, "seven_day": null, "seven_day_opus": null, "seven_day_sonnet": null,
  "extra_usage": {"is_enabled": true, "monthly_limit": 30000, "used_credits": 1802.0,
                  "utilization": 6.006666666666667, "currency": "USD", "decimal_places": 2,
                  "spend_limit_reached": false},
  "limits": [],
  "spend": {"used": {"amount_minor": 1802, "currency": "USD", "exponent": 2},
            "limit": {"amount_minor": 30000, "currency": "USD", "exponent": 2},
            "percent": 6, "enabled": true}
}
"""

final class MonthlyLimitTests: XCTestCase {
    func testEnterpriseSeatLeadsWithTheMonthlyLimit() throws {
        let u = try parseUsage(json(enterprise))
        XCTAssertNil(u.session)
        XCTAssertNil(u.weekly)
        XCTAssertEqual(u.extra, ExtraUsage(used: 18.02, limit: 300, currency: "USD"))

        let m = try XCTUnwrap(u.monthly(now: NOW))
        XCTAssertEqual(m.percent, 6.0067, accuracy: 0.001)
        XCTAssertEqual(m.resetsAt, parseISODate("2027-01-01T00:00:00Z"))

        let p = try XCTUnwrap(primaryWindow(u, now: NOW))
        XCTAssertEqual(p.kind, .monthly)
        XCTAssertEqual(p.historyKey, "monthly")
        XCTAssertEqual(p.hours, 31 * 24)

        let choices = panelChoices(u, now: NOW)
        XCTAssertEqual(choices.map(\.key), ["monthly"])
        XCTAssertEqual(choices.first?.tag, "")
    }

    func testSpendBlockAloneIsEnough() throws {
        let u = try parseUsage(json("""
        {"five_hour": null, "seven_day": null, "extra_usage": null,
         "spend": {"used": {"amount_minor": 4550, "currency": "EUR", "exponent": 2},
                   "limit": {"amount_minor": 10000, "currency": "EUR", "exponent": 2}, "enabled": true}}
        """))
        XCTAssertEqual(u.extra, ExtraUsage(used: 45.5, limit: 100, currency: "EUR"))
        XCTAssertEqual(primaryWindow(u, now: NOW)?.kind, .monthly)
        XCTAssertNil(parseSpend(json(#"{"enabled": false, "used": {"amount_minor": 1}}"#)))
    }

    func testExtraUsageOnTopOfAPlanIsNotTheLimit() throws {
        let u = try parseUsage(json("""
        {"five_hour": {"utilization": 30, "resets_at": "2026-12-20T15:00:00Z"},
         "extra_usage": {"is_enabled": true, "monthly_limit": 30000, "used_credits": 1802}}
        """))
        XCTAssertNil(u.monthly(now: NOW))
        XCTAssertEqual(primaryWindow(u, now: NOW)?.kind, .session)
        XCTAssertFalse(panelChoices(u, now: NOW).contains { $0.key == "monthly" })
    }

    func testNoCapMeansNoMonthlyLimit() throws {
        let u = try parseUsage(json(#"{"five_hour": null, "seven_day": null, "extra_usage": {"is_enabled": true, "used_credits": 500}}"#))
        XCTAssertNil(u.monthly(now: NOW))
        XCTAssertNil(primaryWindow(u, now: NOW))
    }

    func testMonthBoundaries() {
        XCTAssertEqual(nextMonthStart(after: parseISODate("2026-02-10T08:00:00Z")!), parseISODate("2026-03-01T00:00:00Z"))
        XCTAssertEqual(nextMonthStart(after: parseISODate("2026-12-31T23:59:59Z")!), parseISODate("2027-01-01T00:00:00Z"))
        XCTAssertEqual(monthHours(endingAt: parseISODate("2026-03-01T00:00:00Z")!), 28 * 24)
    }

    func testMonthlyForecast() throws {
        // 20 days into a 31-day month with 80% spent: runs out before the reset.
        let now = parseISODate("2026-12-21T00:00:00Z")!
        let window = UsageWindow(percent: 80, resetsAt: nextMonthStart(after: now))
        let f = try XCTUnwrap(forecast(window, lengthHours: 31 * 24, now: now))
        XCTAssertEqual(f.state, .hot)
        XCTAssertEqual(f.basis, .average)
    }

    func testMoneyHelpers() {
        XCTAssertEqual(formatMoneyCompact(300), "$300")
        XCTAssertEqual(formatMoneyCompact(18.02), "$18.02")
        XCTAssertEqual(formatMoneyCompact(45, currency: "EUR"), "€45")

        let extra = ExtraUsage(used: 18.02, limit: 300, currency: "USD")
        let reset = parseISODate("2027-01-01T00:00:00Z")!
        // 281.98 left over 11.5 days.
        XCTAssertEqual(dailyBudget(extra, resetsAt: reset, now: NOW)!, 281.98 / 11.5, accuracy: 0.001)
        // The last day counts as a whole day.
        XCTAssertEqual(dailyBudget(extra, resetsAt: reset, now: reset.addingTimeInterval(-3600))!, 281.98, accuracy: 0.001)
        XCTAssertNil(dailyBudget(ExtraUsage(used: 300, limit: 300, currency: "USD"), resetsAt: reset, now: NOW))

        // 0.0583% an hour of $300 is $4.20 a day.
        XCTAssertEqual(formatSpendRate(4.2 / 300 * 100 / 24, limit: 300), "Spending $4.20 a day")
        XCTAssertEqual(formatSpendRate(0, limit: 300), "Idle lately")
        XCTAssertEqual(formatSpendRate(nil, limit: 300), "")
    }
}
