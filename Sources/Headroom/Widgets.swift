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
    var lineWidth: CGFloat = 9

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: fraction)
            if let marker {
                GeometryReader { geo in
                    tick(in: geo.size, at: marker)
                        .stroke(Color.primary.opacity(0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
        }
    }
}

extension RingView {
    /// A short radial line across the ring at `marker` (0 to 1, clockwise from the top).
    func tick(in size: CGSize, at marker: Double) -> Path {
        let r = min(size.width, size.height) / 2
        let radians = (360 * marker - 90) * Double.pi / 180
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let inner = r - lineWidth / 2 - 2
        let outer = r + lineWidth / 2 + 2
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
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(color)
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
                    .animation(.easeOut(duration: 0.5), value: fraction)
                if let marker {
                    Rectangle()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 2, height: geo.size.height + 4)
                        .offset(x: geo.size.width * marker - 1)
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
        let w = size.width, h = size.height
        let point = { (x: Double, y: Double) in CGPoint(x: x * w, y: h - y * h) }

        // Baseline and the 100% guide.
        var guides = Path()
        guides.move(to: CGPoint(x: 0, y: h - 0.5))
        guides.addLine(to: CGPoint(x: w, y: h - 0.5))
        guides.move(to: CGPoint(x: 0, y: 0.5))
        guides.addLine(to: CGPoint(x: w, y: 0.5))
        ctx.stroke(guides, with: .color(.primary.opacity(0.12)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

        if let nowX {
            var line = Path()
            line.move(to: CGPoint(x: nowX * w, y: 0))
            line.addLine(to: CGPoint(x: nowX * w, y: h))
            ctx.stroke(line, with: .color(.primary.opacity(0.3)), lineWidth: 1)
        }

        for seg in segments where !seg.isEmpty {
            var area = Path()
            area.move(to: CGPoint(x: seg[0].x * w, y: h))
            for p in seg { area.addLine(to: point(p.x, p.y)) }
            area.addLine(to: CGPoint(x: seg[seg.count - 1].x * w, y: h))
            area.closeSubpath()
            ctx.fill(area, with: .color(color.opacity(0.18)))

            var line = Path()
            line.move(to: point(seg[0].x, seg[0].y))
            for p in seg.dropFirst() { line.addLine(to: point(p.x, p.y)) }
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }

        if let projection, let last = segments.last?.last {
            var dash = Path()
            dash.move(to: point(last.x, last.y))
            dash.addLine(to: point(projection.x, projection.y))
            ctx.stroke(dash, with: .color(color.opacity(0.7)), style: StrokeStyle(lineWidth: 1.4, dash: [3, 3]))
        }
    }
}

/// A small uppercase section title.
struct SectionTitle: View {
    var text: String
    var meta: String = ""

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Spacer()
            if !meta.isEmpty {
                Text(meta).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// A row with a name, a value and a bar under them.
struct LimitRow: View {
    var name: String
    var value: String
    var fraction: Double
    var color: Color
    var valueColor: Color = .primary
    var marker: Double?
    var showMeter = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).font(.callout)
                Spacer()
                Text(value).font(.callout.monospacedDigit()).foregroundStyle(valueColor)
            }
            if showMeter {
                MeterView(fraction: fraction, color: color, marker: marker)
            }
        }
    }
}
