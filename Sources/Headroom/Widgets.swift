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

/// A limit or a project: a name, a bar and a value.
struct LimitRow: View {
    /// The same for every row, so the bars line up.
    static let nameWidth: CGFloat = 92
    static let spacing: CGFloat = 12

    var name: String
    var value: String
    var fraction: Double
    var color: Color
    var valueColor: Color = Theme.gray1000
    var marker: Double?
    var showMeter = true

    var body: some View {
        HStack(spacing: Self.spacing) {
            Text(name).lineLimit(1).frame(width: Self.nameWidth, alignment: .leading)
            if showMeter {
                // Narrower beside a long amount.
                MeterView(fraction: fraction, color: color, marker: marker)
                    .frame(minWidth: 60, maxWidth: 124)
                    .layoutPriority(1)
            }
            Text(value).monospacedDigit().foregroundStyle(valueColor).fixedSize()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.geist(13))
    }
}

/// A hairline between blocks.
struct Rule: View {
    /// The menu's stay in line with its text.
    var inset: CGFloat = 0

    var body: some View {
        Theme.gray400.frame(height: 1).padding(.horizontal, inset)
    }
}

/// Secondary words on a line of their own.
struct QuietText: View {
    var text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.geist(12).monospacedDigit()).foregroundStyle(Theme.gray900).lineLimit(1)
    }
}

/// A row that lights up under the pointer, reaching past the text on both sides.
struct RowButtonStyle: ButtonStyle {
    /// Off for a row that leads nowhere.
    var active = true
    var verticalPadding: CGFloat = 4

    func makeBody(configuration: Configuration) -> some View {
        Chrome(style: self, configuration: configuration)
    }

    private struct Chrome: View {
        var style: RowButtonStyle
        var configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Theme.controlRadius)
            configuration.label
                .padding(.horizontal, 8)
                .padding(.vertical, style.verticalPadding)
                .background(shape.fill(!style.active ? .clear : configuration.isPressed ? Theme.gray200 : hovering ? Theme.gray100 : .clear))
                .contentShape(shape)
                .onHover { hovering = $0 }
        }
    }
}
