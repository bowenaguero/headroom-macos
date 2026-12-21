// SPDX-License-Identifier: MIT
//
// The window that opens from the menu bar icon.

import AppKit
import HeadroomCore
import SwiftUI

struct MenuView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(PrefKey.showRemaining) private var showRemaining = false
    @AppStorage(PrefKey.colorIndicator) private var colors = true
    @AppStorage(PrefKey.showModels) private var showModels = true
    @AppStorage(PrefKey.localAnalytics) private var localAnalytics = true
    @AppStorage(PrefKey.localAnalyticsRange) private var localRange = LocalRange.today.rawValue

    static let usagePage = URL(string: "https://claude.ai/settings/usage")!

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if model.stale { staleNotice }
            if let message = model.message {
                MessageView(message: message)
            } else if let primary = model.primary {
                hero(primary)
                    .opacity(model.stale ? 0.65 : 1)
                historyChart(primary)
                details(primary)
            }
            localSection
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 330)
        .onAppear { model.menuOpened() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("Headroom").font(.headline)
            if let plan = model.result?.plan, !plan.isEmpty {
                Text(plan.prefix(1).uppercased() + plan.dropFirst())
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.accent.opacity(0.16)))
                    .foregroundStyle(Theme.accent)
            }
            Spacer()
            Button {
                model.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(model.busy ? 360 : 0))
                    .animation(model.busy ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: model.busy)
            }
            .buttonStyle(.borderless)
            .help("Check now")
            .disabled(model.busy)
            SettingsButton()
        }
    }

    private var staleNotice: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(model.error?.auth == true ? "Signed out. Showing your last reading" : "Offline. Showing your last reading")
        }
        .font(.caption)
        .foregroundStyle(Theme.warn)
    }

    // MARK: Hero

    private func hero(_ primary: PrimaryWindow) -> some View {
        let now = model.now
        let f = forecast(primary.window, lengthHours: primary.hours, now: now, ratePerHour: model.rate)
        let state = f?.state
        let countdown = formatCountdown(primary.resetsAt, now: now)
        let resetIn = countdown == "now" ? "Resets now" : countdown.isEmpty ? "" : "Resets in \(countdown)"
        let resetAt = primary.resetsAt.map { formatClock($0, now: now) } ?? ""
        let runsOut = state == .hot ? formatCountdown(f?.hitsLimitAt, now: now) : ""

        var headline = resetIn.isEmpty ? "No reset time" : resetIn
        var detail = resetAt.isEmpty ? "" : "at \(resetAt)"
        var pace = state == .cool ? "Plenty of headroom" : state == .steady ? "On pace to last" : ""
        var headlineColor: Color = .primary
        if state == .limited {
            headline = "Limit reached"
            detail = [resetIn, resetAt].filter { !$0.isEmpty }.joined(separator: " · ")
            pace = ""
            if colors { headlineColor = Theme.critical }
        } else if !runsOut.isEmpty {
            headline = "Runs out in ~\(runsOut)"
            detail = f?.basis == .recent ? "at your current pace" : "at this pace"
            pace = [resetIn, resetAt].filter { !$0.isEmpty }.joined(separator: " · ")
            if colors { headlineColor = Theme.fill(max(75, primary.percent), colors: true) }
        }
        // A monthly limit is money: lead with what's left, and name the reset
        // by its date, since a countdown in days says little.
        if primary.kind == .monthly, let extra = model.usage?.extra, let limit = extra.limit, let resetsAt = primary.resetsAt {
            let left = formatMoneyCompact(max(0, limit - extra.used), currency: extra.currency)
            let resets = "resets \(formatResetDate(resetsAt))"
            let total = "of \(formatMoneyCompact(limit, currency: extra.currency))"
            if state == .limited {
                detail = "Resets \(formatResetDate(resetsAt))"
            } else if !runsOut.isEmpty {
                pace = "\(left) left · \(resets)"
            } else {
                headline = "\(left) left"
                detail = "\(total) · \(resets)"
            }
        }
        let forecastLine = state == .cool || state == .steady
        let shown = showRemaining ? max(0, 100 - primary.percent) : primary.percent

        return HStack(spacing: 16) {
            ZStack {
                RingView(fraction: primary.percent / 100, color: Theme.fill(primary.percent, colors: colors),
                         marker: elapsedFraction(primary.resetsAt, lengthHours: primary.hours, now: now))
                VStack(spacing: 0) {
                    Text("\(Int(shown.rounded()))%")
                        .font(.system(size: 24, weight: .semibold).monospacedDigit())
                    Text(showRemaining ? "left" : "used")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 92, height: 92)

            VStack(alignment: .leading, spacing: 4) {
                Text(primary.kind == .session ? "CURRENT SESSION" : primary.kind == .weekly ? "THIS WEEK" : "THIS MONTH")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Text(headline)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(headlineColor)
                    .fixedSize(horizontal: false, vertical: true)
                if !detail.isEmpty {
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
                if !pace.isEmpty {
                    HStack(spacing: 6) {
                        if forecastLine {
                            Circle()
                                .fill(state == .cool ? Theme.accent : Theme.steady)
                                .frame(width: 7, height: 7)
                        }
                        Text(pace)
                            .font(.callout)
                            .foregroundStyle(forecastLine ? .primary : .secondary)
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: History

    @ViewBuilder
    private func historyChart(_ primary: PrimaryWindow) -> some View {
        let now = model.now
        let rate = model.rate
        let segments = sparklineSegments(model.samples, resetsAt: primary.resetsAt, lengthHours: primary.hours,
                                         gapMs: model.chartGapMs, now: now)
        let points = segments.reduce(0) { $0 + $1.count }
        if points < 2 {
            Text("The chart fills in as Headroom checks your usage")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            let nowX = primary.resetsAt != nil ? elapsedFraction(primary.resetsAt, lengthHours: primary.hours, now: now) : 1
            let projection = Self.projection(primary, rate: rate, nowX: nowX, now: now)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(primary.kind == .session ? "This session" : primary.kind == .weekly ? "This week" : "This month")
                    Spacer()
                    if primary.kind == .monthly, let extra = model.usage?.extra, let limit = extra.limit {
                        Text(formatSpendRate(rate, limit: limit, currency: extra.currency))
                    } else {
                        Text(formatRate(rate, unit: primary.kind == .session ? "hour" : "day"))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                SparklineView(segments: segments, nowX: primary.resetsAt != nil ? nowX : nil, projection: projection,
                              color: Theme.fill(primary.percent, colors: colors))
                    .frame(height: 52)
            }
        }
    }

    /// Where the dashed line ends: the reset, or hitting the limit if sooner.
    static func projection(_ primary: PrimaryWindow, rate: Double?, nowX: Double?, now: Date) -> (x: Double, y: Double)? {
        guard let rate, rate > 0, let resetsAt = primary.resetsAt, primary.percent < 100, let nowX else { return nil }
        let remainingH = resetsAt.timeIntervalSince(now) / 3600
        let h = min(remainingH, (100 - primary.percent) / rate)
        return (min(1, nowX + h / primary.hours), min(1, (primary.percent + rate * h) / 100))
    }

    // MARK: Weekly limits and extra usage

    @ViewBuilder
    private func details(_ primary: PrimaryWindow) -> some View {
        if let usage = model.usage {
            let now = model.now
            let fmt = { (p: Double) in showRemaining ? "\(Int(max(0, 100 - p).rounded()))% left" : "\(Int(p.rounded()))%" }
            let weeklyRow = usage.weekly != nil && primary.kind != .weekly
            let modelRows = showModels ? usage.models : []
            if weeklyRow || !modelRows.isEmpty {
                let reset = usage.weekly?.resetsAt ?? usage.models.first?.resetsAt
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Weekly limits", meta: reset.map { "Resets \(formatClock($0, now: now))" } ?? "")
                    if weeklyRow, let w = usage.weekly {
                        LimitRow(name: "All models", value: fmt(w.percent), fraction: w.percent / 100,
                                 color: Theme.fill(w.percent, colors: colors), valueColor: Theme.text(w.percent, colors: colors),
                                 marker: elapsedFraction(w.resetsAt, lengthHours: weekHours, now: now))
                    }
                    ForEach(modelRows, id: \.key) { m in
                        LimitRow(name: m.label, value: fmt(m.percent), fraction: m.percent / 100,
                                 color: Theme.fill(m.percent, colors: colors), valueColor: Theme.text(m.percent, colors: colors),
                                 marker: elapsedFraction(m.resetsAt, lengthHours: weekHours, now: now))
                    }
                }
            }
            if let extra = usage.extra, let limit = extra.limit, primary.kind == .monthly, let resetsAt = primary.resetsAt {
                // The month in detail, laid out like the weekly limits.
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Monthly spend", meta: "Resets \(formatResetDate(resetsAt))")
                    LimitRow(name: "Spent",
                             value: "\(formatMoney(extra.used, currency: extra.currency)) of \(formatMoneyCompact(limit, currency: extra.currency))",
                             fraction: primary.percent / 100, color: Theme.fill(primary.percent, colors: colors),
                             valueColor: Theme.text(primary.percent, colors: colors),
                             marker: elapsedFraction(resetsAt, lengthHours: primary.hours, now: now))
                    if let budget = dailyBudget(extra, resetsAt: resetsAt, now: now) {
                        LimitRow(name: "To last the month",
                                 value: "\(formatMoney(budget, currency: extra.currency)) a day",
                                 fraction: 0, color: .clear, valueColor: .secondary, showMeter: false)
                    }
                }
            } else if let extra = usage.extra {
                let pct = extra.limit.map { extra.used / $0 * 100 } ?? 0
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Extra usage")
                    LimitRow(name: "This month",
                             value: extra.limit.map { "\(formatMoney(extra.used, currency: extra.currency)) of \(formatMoney($0, currency: extra.currency))" }
                                 ?? formatMoney(extra.used, currency: extra.currency),
                             fraction: pct / 100, color: Theme.fill(pct, colors: colors),
                             valueColor: Theme.text(pct, colors: colors), showMeter: extra.limit != nil)
                }
            }
        }
    }

    // MARK: Claude Code

    @ViewBuilder
    private var localSection: some View {
        if localAnalytics, let ledger = model.ledger, ledger.size > 0 {
            let range = LocalRange(rawValue: localRange) ?? .today
            let s = ledger.summarize(since: rangeStart(range, now: model.now))
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle(text: "Claude Code")
                    Picker("", selection: $localRange) {
                        Text("Today").tag(LocalRange.today.rawValue)
                        Text("7 days").tag(LocalRange.week.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 130)
                }
                if s.requests == 0 {
                    Text(range == .today ? "No Claude Code use yet today" : "No Claude Code use this week")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(formatCost(s.cost)).font(.title3.weight(.semibold).monospacedDigit())
                        Text(s.unpriced > 0 ? "est. at API prices, some models unpriced" : "est. at API prices")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(formatTokens(s.tokens)) tokens").font(.caption).foregroundStyle(.secondary)
                    }
                    let top = s.projects.first?.cost ?? 0
                    let topTokens = s.projects.first?.tokens ?? 0
                    ForEach(s.projects.prefix(4), id: \.key) { p in
                        LimitRow(name: p.label,
                                 value: top > 0 ? formatCost(p.cost) : formatTokens(p.tokens),
                                 fraction: top > 0 ? p.cost / top : (topTokens > 0 ? p.tokens / topTokens : 0),
                                 color: Theme.accent.opacity(0.75))
                    }
                    if s.projects.count > 4 {
                        let more = s.projects.count - 4
                        Text("and \(more) more project\(more == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                    }
                    Text(s.models.prefix(3).map { "\($0.label) \($0.cost > 0 ? formatCost($0.cost) : formatTokens($0.tokens))" }
                        .joined(separator: "  ·  "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.error == nil ? Theme.accent : Theme.warn)
                .frame(width: 7, height: 7)
            Text(model.footer)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Link("Usage page", destination: Self.usagePage)
                .font(.caption)
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
                .font(.caption)
        }
    }
}

/// Sign-in prompts, errors and the first check.
struct MessageView: View {
    @EnvironmentObject var model: AppModel
    var message: MenuMessage

    private var color: Color {
        switch message.tone {
        case .accent: return Theme.accent
        case .warn: return Theme.warn
        case .neutral: return .secondary
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: message.symbol)
                .font(.system(size: 20))
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .background(Circle().fill(color.opacity(0.16)))
            Text(message.title).font(.headline).multilineTextAlignment(.center)
            if !message.body.isEmpty {
                Text(message.body).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !message.detail.isEmpty {
                Text(message.detail).font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let action = message.action {
                switch action.kind {
                case .retry:
                    Button(action.label) { model.refresh() }.controlSize(.regular)
                case .openSettings:
                    SettingsButton(label: action.label)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

/// Opens the Settings window. SettingsLink is the only way that works on macOS 14+.
struct SettingsButton: View {
    var label: String?

    var body: some View {
        if let label {
            link { Text(label) }
        } else {
            link { Image(systemName: "gearshape") }
                .buttonStyle(.borderless)
                .help("Settings")
        }
    }

    @ViewBuilder
    private func link<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if #available(macOS 14, *) {
            SettingsLink(label: content)
                .simultaneousGesture(TapGesture().onEnded { NSApp.activate(ignoringOtherApps: true) })
        } else {
            Button(action: {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
            }, label: content)
        }
    }
}
