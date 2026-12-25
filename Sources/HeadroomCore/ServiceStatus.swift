// SPDX-License-Identifier: MIT
//
// Reads Claude's public status page (https://status.claude.com/api) and picks
// out problems with Claude Code. UsageClient makes the request. A port of the
// GNOME extension's lib/status.js.

import Foundation

private let component = "Claude Code"

private let titles = [
    "degraded_performance": "Claude Code is having problems",
    "partial_outage": "Claude Code is having problems",
    "major_outage": "Claude Code is down",
    "under_maintenance": "Claude Code is under maintenance",
]

/// What is wrong with Claude Code.
public struct ServiceProblem: Equatable, Sendable {
    public var title: String
    /// The status page's own words, or "".
    public var detail: String
    public var since: Date?

    public init(title: String, detail: String = "", since: Date? = nil) {
        self.title = title
        self.detail = detail
        self.since = since
    }

    /// Reads the status page's summary.json; nil when nothing is wrong with
    /// Claude Code.
    public static func parse(_ json: Any) -> ServiceProblem? {
        let json = json as? JSON
        func list(_ v: Any?) -> [JSON] { v as? [JSON] ?? [] }
        func affects(_ i: JSON) -> Bool { list(i["components"]).contains { $0["name"] as? String == component } }
        func problem(_ title: String, _ i: JSON?) -> ServiceProblem {
            ServiceProblem(title: title, detail: i?["name"] as? String ?? "",
                           since: (i?["started_at"] as? String ?? i?["created_at"] as? String).flatMap(parseISODate))
        }

        let state = list(json?["components"]).first { $0["name"] as? String == component }?["status"] as? String
        let title = state.flatMap { titles[$0] }
        if state == "under_maintenance", let title {
            return problem(title, list(json?["scheduled_maintenances"]).first { affects($0) && $0["status"] as? String != "completed" })
        }
        // Once a fix is only being watched, the service itself is back. If it
        // isn't, its own state still says so.
        let over = ["monitoring", "resolved", "postmortem"]
        let incidents = list(json?["incidents"]).filter(affects)
        let incident = incidents.first { $0["impact"] as? String != "none" && !over.contains($0["status"] as? String ?? "") }
        if let title { return problem(title, incident ?? incidents.first) }
        return incident.map { problem(titles["degraded_performance"]!, $0) }
    }
}
