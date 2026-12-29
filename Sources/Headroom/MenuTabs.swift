// SPDX-License-Identifier: MIT
//
// The part of the menu below the chart: sessions, limits and tokens, one at a
// time. Each tab says its latest number, so nothing hides behind the others.

import HeadroomCore
import SwiftUI

enum MenuTab: String, CaseIterable {
    case sessions, limits, tokens
}

extension WeeklyLimit {
    /// The key of the limit for all models together.
    static let total = "all"
}

extension AppModel {
    /// The weekly limits in menu order, without the total when the ring shows it.
    func weeklyLimits(models: Bool) -> [WeeklyLimit] {
        guard let usage else { return [] }
        let total = primary?.kind == .weekly ? nil : usage.weekly
        return (total.map { [WeeklyLimit(key: WeeklyLimit.total, name: "All models", window: $0)] } ?? [])
            + (models ? usage.models.map { WeeklyLimit(key: $0.key, name: $0.label, window: $0.window) } : [])
    }

    /// Extra usage. On a monthly-only plan the spend is the limit itself, not extra.
    var extraUsage: ExtraUsage? {
        guard let primary, primary.kind != .monthly else { return nil }
        return usage?.extra
    }
}

/// The tabs that have something to show, over what the chosen one holds.
struct MenuTabs: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var activity: ActivityModel
    @AppStorage(PrefKey.showRemaining) private var showRemaining = false
    @AppStorage(PrefKey.colorIndicator) private var colors = true
    @AppStorage(PrefKey.showModels) private var showModels = true
    @AppStorage(PrefKey.activityOffer) private var offer = true
    @AppStorage(PrefKey.localAnalytics) private var localAnalytics = true
    @AppStorage(PrefKey.localAnalyticsRange) private var localRange = LocalRange.today.rawValue

    private struct Item: Identifiable {
        var id: MenuTab
        var name: String
        var value: String
        /// Only for a number that means something.
        var color: Color?
    }

    var body: some View {
        let items = [sessions, limits, tokens].compactMap { $0 }
        // The chosen tab, or the first one while that has nothing to show.
        let selected = items.first { $0.id == model.tab }?.id ?? items.first?.id
        if let selected {
            HStack(spacing: 12) {
                ForEach(items) { item in
                    Button { model.tab = item.id } label: { EmptyView() }
                        .buttonStyle(TabStyle(name: item.name, value: item.value, color: item.color, selected: item.id == selected))
                        .accessibilityLabel(item.name)
                        .accessibilityValue(item.value)
                        .accessibilityAddTraits(item.id == selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            switch selected {
            case .sessions: ActivitySection(activity: activity)
            case .limits: LimitsPane().opacity(model.stale ? 0.6 : 1)
            case .tokens: if let ledger { TokensPane(ledger: ledger) }
            }
        }
    }

    private var sessions: Item? {
        guard activity.enabled else { return offer ? Item(id: .sessions, name: "Sessions", value: "Off") : nil }
        let waiting = activity.rows.filter { $0.kind == .attention }.count
        if waiting > 0 {
            return Item(id: .sessions, name: "Sessions", value: "\(waiting) need\(waiting == 1 ? "s" : "") you", color: Theme.blue900)
        }
        return Item(id: .sessions, name: "Sessions", value: activity.rows.isEmpty ? "None open" : "\(activity.rows.count) open")
    }

    /// The tightest weekly limit, or extra usage without any.
    private var limits: Item? {
        if let (limit, runsOutAt) = tightestWeekly(model.weeklyLimits(models: showModels), now: model.now) {
            let p = limit.window.percent
            // Quiet until it runs high, or will run out before it resets.
            return Item(id: .limits, name: limit.key == WeeklyLimit.total ? "Week" : "Week, \(limit.name)",
                        value: percentText(p, remaining: showRemaining),
                        color: warning(runsOutAt == nil ? p : max(75, p)))
        }
        return model.extraUsage.map { extra in
            Item(id: .limits, name: "Extra usage", value: formatMoneyCompact(extra.used, currency: extra.currency),
                 color: warning(extra.limit.map { extra.used / $0 * 100 } ?? 0))
        }
    }

    private func warning(_ percent: Double) -> Color? {
        colors && percent >= 75 ? Theme.text(percent, colors: true) : nil
    }

    private var ledger: UsageLedger? {
        localAnalytics ? model.ledger.flatMap { $0.size > 0 ? $0 : nil } : nil
    }

    private var tokens: Item? {
        guard let ledger else { return nil }
        let range = LocalRange(rawValue: localRange) ?? .today
        let s = ledger.summarize(since: rangeStart(range, now: model.now))
        return Item(id: .tokens, name: range == .today ? "Tokens today" : "Tokens, 7 days",
                    value: s.requests == 0 ? "None" : formatTokens(s.tokens))
    }
}

private func percentText(_ percent: Double, remaining: Bool) -> String {
    remaining ? "\(Int(max(0, 100 - percent).rounded()))% left" : "\(Int(percent.rounded()))%"
}

/// A line, a name, and its number, quiet until it means something.
private struct TabStyle: ButtonStyle {
    var name: String
    var value: String
    var color: Color?
    var selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        Chrome(style: self)
    }

    private struct Chrome: View {
        var style: TabStyle
        @State private var hovering = false

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                (style.selected ? Theme.gray1000 : hovering ? Theme.gray700 : Theme.gray400).frame(height: 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(style.name).font(.geist(13, .medium)).foregroundStyle(style.selected ? Theme.gray1000 : Theme.gray900)
                    Text(style.value)
                        .font(.geist(12, style.color == nil ? .regular : .medium).monospacedDigit())
                        .foregroundStyle(style.color ?? Theme.gray900)
                }
                .lineLimit(1)
                .padding(.vertical, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
        }
    }
}

/// Every weekly limit, and extra usage.
private struct LimitsPane: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(PrefKey.showRemaining) private var showRemaining = false
    @AppStorage(PrefKey.colorIndicator) private var colors = true
    @AppStorage(PrefKey.showModels) private var showModels = true

    var body: some View {
        let limits = model.weeklyLimits(models: showModels)
        let tightest = tightestWeekly(limits, now: model.now)
        Pane {
            if !limits.isEmpty {
                PaneTitle("This week") {
                    if let reset = limits.lazy.compactMap(\.window.resetsAt).first {
                        QuietText("Resets \(formatClock(reset, now: model.now))")
                    }
                }
            }
            ForEach(limits, id: \.key) { limit in
                VStack(alignment: .leading, spacing: 4) {
                    row(limit)
                    if let tightest, tightest.limit.key == limit.key, let runsOutAt = tightest.runsOutAt {
                        Text(shortfall(limit.window, runsOutAt: runsOutAt))
                            .font(.geist(12).monospacedDigit())
                            .foregroundStyle(colors ? Theme.amber900 : Theme.gray900)
                            // In line with the bar it explains.
                            .padding(.leading, LimitRow.nameWidth + LimitRow.spacing)
                    }
                }
            }
            if let extra = model.extraUsage { extraRow(extra) }
        }
    }

    /// A bar with a mark for how much of the week has passed.
    private func row(_ limit: WeeklyLimit) -> some View {
        let p = limit.window.percent
        return LimitRow(name: limit.name, value: percentText(p, remaining: showRemaining), fraction: p / 100,
                        color: Theme.fill(p, colors: colors), valueColor: Theme.text(p, colors: colors),
                        marker: elapsedFraction(limit.window.resetsAt, lengthHours: weekHours, now: model.now))
    }

    private func extraRow(_ extra: ExtraUsage) -> some View {
        let money = { (amount: Double) in formatMoneyCompact(amount, currency: extra.currency) }
        let pct = extra.limit.map { extra.used / $0 * 100 } ?? 0
        let value = extra.limit.map { showRemaining ? "\(money(max(0, $0 - extra.used))) left" : "\(money(extra.used)) of \(money($0))" }
        return LimitRow(name: "Extra usage", value: value ?? "\(money(extra.used)) this month", fraction: pct / 100,
                        color: Theme.fill(pct, colors: colors), valueColor: Theme.text(pct, colors: colors),
                        showMeter: extra.limit != nil)
    }

    /// When a weekly limit runs out, against when it resets.
    private func shortfall(_ window: UsageWindow, runsOutAt: Date) -> String {
        let now = model.now
        var out = formatResetDay(runsOutAt, now: now)
        var resets = window.resetsAt.map { formatResetDay($0, now: now) }
        // The same day takes the time to tell them apart.
        if out == resets {
            out = formatClock(runsOutAt, now: now)
            resets = formatClock(window.resetsAt, now: now)
        }
        let what = window.percent >= 100 ? "Limit reached" : "Runs out \(out)"
        return resets.map { "\(what), resets \($0)" } ?? what
    }
}

/// Claude Code usage read from the logs on this Mac.
private struct TokensPane: View {
    @EnvironmentObject var model: AppModel
    var ledger: UsageLedger
    @AppStorage(PrefKey.localAnalyticsRange) private var localRange = LocalRange.today.rawValue

    var body: some View {
        let range = LocalRange(rawValue: localRange) ?? .today
        let s = ledger.summarize(since: rangeStart(range, now: model.now))
        // The busiest projects, then the rest as one more row.
        let rest = s.projects.dropFirst(3)
        let restTokens = rest.reduce(0) { $0 + $1.tokens }
        let top = max(s.projects.first?.tokens ?? 0, restTokens)
        // The cost is what the same use would have been worth at API prices.
        let title = s.requests == 0 ? (range == .today ? "No Claude Code use yet today" : "No Claude Code use this week")
            : s.cost > 0 ? "Worth \(s.unpriced > 0 ? "at least" : "about") \(formatCost(s.cost))" : "By project"
        Pane {
            PaneTitle(title) {
                GeistSegments(title: "Claude Code period", selection: $localRange,
                              options: [(LocalRange.today.rawValue, "Today"), (LocalRange.week.rawValue, "7 days")])
                    .fixedSize()
            }
            if s.requests > 0 {
                ForEach(s.projects.prefix(3), id: \.key) { projectRow($0.label, tokens: $0.tokens, top: top) }
                if !rest.isEmpty { projectRow("\(rest.count) more", tokens: restTokens, top: top) }
                Rule()
                VStack(spacing: 6) {
                    ForEach(s.models.prefix(3), id: \.key) { model in
                        HStack(spacing: 12) {
                            QuietText(model.label).truncationMode(.middle)
                            Spacer(minLength: 0)
                            QuietText(formatTokens(model.tokens)).fixedSize()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func projectRow(_ name: String, tokens: Double, top: Double) -> some View {
        LimitRow(name: name, value: formatTokens(tokens), fraction: top > 0 ? tokens / top : 0, color: Theme.gray700)
    }
}

/// What a tab holds.
private struct Pane<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(EdgeInsets(top: 8, leading: 16, bottom: 14, trailing: 16))
    }
}

/// A few words over what a tab holds, with a control or more words beside them.
private struct PaneTitle<Aside: View>: View {
    var title: String
    var aside: Aside

    init(_ title: String, @ViewBuilder aside: () -> Aside) {
        self.title = title
        self.aside = aside()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.geist(13).monospacedDigit()).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            aside
        }
        // As tall with words beside it as with the period's control.
        .frame(minHeight: 28)
    }
}
