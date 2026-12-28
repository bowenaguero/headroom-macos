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

    @Environment(\.openURL) private var openURL

    static let usagePage = URL(string: "https://claude.ai/settings/usage")!
    static let statusPage = URL(string: "https://status.claude.com")!

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let problem = model.problem { problemNotice(problem) }
            if let message = model.message {
                MessageView(message: message)
                ActivitySection(activity: model.activity)
            } else if let primary = model.primary {
                if model.stale { staleNotice }
                VStack(alignment: .leading, spacing: 16) {
                    hero(primary)
                    historyChart(primary)
                }
                .padding(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
                .opacity(model.stale ? 0.6 : 1)
                ActivitySection(activity: model.activity)
                details(primary)
            }
            localSection
            ActivityOffer(activity: model.activity)
            footer
        }
        .foregroundStyle(Theme.gray1000)
        .background(Theme.background100)
        .frame(width: 360)
        .fitsMenuWindow()
        .onAppear { model.menuOpened() }
        .onDisappear { model.menuClosed() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("Headroom").font(.geist(14, .semibold)).tracking(-0.28)
            Text("v\(UpdateModel.version)").font(.geist(12)).foregroundStyle(Theme.gray900)
            if let plan = model.result?.plan, !plan.isEmpty {
                Text(plan.prefix(1).uppercased() + plan.dropFirst())
                    .font(.geist(12, .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Theme.gray200))
            }
            Spacer()
            HStack(spacing: 4) {
                Button {
                    model.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .rotationEffect(.degrees(model.busy ? 360 : 0))
                        .animation(model.busy ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: model.busy)
                }
                .buttonStyle(GeistButtonStyle(kind: .icon))
                .help("Check now")
                .accessibilityLabel("Check now")
                .disabled(model.busy)
                SettingsButton()
            }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 12))
    }

    /// A problem on Claude's side, so not in a warning color of yours.
    private func problemNotice(_ problem: ServiceProblem) -> some View {
        let since = problem.since.map { "since \(formatSince($0, now: model.now))".replacingOccurrences(of: " ", with: "\u{a0}") } ?? ""
        let detail = [problem.detail, since].filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(problem.title).font(.geist(13, .medium))
                    Spacer(minLength: 0)
                    Button("Details ↗") { openURL(Self.statusPage) }
                        .buttonStyle(GeistButtonStyle(kind: .link))
                        .accessibilityLabel("Open Claude’s status page")
                        .accessibilityAddTraits(.isLink)
                        .fixedSize()
                        // Taller than the title, which sets the line's height.
                        .padding(.vertical, -4)
                }
                if !detail.isEmpty {
                    Text(detail).font(.geist(12)).foregroundStyle(Theme.gray900).padding(.trailing, 8)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .font(.geist(13))
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 4))
        .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.background200))
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.gray400))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var staleNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
            Text(model.error?.auth == true ? "Signed out. Showing your last reading" : "Offline. Showing your last reading")
            Spacer(minLength: 0)
        }
        .font(.geist(13))
        .foregroundStyle(Theme.amber900)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.amber100))
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.amber400))
        .padding(.horizontal, 16)
        .padding(.top, 8)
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

        let reset = [resetIn, resetAt].filter { !$0.isEmpty }.joined(separator: primary.kind == .session ? ", at " : ", ")

        var headline = resetIn.isEmpty ? "No reset time" : resetIn
        var detail = resetAt.isEmpty ? "" : "at \(resetAt)"
        var pace = state == .cool ? "Plenty of headroom" : state == .steady ? "On pace to last" : ""
        var headlineColor = Theme.gray1000
        if state == .limited {
            headline = "Limit reached"
            detail = reset
            pace = ""
            if colors { headlineColor = Theme.red900 }
        } else if !runsOut.isEmpty {
            headline = "Runs out in ~\(runsOut)"
            detail = f?.basis == .recent ? "at your current pace" : "at this pace"
            pace = reset
            if colors { headlineColor = Theme.text(max(75, primary.percent), colors: true) }
        }
        // A monthly limit is money: lead with what's left, and name the reset
        // by its date, since a countdown in days says little.
        if primary.kind == .monthly, let extra = model.usage?.extra, let limit = extra.limit, let resetsAt = primary.resetsAt {
            let left = formatMoneyCompact(max(0, limit - extra.used), currency: extra.currency)
            // Without the time, which doesn't fit here. The spend section has it.
            let resets = "resets \(formatResetDate(resetsAt, time: false))"
            let total = "of \(formatMoneyCompact(limit, currency: extra.currency))"
            if state == .limited {
                detail = "Resets \(formatResetDate(resetsAt))"
            } else if !runsOut.isEmpty {
                pace = "\(left) left, \(resets)"
            } else {
                headline = "\(left) left"
                detail = "\(total), \(resets)"
            }
        }
        let forecastLine = state == .cool || state == .steady
        let shown = showRemaining ? max(0, 100 - primary.percent) : primary.percent

        return HStack(spacing: 20) {
            ZStack {
                RingView(fraction: primary.percent / 100, color: Theme.fill(primary.percent, colors: colors),
                         marker: elapsedFraction(primary.resetsAt, lengthHours: primary.hours, now: now))
                VStack(spacing: 0) {
                    Text("\(Int(shown.rounded()))%")
                        .font(.geist(28, .semibold).monospacedDigit())
                        .tracking(-1.1)
                    Text(showRemaining ? "left" : "used")
                        .font(.geist(12))
                        .foregroundStyle(Theme.gray900)
                }
            }
            .frame(width: 104, height: 104)

            VStack(alignment: .leading, spacing: 2) {
                Text(primary.kind == .session ? "5-hour limit" : primary.kind == .weekly ? "Weekly limit" : "Monthly limit")
                    .font(.geist(13))
                    .foregroundStyle(Theme.gray900)
                Text(headline)
                    .font(.geist(20, .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(headlineColor)
                    .fixedSize(horizontal: false, vertical: true)
                if !detail.isEmpty {
                    Text(detail).font(.geist(13)).foregroundStyle(Theme.gray900)
                }
                if !pace.isEmpty {
                    HStack(spacing: 8) {
                        if forecastLine {
                            Circle()
                                .fill(state == .cool ? Theme.green700 : Theme.blue700)
                                .frame(width: 8, height: 8)
                        }
                        Text(pace)
                            .font(.geist(13))
                            .foregroundStyle(forecastLine ? Theme.gray1000 : Theme.gray900)
                    }
                    .padding(.top, 8)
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
                .font(.geist(13))
                .foregroundStyle(Theme.gray900)
        } else {
            let nowX = primary.resetsAt != nil ? elapsedFraction(primary.resetsAt, lengthHours: primary.hours, now: now) : 1
            let start = primary.resetsAt.map { "Since \(formatSince($0.addingTimeInterval(-primary.hours * 3600), now: now))" }
            let projection = Self.projection(primary, rate: rate, nowX: nowX, now: now)
            VStack(alignment: .leading, spacing: 4) {
                SparklineView(segments: segments, nowX: primary.resetsAt != nil ? nowX : nil, projection: projection,
                              color: Theme.fill(primary.percent, colors: colors))
                    .frame(height: 44)
                HStack {
                    Text(primary.kind == .session ? start ?? "Last 5 hours" : primary.kind == .weekly ? "This week" : "This month")
                    Spacer()
                    if primary.kind == .monthly, let extra = model.usage?.extra, let limit = extra.limit {
                        Text(formatSpendRate(rate, limit: limit, currency: extra.currency))
                    } else {
                        Text(formatRate(rate, unit: primary.kind == .session ? "hour" : "day"))
                    }
                }
                .font(.geist(12))
                .foregroundStyle(Theme.gray900)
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
            let total: [(name: String, percent: Double)] = weeklyRow ? [(name: "", percent: usage.weekly?.percent ?? 0)] : []
            let limits: [(name: String, percent: Double)] = total + modelRows.map { (name: $0.label, percent: $0.percent) }
            if let fullest = weeklySummary(limits) {
                let reset = usage.weekly?.resetsAt ?? usage.models.first?.resetsAt
                MenuSection(part: .weekly, title: "Weekly limit",
                            detail: [fullest.name, reset.map { "resets \(formatResetDay($0, now: now))" } ?? ""]
                                .filter { !$0.isEmpty }.joined(separator: ", "),
                            value: showRemaining ? fmt(fullest.percent) : "\(fmt(fullest.percent)) used",
                            valueColor: Theme.text(fullest.percent, colors: colors)) {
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
                    if let reset { SectionNote("Resets \(formatClock(reset, now: now)). Marks show time passed.") }
                }
            }
            if let extra = usage.extra { spend(extra, primary: primary, fmt: fmt) }
        }
    }

    @ViewBuilder
    private func spend(_ extra: ExtraUsage, primary: PrimaryWindow, fmt: (Double) -> String) -> some View {
        let now = model.now
        // On a monthly-only plan the spend is the limit itself, not extra.
        let monthly = primary.kind == .monthly
        let pct = extra.limit.map { extra.used / $0 * 100 } ?? 0
        let spent = formatMoney(extra.used, currency: extra.currency)
        MenuSection(part: .extra, title: monthly ? "Monthly spend" : "Extra usage",
                    detail: extra.limit.map { "of \(formatMoneyCompact($0, currency: extra.currency)) this month" } ?? "this month",
                    value: spent, valueColor: Theme.text(pct, colors: colors)) {
            LimitRow(name: "Spent", value: extra.limit == nil ? spent : fmt(pct),
                     fraction: pct / 100, color: Theme.fill(pct, colors: colors),
                     valueColor: Theme.text(pct, colors: colors),
                     marker: monthly ? elapsedFraction(primary.resetsAt, lengthHours: primary.hours, now: now) : nil,
                     showMeter: extra.limit != nil)
            if let limit = extra.limit {
                let left = "\(formatMoney(max(0, limit - extra.used), currency: extra.currency)) left"
                if monthly, let resetsAt = primary.resetsAt {
                    if let budget = dailyBudget(extra, resetsAt: resetsAt, now: now) {
                        LimitRow(name: "To last the month", value: "\(formatMoney(budget, currency: extra.currency)) a day",
                                 fraction: 0, color: .clear, showMeter: false)
                    }
                    SectionNote("\(left), resets \(formatResetDate(resetsAt))")
                } else {
                    SectionNote("\(left) before your monthly limit")
                }
            }
        }
    }

    // MARK: Tokens (Claude Code usage)

    @ViewBuilder
    private var localSection: some View {
        if localAnalytics, let ledger = model.ledger, ledger.size > 0 {
            let range = LocalRange(rawValue: localRange) ?? .today
            let s = ledger.summarize(since: rangeStart(range, now: model.now))
            let empty = s.requests == 0
            MenuSection(part: .projects, title: "Tokens used",
                        detail: range == .today ? "today, by project" : "7 days, by project",
                        value: empty ? (range == .today ? "None yet" : "None") : formatTokens(s.tokens)) {
                if empty {
                    SectionNote(range == .today ? "No Claude Code use yet today" : "No Claude Code use this week")
                } else {
                    // The busiest projects, then the rest as one more row.
                    let rest = s.projects.dropFirst(3)
                    let restTokens = rest.reduce(0) { $0 + $1.tokens }
                    let top = max(s.projects.first?.tokens ?? 0, restTokens)
                    ForEach(s.projects.prefix(3), id: \.key) { p in
                        projectRow(p.label, tokens: p.tokens, top: top)
                    }
                    if !rest.isEmpty { projectRow("\(rest.count) more", tokens: restTokens, top: top) }
                    SectionNote(s.models.prefix(3).map { "\($0.label) \(formatTokens($0.tokens))" }.joined(separator: ", "))
                }
                HStack(spacing: 8) {
                    if s.cost > 0 {
                        SectionNote("Worth \(s.unpriced > 0 ? "at least" : "about") \(formatCost(s.cost)) at API prices")
                    }
                    Spacer(minLength: 0)
                    GeistSegments(title: "Claude Code period", selection: $localRange,
                                  options: [(LocalRange.today.rawValue, "Today"), (LocalRange.week.rawValue, "7 days")])
                        .fixedSize()
                }
            }
        }
    }

    private func projectRow(_ name: String, tokens: Double, top: Double) -> some View {
        LimitRow(name: name, value: formatTokens(tokens), fraction: top > 0 ? tokens / top : 0,
                 color: Theme.gray700, nameWidth: 96, meterWidth: 138)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 4) {
            if model.error != nil {
                Circle().fill(Theme.amber700).frame(width: 8, height: 8).padding(.trailing, 4)
            }
            // Without room for both, keep the time and drop the source.
            ViewThatFits(in: .horizontal) {
                Text(model.footer)
                Text(model.footer.components(separatedBy: " · ")[0])
            }
            .font(.geist(12))
            .foregroundStyle(Theme.gray900)
            .lineLimit(1)
            Spacer(minLength: 0)
            Button("Usage page ↗") { openURL(Self.usagePage) }
                .buttonStyle(GeistButtonStyle(kind: .link))
                .accessibilityLabel("Open the usage page")
                .accessibilityAddTraits(.isLink)
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(GeistButtonStyle(kind: .tertiary))
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(height: 40)
    }
}

/// Sign-in prompts, errors and the first check.
struct MessageView: View {
    @EnvironmentObject var model: AppModel
    var message: MenuMessage

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: message.symbol)
                .font(.system(size: 18))
                .foregroundStyle(message.tone == .warn ? Theme.amber900 : Theme.gray900)
                .frame(width: 48, height: 48)
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.gray400))
                .padding(.bottom, 12)
            Text(message.title).font(.geist(16, .semibold)).tracking(-0.32)
            Group {
                if !message.body.isEmpty { Text(message.body).font(.geist(14)) }
                if !message.detail.isEmpty { Text(message.detail).font(.geist(12)) }
            }
            .foregroundStyle(Theme.gray900)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 296)
            if let action = message.action {
                Group {
                    switch action.kind {
                    case .retry:
                        Button(action.label) { model.refresh() }.buttonStyle(GeistButtonStyle(kind: .primary))
                    case .openSettings:
                        SettingsButton(label: action.label)
                    }
                }
                .padding(.top, 16)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(EdgeInsets(top: 24, leading: 16, bottom: 32, trailing: 16))
    }
}

/// Opens the Settings window. SettingsLink is the only way that works on macOS 14+.
struct SettingsButton: View {
    var label: String?

    var body: some View {
        if let label {
            link { Text(label) }
                .buttonStyle(GeistButtonStyle(kind: .primary))
        } else {
            link { Image(systemName: "gearshape") }
                .buttonStyle(GeistButtonStyle(kind: .icon))
                .help("Settings")
                .accessibilityLabel("Settings")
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
