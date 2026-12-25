// SPDX-License-Identifier: MIT
// Ported from the GNOME extension's tests/status.test.js.

import Foundation
import XCTest
@testable import HeadroomCore

private let code: JSON = ["name": "Claude Code"]

private func parse(_ status: String, _ incidents: [JSON] = [], _ extra: JSON = [:]) -> ServiceProblem? {
    let page: JSON = [
        "components": [["name": "claude.ai", "status": "major_outage"], ["name": "Claude Code", "status": status]] as [JSON],
        "incidents": incidents,
    ]
    return ServiceProblem.parse(page.merging(extra) { $1 })
}

private func incident(_ extra: JSON = [:]) -> JSON {
    let base: JSON = [
        "name": "Elevated errors for multiple models", "status": "investigating", "impact": "major",
        "created_at": "2026-12-07T07:30:15.950Z", "components": [["name": "claude.ai"], code] as [JSON],
    ]
    return base.merging(extra) { $1 }
}

final class ServiceStatusTests: XCTestCase {
    func testNothingIsWrongWhileClaudeCodeWorks() {
        XCTAssertNil(parse("operational"))
        XCTAssertNil(parse("operational", [incident(["components": [["name": "claude.ai"]] as [JSON]])]), "someone else's problem")
        XCTAssertNil(parse("operational", [incident(["status": "monitoring"])]), "fixed and being watched")
        XCTAssertNil(parse("operational", [incident(["impact": "none"])]))
    }

    func testNamesTheProblemAndWhenItBegan() {
        XCTAssertEqual(parse("major_outage", [incident()]),
                       ServiceProblem(title: "Claude Code is down", detail: "Elevated errors for multiple models",
                                      since: parseISODate("2026-12-07T07:30:15.950Z")))
        XCTAssertEqual(parse("operational", [incident()])?.title, "Claude Code is having problems", "an incident can come before the state")
        XCTAssertEqual(parse("partial_outage"), ServiceProblem(title: "Claude Code is having problems"))
        XCTAssertEqual(parse("degraded_performance", [incident(["status": "monitoring"])])?.detail, "Elevated errors for multiple models")
    }

    func testMaintenanceIsItsOwnThing() {
        let work: JSON = ["name": "Database upgrade", "status": "in_progress", "components": [code],
                          "created_at": "2026-12-01T00:00:00Z", "started_at": "2026-12-07T00:00:00Z"]
        XCTAssertEqual(parse("under_maintenance", [], ["scheduled_maintenances": [work]]),
                       ServiceProblem(title: "Claude Code is under maintenance", detail: "Database upgrade", since: parseISODate("2026-12-07T00:00:00Z")))
    }

    func testAnythingUnexpectedIsNoProblem() {
        for json in [NSNull(), JSON(), [Any](), ["components": "x", "incidents": 3] as JSON] as [Any] {
            XCTAssertNil(ServiceProblem.parse(json))
        }
        XCTAssertNil(parse("something_new"))
    }
}
