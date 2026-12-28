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

/// Open Claude Code sessions, always listed, or the offer to show them.
struct ActivitySection: View {
    @ObservedObject var activity: ActivityModel
    @AppStorage(PrefKey.activityMotion) private var motion = ActivityMotion.orbit.rawValue

    static let maxRows = 5

    var body: some View {
        if activity.enabled {
            Rule(inset: 16)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(activity.rows.prefix(Self.maxRows)) { item in
                    let reachable = activity.reachable.contains(item.id)
                    Button { activity.jump(to: item.id) } label: { row(item) }
                        .buttonStyle(RowButtonStyle(active: reachable))
                        .allowsHitTesting(reachable)
                        .help(reachable ? "Go to this session’s app" : "")
                }
                if activity.rows.isEmpty {
                    note("No open sessions")
                } else if activity.rows.count > Self.maxRows {
                    note("and \(activity.rows.count - Self.maxRows) more")
                }
            }
            .padding(8)
        } else {
            ActivityOffer(activity: activity)
        }
    }

    /// The mark and folder, then the state and time. A cache about to expire
    /// is worth a second line; the rest is in the details.
    private func row(_ row: ActivityRow) -> some View {
        let ink = row.kind == .attention ? Theme.blue900 : row.kind == .idle ? Theme.gray900 : Theme.gray1000
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ActivityIcon(kind: row.kind, motion: ActivityMotion(rawValue: motion) ?? .orbit).foregroundStyle(ink)
                Text(row.name).font(.geist(13, .medium)).truncationMode(.middle)
                Spacer(minLength: 0)
                Text(row.label).foregroundStyle(ink).fixedSize()
                // A column of its own, so the states line up whatever the time says.
                Text(row.time)
                    .font(.geist(12).monospacedDigit())
                    .foregroundStyle(Theme.gray900)
                    .fixedSize()
                    .frame(minWidth: 48, alignment: .trailing)
            }
            if let note = row.note, note.warn {
                Text(note.cache.prefix(1).uppercased() + note.cache.dropFirst())
                    .font(.geist(12).monospacedDigit())
                    .foregroundStyle(Theme.amber900)
                    // In line with the folder's name.
                    .padding(.leading, 24)
            }
        }
        .font(.geist(13))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.geist(13)).foregroundStyle(Theme.gray900).padding(.horizontal, 8).padding(.vertical, 4)
    }
}

/// Offers to show the sessions in their place, until they are on or it is closed.
private struct ActivityOffer: View {
    @ObservedObject var activity: ActivityModel
    @AppStorage(PrefKey.activityOffer) private var offer = true

    var body: some View {
        if offer {
            Rule(inset: 16)
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("See what Claude is doing").font(.geist(13))
                    Text(activity.problem ?? "Adds hooks to Claude Code’s settings")
                        .font(.geist(12))
                        .foregroundStyle(activity.problem == nil ? Theme.gray900 : Theme.red900)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button("Turn on") { activity.turnOn() }
                    .buttonStyle(GeistButtonStyle(kind: .link))
                    .fixedSize()
                Button { offer = false } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .medium)) }
                    .buttonStyle(GeistButtonStyle(kind: .icon))
                    .help("Don’t show this again")
                    .accessibilityLabel("Don’t show this again")
            }
            .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 8))
        }
    }
}
