// SPDX-License-Identifier: MIT
//
// Which limit the menu bar shows, and how to step between limits.

import Foundation

/// The `panelLimit` value that follows the most pressing window.
public let autoPanelLimit = "auto"
private let modelPrefix = "model:"

/// A limit the menu bar can show.
public struct PanelChoice: Equatable, Sendable {
    public var key: String
    public var label: String
    /// Short name drawn next to the percentage ("" for the session, and for
    /// the monthly limit, which is the only limit on its plan).
    public var tag: String
    public var percent: Double
    public var resetsAt: Date?
    public var hours: Double
}

/// The limits the menu bar can show, in order: session, weekly, then each
/// model, or the monthly spend limit on a plan that has only that.
public func panelChoices(_ usage: Usage?, includeModels: Bool = true, now: Date = Date()) -> [PanelChoice] {
    var choices: [PanelChoice] = []
    if let m = usage?.monthly(now: now), let r = m.resetsAt {
        choices.append(PanelChoice(key: "monthly", label: "Monthly", tag: "", percent: m.percent, resetsAt: r, hours: monthHours(endingAt: r)))
    }
    if let s = usage?.session {
        choices.append(PanelChoice(key: "session", label: "Session", tag: "", percent: s.percent, resetsAt: s.resetsAt, hours: sessionHours))
    }
    if let w = usage?.weekly {
        choices.append(PanelChoice(key: "weekly", label: "Weekly", tag: "Week", percent: w.percent, resetsAt: w.resetsAt, hours: weekHours))
    }
    if includeModels {
        for m in usage?.models ?? [] {
            choices.append(PanelChoice(key: modelPrefix + m.key, label: m.label, tag: m.label, percent: m.percent, resetsAt: m.resetsAt, hours: weekHours))
        }
    }
    return choices
}

/// Every `panelLimit` value with a name, for the settings.
public func panelLimitOptions() -> [(value: String, title: String)] {
    [(autoPanelLimit, "Automatic"), ("session", "Session"), ("weekly", "Weekly"), ("monthly", "Monthly spend")] +
        models.map { (modelPrefix + $0.key, "\($0.label) weekly") }
}

/// The limit to show for a `panelLimit` value. One not on offer right now falls back to automatic.
public func resolvePanelChoice(_ choices: [PanelChoice], selected: String) -> PanelChoice? {
    if !selected.isEmpty, selected != autoPanelLimit, let match = choices.first(where: { $0.key == selected }) {
        return match
    }
    return choices.first
}

/// Steps to the next or previous limit, wrapping around. Nil when there is nothing to switch to.
public func cycleChoice(_ choices: [PanelChoice], selected: String, step: Int) -> String? {
    guard choices.count >= 2, step != 0, let current = resolvePanelChoice(choices, selected: selected),
          let i = choices.firstIndex(of: current) else { return nil }
    let n = choices.count
    let next = (((i + step.signum()) % n) + n) % n
    return choices[next].key
}

/// Turns the scroll events of a wheel or a trackpad into steps between limits:
/// one step per wheel notch, and one per `pointsPerStep` of trackpad travel.
public struct ScrollStepper: Sendable {
    static let pointsPerStep: Double = 30
    private var pending: Double = 0

    public init() {}

    /// Forgets a partial step, when a new gesture starts.
    public mutating func reset() { pending = 0 }

    /// - Parameters:
    ///   - deltaY: vertical delta as AppKit reports it, positive for up
    ///   - precise: whether the delta is in points, as from a trackpad
    /// - Returns: +1 or more for the next limit, -1 or less for the previous
    public mutating func add(deltaY: Double, precise: Bool) -> Int {
        guard deltaY.isFinite, deltaY != 0 else { return 0 }
        // A notch reports anything from 0.1 up, depending on its speed.
        guard precise else { return deltaY > 0 ? -1 : 1 }
        let r = accumulateScroll(pending: pending, delta: -deltaY / Self.pointsPerStep)
        pending = r.pending
        return r.steps
    }
}

/// Turns smooth scroll deltas into whole steps, carrying the remainder.
public func accumulateScroll(pending: Double, delta: Double) -> (steps: Int, pending: Double) {
    guard delta.isFinite else { return (0, pending) }
    let total = pending + delta
    let steps = Int(total.rounded(.towardZero))
    return (steps, total - Double(steps))
}
