// SPDX-License-Identifier: MIT
//
// The menu's second page: every weekly limit, tokens by project and model,
// and what each session carries. One line on the first page leads here.

import HeadroomCore
import SwiftUI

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
}

extension ActivityModel {
    /// The listed sessions that say what they carry.
    var contextRows: [ActivityRow] {
        enabled ? rows.prefix(ActivitySection.maxRows).filter { $0.note.map { !$0.text.isEmpty } ?? false } : []
    }
}

/// A weekly limit as a bar, with a mark for how much of the week has passed.
struct WeeklyLimitRow: View {
    var name: String
    var window: UsageWindow
    var now: Date
    @AppStorage(PrefKey.showRemaining) private var showRemaining = false
    @AppStorage(PrefKey.colorIndicator) private var colors = true

    var body: some View {
        let p = window.percent
        LimitRow(name: name, value: showRemaining ? "\(Int(max(0, 100 - p).rounded()))% left" : "\(Int(p.rounded()))%",
                 fraction: p / 100, color: Theme.fill(p, colors: colors), valueColor: Theme.text(p, colors: colors),
                 marker: elapsedFraction(window.resetsAt, lengthHours: weekHours, now: now))
    }
}

/// The line that leads to the details page, while there are any.
struct DetailsLink: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var activity: ActivityModel
    @AppStorage(PrefKey.showModels) private var showModels = true
    @AppStorage(PrefKey.localAnalytics) private var localAnalytics = true
    @AppStorage(PrefKey.localAnalyticsRange) private var localRange = LocalRange.today.rawValue

    var body: some View {
        let tokens = self.tokens
        if tokens != nil || !model.weeklyLimits(models: showModels).isEmpty || !activity.contextRows.isEmpty {
            Rule(inset: 16)
            Button { model.showsDetails = true } label: {
                HStack(spacing: 8) {
                    Text(tokens?.text ?? "Usage details").font(.geist(13).monospacedDigit())
                    if let tokens { QuietText(tokens.period) }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.gray900)
                }
                .frame(height: 20)
            }
            .buttonStyle(RowButtonStyle(verticalPadding: 8))
            .accessibilityHint("Shows usage details")
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
    }

    private var tokens: (text: String, period: String)? {
        guard localAnalytics, let ledger = model.ledger, ledger.size > 0 else { return nil }
        let range = LocalRange(rawValue: localRange) ?? .today
        let s = ledger.summarize(since: rangeStart(range, now: model.now))
        let none = range == .today ? "No tokens yet" : "No tokens"
        return (s.requests == 0 ? none : "\(formatTokens(s.tokens)) tokens", range == .today ? "today" : "in 7 days")
    }
}

struct DetailsPage: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var activity: ActivityModel
    @AppStorage(PrefKey.showModels) private var showModels = true
    @AppStorage(PrefKey.localAnalytics) private var localAnalytics = true
    @AppStorage(PrefKey.localAnalyticsRange) private var localRange = LocalRange.today.rawValue

    var body: some View {
        let limits = model.weeklyLimits(models: showModels)
        let ledger = localAnalytics ? model.ledger.flatMap { $0.size > 0 ? $0 : nil } : nil
        let sessions = activity.contextRows
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button { model.showsDetails = false } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(GeistButtonStyle(kind: .icon))
                    .help("Back")
                    .accessibilityLabel("Back")
                Text("Usage details").font(.geist(14, .semibold)).tracking(-0.28)
                Spacer(minLength: 0)
            }
            .padding(EdgeInsets(top: 12, leading: 8, bottom: 4, trailing: 12))
            if !limits.isEmpty { weekly(limits) }
            if let ledger {
                if !limits.isEmpty { Rule(inset: 16) }
                tokens(ledger)
            }
            if !sessions.isEmpty {
                if !limits.isEmpty || ledger != nil { Rule(inset: 16) }
                context(sessions)
            }
        }
    }

    private func weekly(_ limits: [WeeklyLimit]) -> some View {
        let reset = limits.lazy.compactMap(\.window.resetsAt).first
        return DetailGroup(title: "Weekly limits") {
            if let reset { QuietText("Resets \(formatClock(reset, now: model.now))") }
        } content: {
            ForEach(limits, id: \.key) { WeeklyLimitRow(name: $0.name, window: $0.window, now: model.now) }
            QuietText("Marks show how much of the week has passed")
        }
    }

    /// Claude Code usage read from the logs on this Mac.
    private func tokens(_ ledger: UsageLedger) -> some View {
        let range = LocalRange(rawValue: localRange) ?? .today
        let s = ledger.summarize(since: rangeStart(range, now: model.now))
        // The busiest projects, then the rest as one more row.
        let rest = s.projects.dropFirst(3)
        let restTokens = rest.reduce(0) { $0 + $1.tokens }
        let top = max(s.projects.first?.tokens ?? 0, restTokens)
        return DetailGroup(title: "Tokens") {
            GeistSegments(title: "Claude Code period", selection: $localRange,
                          options: [(LocalRange.today.rawValue, "Today"), (LocalRange.week.rawValue, "7 days")])
                .fixedSize()
        } content: {
            if s.requests == 0 {
                QuietText(range == .today ? "No Claude Code use yet today" : "No Claude Code use this week")
            } else {
                ForEach(s.projects.prefix(3), id: \.key) { projectRow($0.label, tokens: $0.tokens, top: top) }
                if !rest.isEmpty { projectRow("\(rest.count) more", tokens: restTokens, top: top) }
                Rule()
                VStack(spacing: 6) {
                    ForEach(s.models.prefix(3), id: \.key) { TextRow(name: $0.label, value: formatTokens($0.tokens)) }
                }
                if s.cost > 0 {
                    QuietText("Worth \(s.unpriced > 0 ? "at least" : "about") \(formatCost(s.cost)) at API prices")
                }
            }
        }
    }

    private func projectRow(_ name: String, tokens: Double, top: Double) -> some View {
        LimitRow(name: name, value: formatTokens(tokens), fraction: top > 0 ? tokens / top : 0, color: Theme.gray700)
    }

    private func context(_ sessions: [ActivityRow]) -> some View {
        DetailGroup(title: "Session context") {
            EmptyView()
        } content: {
            ForEach(sessions) { row in
                TextRow(name: row.name, value: [row.note?.text, row.note?.cache].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
            }
        }
    }
}

/// A titled part of the details page, with a few words or a control beside the title.
private struct DetailGroup<Aside: View, Content: View>: View {
    var title: String
    @ViewBuilder var aside: Aside
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title).font(.geist(13, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                aside
            }
            content
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16))
    }
}

/// A quiet line with a name and a value, and no bar.
private struct TextRow: View {
    var name: String
    var value: String

    var body: some View {
        HStack(spacing: 12) {
            QuietText(name).truncationMode(.middle)
            Spacer(minLength: 0)
            QuietText(value).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}
