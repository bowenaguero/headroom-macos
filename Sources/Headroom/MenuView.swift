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

    @Environment(\.openURL) private var openURL

    static let usagePage = URL(string: "https://claude.ai/settings/usage")!
    static let statusPage = URL(string: "https://status.claude.com")!

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.showsDetails {
                DetailsPage(activity: model.activity)
            } else {
                main
            }
        }
        .foregroundStyle(Theme.gray1000)
        .background(Theme.background100)
        .frame(width: 360)
        .fitsMenuWindow()
        .onAppear { model.menuOpened() }
        .onDisappear { model.menuClosed() }
    }

    /// What to know at a glance. The rest is on the details page.
    @ViewBuilder
    private var main: some View {
        header
        if let problem = model.problem { problemNotice(problem) }
        if let message = model.message {
            MessageView(message: message)
        } else if let primary = model.primary {
            if model.stale { staleNotice }
            VStack(alignment: .leading, spacing: 16) {
                hero(primary)
                historyChart(primary)
                limits(primary)
            }
            .padding(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
            .opacity(model.stale ? 0.6 : 1)
        }
        ActivitySection(activity: model.activity)
        DetailsLink(activity: model.activity)
        Rule(inset: 16)
        footer
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("Headroom").font(.geist(14, .semibold)).tracking(-0.28)
            if let plan = model.result?.plan, !plan.isEmpty {
                Text(plan.prefix(1).uppercased() + plan.dropFirst()).font(.geist(12)).foregroundStyle(Theme.gray900)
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
            // Without the time, which doesn't fit here. It shows once the limit is reached.
            let resets = "resets \(formatResetDate(resetsAt, time: false))"
            let total = "of \(formatMoneyCompact(limit, currency: extra.currency))"
            if state == .limited {
                detail = "Resets \(formatResetDate(resetsAt))"
            } else if !runsOut.isEmpty {
                pace = "\(left) left, \(resets)"
            } else {
                headline = "\(left) left"
                detail = "\(total), \(resets)"
                if let budget = dailyBudget(extra, resetsAt: resetsAt, now: now) {
                    pace = "\(formatMoney(budget, currency: extra.currency)) a day until then"
                }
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
                            Circle().fill(Theme.green700).frame(width: 8, height: 8)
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

    /// A chart whose first reading is this far into the window says when it began.
    private static let lateStart = 0.1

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
            let start = primary.resetsAt?.addingTimeInterval(-primary.hours * 3600)
            // Say so when the readings start late, or the empty part looks like no use.
            let firstX = segments.first { !$0.isEmpty }?.first?.x ?? 0
            let late = firstX > Self.lateStart
                ? start.map { "Tracking since \(formatSince($0.addingTimeInterval(firstX * primary.hours * 3600), now: now))" } : nil
            let since = start.map { "Since \(formatSince($0, now: now))" }
            let projection = Self.projection(primary, rate: rate, nowX: nowX, now: now)
            VStack(alignment: .leading, spacing: 4) {
                SparklineView(segments: segments, nowX: primary.resetsAt != nil ? nowX : nil, projection: projection,
                              color: Theme.fill(primary.percent, colors: colors))
                    .frame(height: 44)
                HStack {
                    Text(late ?? (primary.kind == .session ? since ?? "Last 5 hours" : primary.kind == .weekly ? "This week" : "This month"))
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

    // MARK: The other limits

    /// The tightest weekly limit, and extra usage.
    @ViewBuilder
    private func limits(_ primary: PrimaryWindow) -> some View {
        let now = model.now
        let tightest = tightestWeekly(model.weeklyLimits(models: showModels), now: now)
        // On a monthly-only plan the spend is the limit itself, not extra.
        let extra = primary.kind == .monthly ? nil : model.usage?.extra
        if tightest != nil || extra != nil {
            VStack(alignment: .leading, spacing: 10) {
                if let (limit, runsOutAt) = tightest {
                    VStack(alignment: .leading, spacing: 4) {
                        WeeklyLimitRow(name: limit.key == WeeklyLimit.total ? "Week" : "Week, \(limit.name)", window: limit.window, now: now)
                        if let runsOutAt {
                            Text(shortfall(limit.window, runsOutAt: runsOutAt))
                                .font(.geist(12).monospacedDigit())
                                .foregroundStyle(colors ? Theme.amber900 : Theme.gray900)
                                // In line with the bar it explains.
                                .padding(.leading, LimitRow.nameWidth + LimitRow.spacing)
                        }
                    }
                }
                if let extra { extraRow(extra) }
            }
        }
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
