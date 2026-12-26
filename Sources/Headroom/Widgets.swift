// SPDX-License-Identifier: MIT
//
// The ring, bars and history chart in the menu.

import HeadroomCore
import SwiftUI

/// A ring that fills clockwise, with an optional tick for elapsed time.
struct RingView: View {
    var fraction: Double
    var color: Color
    /// How far through the window we are, 0 to 1, or nil for no tick.
    var marker: Double?
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.gray200, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: fraction)
            if let marker {
                GeometryReader { geo in
                    // A gap on each side keeps the tick visible over the fill.
                    let line = tick(in: geo.size, at: marker)
                    line.stroke(Theme.background100, lineWidth: 6)
                    line.stroke(Theme.gray1000, lineWidth: 2)
                }
            }
        }
        // Strokes are centered on the circle; keep them inside the frame.
        .padding(lineWidth / 2)
    }
}

extension RingView {
    /// A short radial line across the ring at `marker` (0 to 1, clockwise from the top).
    func tick(in size: CGSize, at marker: Double) -> Path {
        let r = min(size.width, size.height) / 2
        let radians = (360 * marker - 90) * Double.pi / 180
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let inner = r - lineWidth / 2 - 1
        let outer = r + lineWidth / 2 + 1
        var p = Path()
        p.move(to: CGPoint(x: c.x + inner * CGFloat(cos(radians)), y: c.y + inner * CGFloat(sin(radians))))
        p.addLine(to: CGPoint(x: c.x + outer * CGFloat(cos(radians)), y: c.y + outer * CGFloat(sin(radians))))
        return p
    }
}

/// A thin horizontal bar, with an optional tick for elapsed time.
struct MeterView: View {
    var fraction: Double
    var color: Color
    var marker: Double?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.gray200)
                Capsule().fill(color)
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
                    .animation(.easeOut(duration: 0.5), value: fraction)
            }
            // An overlay, so the taller tick doesn't stretch the bar.
            .overlay(alignment: .leading) {
                if let marker {
                    // A gap on each side keeps the tick visible over the fill.
                    ZStack {
                        Theme.background100.frame(width: 6, height: geo.size.height)
                        Theme.gray1000.frame(width: 2, height: geo.size.height + 4)
                    }
                    .offset(x: min(geo.size.width - 2, max(0, geo.size.width * marker - 1)) - 2)
                }
            }
        }
        .frame(height: 6)
    }
}

/// Usage so far this window, with a "now" line and a dashed projection.
struct SparklineView: View {
    var segments: [[(x: Double, y: Double)]]
    /// Where "now" is on the x axis, or nil.
    var nowX: Double?
    /// Where the projection ends, or nil.
    var projection: (x: Double, y: Double)?
    var color: Color

    var body: some View {
        Canvas { ctx, size in draw(&ctx, size: size) }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        // Room for the stroke, so the line isn't clipped at 0% or 100%.
        let pad = 1.5
        let w = size.width - 2 * pad, h = size.height - 2 * pad
        let point = { (x: Double, y: Double) in CGPoint(x: pad + x * w, y: pad + h - y * h) }
        let line = { (x0: Double, y0: Double, x1: Double, y1: Double) in
            Path { p in
                p.move(to: point(x0, y0))
                p.addLine(to: point(x1, y1))
            }
        }

        // Baseline and the 100% guide.
        ctx.stroke(line(0, 0, 1, 0), with: .color(Theme.gray400), lineWidth: 1)
        ctx.stroke(line(0, 1, 1, 1), with: .color(Theme.gray400), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

        if let nowX {
            ctx.stroke(line(nowX, 0, nowX, 1), with: .color(Theme.gray500), lineWidth: 1)
        }

        for seg in segments where !seg.isEmpty {
            var area = Path()
            area.move(to: point(seg[0].x, 0))
            for p in seg { area.addLine(to: point(p.x, p.y)) }
            area.addLine(to: point(seg[seg.count - 1].x, 0))
            area.closeSubpath()
            ctx.fill(area, with: .color(color.opacity(0.1)))

            var curve = Path()
            curve.move(to: point(seg[0].x, seg[0].y))
            for p in seg.dropFirst() { curve.addLine(to: point(p.x, p.y)) }
            ctx.stroke(curve, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }

        if let projection, let last = segments.last?.last {
            ctx.stroke(line(last.x, last.y, projection.x, projection.y), with: .color(color.opacity(0.7)), style: StrokeStyle(lineWidth: 1.1, dash: [4, 4]))
        }
    }
}

/// A row with a name, a bar and a value.
struct LimitRow: View {
    var name: String
    var value: String
    var fraction: Double
    var color: Color
    var valueColor: Color = Theme.gray1000
    var marker: Double?
    var showMeter = true
    /// Fixes the name's width and cuts off longer ones; nil fits the name.
    var nameWidth: CGFloat?
    var meterWidth: CGFloat = 150

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let nameWidth {
                    Text(name).lineLimit(1).frame(width: nameWidth, alignment: .leading)
                } else {
                    Text(name).fixedSize().frame(minWidth: 84, alignment: .leading)
                }
            }
            .foregroundStyle(Theme.gray900)
            if showMeter {
                MeterView(fraction: fraction, color: color, marker: marker)
                    .frame(minWidth: 60, maxWidth: meterWidth)
                    .layoutPriority(1)
            }
            Spacer(minLength: 0)
            Text(value).monospacedDigit().foregroundStyle(valueColor).fixedSize()
        }
        .font(.geist(13))
    }
}

/// A hairline between sections.
struct Rule: View {
    var body: some View {
        Theme.gray400.frame(height: 1)
    }
}

/// A part of the menu. It opens and closes when its row is clicked, and stays
/// the way it was left. The row reads the same either way: what it is, a few
/// words on it, and one value.
struct MenuSection<Content: View>: View {
    var part: MenuPart
    var title: String
    var detail: String
    var value: String
    var valueColor: Color = Theme.gray1000
    @ViewBuilder var content: Content

    @AppStorage(PrefKey.expandedSections) private var expanded = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Keeps the content on screen while it slides shut.
    @State private var closing = false

    private static var duration: Double { 0.25 }
    private var isOpen: Bool { MenuPart.parse(expanded).contains(part) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Text(title).font(.geist(14, .medium)).fixedSize().frame(minWidth: 84, alignment: .leading)
                    Text(detail).font(.geist(12)).foregroundStyle(Theme.gray900)
                    Spacer(minLength: 0)
                    Text(value).font(.geist(14).monospacedDigit()).foregroundStyle(valueColor).fixedSize()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.gray900)
                        .frame(width: 12, height: 12)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .lineLimit(1)
            }
            .buttonStyle(SectionButtonStyle())
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            Fold(progress: isOpen ? 1 : 0) {
                if isOpen || closing {
                    VStack(alignment: .leading, spacing: 8) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(EdgeInsets(top: 4, leading: 8, bottom: 12, trailing: 8))
                        .allowsHitTesting(isOpen)
                }
            }
            .opacity(isOpen ? 1 : 0)
            .clipped()
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(isOpen ? Theme.panel : .clear))
        .animation(reduceMotion ? nil : .easeOut(duration: Self.duration), value: isOpen)
        .padding(EdgeInsets(top: 0, leading: 8, bottom: 2, trailing: 8))
    }

    private func toggle() {
        if isOpen {
            closing = true
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration) { closing = false }
        }
        expanded = MenuPart.serialize(MenuPart.parse(expanded).symmetricDifference([part]))
    }
}

/// Shows the top part of its content, from none of it to all, so that what is
/// below moves along as it opens.
private struct Fold: Layout {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return CGSize(width: proposal.width ?? 0, height: 0) }
        let size = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: size.height * CGFloat(progress))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

/// A quiet line at the end of a section.
struct SectionNote: View {
    var text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.geist(12).monospacedDigit()).foregroundStyle(Theme.gray900).lineLimit(1)
    }
}

/// A section's row, which lights up under the pointer.
private struct SectionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Chrome(configuration: configuration)
    }

    private struct Chrome: View {
        var configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 8)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(configuration.isPressed ? Theme.gray200 : hovering ? Theme.gray100 : .clear))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}
