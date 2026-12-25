// SPDX-License-Identifier: MIT
//
// The menu's list of open Claude Code sessions, and the marks in it.

import HeadroomCore
import SwiftUI

/// Shows what Claude is doing: an animation while it works, and a still mark
/// for the other states. It draws in the current foreground color.
struct ActivityIcon: View {
    var kind: ActivityKind
    var motion: ActivityMotion
    var size: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if kind == .working && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
                    mark((context.date.timeIntervalSinceReferenceDate / motion.seconds).truncatingRemainder(dividingBy: 1))
                }
            } else {
                mark(stillPhase)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func mark(_ phase: Double) -> some View {
        let strokes = activityStrokes(kind, motion: motion, phase: phase)
        return ZStack {
            ForEach(strokes.indices, id: \.self) { i in
                let s = strokes[i]
                Path { path in
                    path.move(to: CGPoint(x: s.x1 * size, y: s.y1 * size))
                    path.addLine(to: CGPoint(x: s.x2 * size, y: s.y2 * size))
                }
                .stroke(style: StrokeStyle(lineWidth: s.width * size, lineCap: .round))
                .opacity(s.alpha)
            }
        }
    }
}

/// Open Claude Code sessions, or an offer to show them.
struct ActivitySection: View {
    @ObservedObject var activity: ActivityModel
    @AppStorage(PrefKey.activityMotion) private var motionName = ActivityMotion.orbit.rawValue
    @AppStorage(PrefKey.activityOffer) private var offer = true

    private static let maxRows = 5

    private var motion: ActivityMotion { ActivityMotion(rawValue: motionName) ?? .orbit }

    var body: some View {
        if activity.enabled {
            MenuSection {
                HStack {
                    SectionTitle(text: "Right now")
                    GeistSegments(title: "Animation", selection: $motionName,
                                  options: ActivityMotion.allCases.map { ($0.rawValue, $0.title) }) { value, label in
                        ActivityIcon(kind: .working, motion: ActivityMotion(rawValue: value) ?? .orbit, size: 14)
                            .help(label)
                    }
                    .onChange(of: motionName) { _ in activity.render() }
                }
                ForEach(activity.rows.prefix(Self.maxRows)) { row($0) }
                if activity.rows.isEmpty {
                    note("No Claude Code sessions yet. Open ones appear when they next do something")
                } else if activity.rows.count > Self.maxRows {
                    note("and \(activity.rows.count - Self.maxRows) more")
                }
            }
        } else if offer {
            HStack(spacing: 4) {
                note(activity.problem ?? "See what Claude is doing here")
                Spacer(minLength: 0)
                Button("Turn on") { activity.turnOn() }
                    .buttonStyle(GeistButtonStyle(kind: .link))
                    .fixedSize()
                Button { offer = false } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .medium)) }
                    .buttonStyle(GeistButtonStyle(kind: .icon))
                    .help("Don’t show this again")
                    .accessibilityLabel("Don’t show this again")
            }
            .padding(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 8))
            .overlay(alignment: .top) { Rule() }
        }
    }

    private func row(_ row: ActivityRow) -> some View {
        HStack(spacing: 8) {
            ActivityIcon(kind: row.kind, motion: motion)
                .foregroundStyle(row.kind == .attention ? Theme.blue900 : row.kind == .idle ? Theme.gray900 : Theme.gray1000)
            Text(row.name).truncationMode(.middle).layoutPriority(-1)
            Text(row.label).foregroundStyle(row.kind == .attention ? Theme.blue900 : Theme.gray900).fixedSize()
            Spacer(minLength: 0)
            Text(row.time).font(.geist(12).monospacedDigit()).foregroundStyle(Theme.gray900).fixedSize()
        }
        .font(.geist(13))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.geist(12)).foregroundStyle(Theme.gray900).fixedSize(horizontal: false, vertical: true)
    }
}
