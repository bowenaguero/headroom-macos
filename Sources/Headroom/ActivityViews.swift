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

/// Open Claude Code sessions.
struct ActivitySection: View {
    @ObservedObject var activity: ActivityModel
    @AppStorage(PrefKey.activityMotion) private var motion = ActivityMotion.orbit.rawValue

    private static let maxRows = 5

    var body: some View {
        if activity.enabled {
            let summary = sessionsSummary(activity.rows)
            MenuSection(part: .sessions, title: "Sessions", detail: summary.detail, value: summary.text,
                        valueColor: summary.attention ? Theme.blue900 : Theme.gray1000) {
                VStack(spacing: 0) {
                    ForEach(activity.rows.prefix(Self.maxRows)) { item in
                        let reachable = activity.reachable.contains(item.id)
                        Button { activity.jump(to: item.id) } label: { row(item) }
                            .buttonStyle(SessionButtonStyle(active: reachable))
                            .allowsHitTesting(reachable)
                            .help(reachable ? "Go to this session’s app" : "")
                    }
                }
                // Rows reach past the text, for the hover color.
                .padding(.horizontal, -8)
                .padding(.vertical, -4)
                if activity.rows.isEmpty {
                    note("Sessions appear when Claude next does something")
                } else if activity.rows.count > Self.maxRows {
                    note("and \(activity.rows.count - Self.maxRows) more")
                }
            }
        }
    }

    /// The mark and folder, then the state and time, like the limits' rows,
    /// with what the session carries underneath.
    private func row(_ row: ActivityRow) -> some View {
        let ink = row.kind == .attention ? Theme.blue900 : row.kind == .idle ? Theme.gray900 : Theme.gray1000
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ActivityIcon(kind: row.kind, motion: ActivityMotion(rawValue: motion) ?? .orbit).foregroundStyle(ink)
                Text(row.name).foregroundStyle(Theme.gray900).truncationMode(.middle)
                Spacer(minLength: 0)
                Text(row.label).foregroundStyle(ink).fixedSize()
                if !row.time.isEmpty {
                    Text(row.time).font(.geist(12).monospacedDigit()).foregroundStyle(Theme.gray900).fixedSize()
                }
            }
            if let note = row.note {
                HStack(spacing: 0) {
                    Text(note.cache.isEmpty ? note.text : "\(note.text) · ")
                    Text(note.cache).foregroundStyle(note.warn ? Theme.amber900 : Theme.gray900)
                }
                .font(.geist(12).monospacedDigit())
                .foregroundStyle(Theme.gray900)
                // In line with the folder's name.
                .padding(.leading, 24)
            }
        }
        .font(.geist(13))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.geist(12)).foregroundStyle(Theme.gray900)
    }
}

/// A session in the list, which lights up under the pointer when it leads
/// somewhere.
private struct SessionButtonStyle: ButtonStyle {
    var active: Bool

    func makeBody(configuration: Configuration) -> some View {
        Chrome(active: active, configuration: configuration)
    }

    private struct Chrome: View {
        var active: Bool
        var configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Theme.controlRadius)
            configuration.label
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(shape.fill(!active ? .clear : configuration.isPressed ? Theme.gray200 : hovering ? Theme.gray100 : .clear))
                .contentShape(shape)
                .onHover { hovering = $0 }
        }
    }
}

/// Offers to show activity at the end of the menu, until it is on or closed.
struct ActivityOffer: View {
    @ObservedObject var activity: ActivityModel
    @AppStorage(PrefKey.activityOffer) private var offer = true

    var body: some View {
        if !activity.enabled && offer {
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
            .overlay(alignment: .top) { Rule() }
        }
    }
}
