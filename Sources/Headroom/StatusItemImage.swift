// SPDX-License-Identifier: MIT
//
// The menu bar icon: what Claude is doing, a small ring and the percentage,
// drawn into one image so its parts can take a color. Without any color it is
// a template image, which macOS tints to match the menu bar.

import AppKit
import HeadroomCore

enum StatusItemImage {
    static let height: CGFloat = 18
    static let ringSize: CGFloat = 14
    static let lineWidth: CGFloat = 2.2
    /// With a second ring inside: a little larger, with thinner lines.
    static let twoRingSize: CGFloat = 16
    static let twoLineWidth: CGFloat = 1.9
    /// Space between the two rings, in line widths.
    static let innerGap: CGFloat = 0.75
    /// The mark for a problem on Claude's side.
    static let problemSize = NSSize(width: 13, height: 12)

    /// What Claude is doing, left of the ring.
    struct Activity {
        var strokes: [ActivityStroke]
        /// Such as "Editing"; nil for the mark only.
        var text: String?
        /// Such as "1m 12s", drawn quieter since it changes every second.
        var time: String?
        /// nil for the plain look.
        var color: NSColor?

        static let markSize: CGFloat = 14
        static let gap: CGFloat = 4
        /// Room around the line between this and the ring.
        static let dividerGap: CGFloat = 7
        static let dividerHeight: CGFloat = 12
    }

    /// - Parameters:
    ///   - fraction: how full the ring is, 0 to 1; nil draws an empty ring
    ///   - text: the label, such as "42%" or "Week 18%"; nil for ring only
    ///   - color: warning color, or nil for the plain template look
    ///   - showRing: draw the ring
    ///   - inner: how full a second ring inside is, and its warning color
    ///   - problem: show that Claude Code has a problem
    ///   - activity: what Claude is doing, or nil for nothing
    static func make(fraction: Double?, text: String?, color: NSColor?, showRing: Bool = true,
                     inner: (fraction: Double, color: NSColor?)? = nil, problem: Bool = false, activity: Activity? = nil) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        // With a color anywhere, the plain parts have to find their own ink.
        let isTemplate = color == nil && inner?.color == nil && activity?.color == nil
        let ink: NSColor = isTemplate ? .black : .labelColor
        func label(_ text: String, _ color: NSColor?) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color ?? ink])
        }
        let attributed = text.map { label($0, color) }
        let textSize = attributed?.size() ?? .zero
        let gap: CGFloat = (showRing && attributed != nil) ? 4 : 0
        let doing = activity?.text.map { text in
            let all = NSMutableAttributedString(attributedString: label(text, activity?.color))
            if let time = activity?.time { all.append(label(" \(time)", ink.withAlphaComponent(0.65))) }
            return all
        }
        let doingSize = doing?.size() ?? .zero
        let dividerX = activity == nil ? 0
            : Activity.markSize + (doing == nil ? 0 : Activity.gap + ceil(doingSize.width)) + Activity.dividerGap
        let problemX = activity == nil ? 0 : dividerX + 1 + Activity.dividerGap
        let left = problemX + (problem ? problemSize.width + 5 : 0)
        let ringSize = inner == nil ? self.ringSize : twoRingSize
        let lineWidth = inner == nil ? self.lineWidth : twoLineWidth
        let width = ceil(left + (showRing ? ringSize : 0) + gap + textSize.width)

        let image = NSImage(size: NSSize(width: max(width, 1), height: height), flipped: false) { rect in
            if let activity {
                draw(activity.strokes, color: activity.color ?? ink, in: rect)
                doing?.draw(at: NSPoint(x: Activity.markSize + Activity.gap, y: (rect.height - doingSize.height) / 2))
                ink.withAlphaComponent(0.3).setFill()
                NSRect(x: dividerX, y: (rect.height - Activity.dividerHeight) / 2, width: 1, height: Activity.dividerHeight).fill()
            }
            if problem { drawProblem(at: NSPoint(x: problemX, y: (rect.height - problemSize.height) / 2), color: ink) }
            if showRing {
                let center = NSPoint(x: left + ringSize / 2, y: rect.height / 2)
                func ring(_ radius: CGFloat, _ fraction: Double?, _ color: NSColor?) {
                    let track = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
                    track.lineWidth = lineWidth
                    ink.withAlphaComponent(isTemplate ? 0.28 : 0.25).setStroke()
                    track.stroke()

                    guard let fraction, fraction > 0 else { return }
                    let arc = NSBezierPath()
                    // Clockwise from twelve o'clock.
                    arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                                  endAngle: 90 - 360 * CGFloat(min(1, fraction)), clockwise: true)
                    arc.lineWidth = lineWidth
                    arc.lineCapStyle = .round
                    (color ?? ink).setStroke()
                    arc.stroke()
                }
                let radius = (ringSize - lineWidth) / 2
                ring(radius, fraction, color)
                if let inner { ring(radius - lineWidth * (1 + innerGap), inner.fraction, inner.color) }
            }
            if let attributed {
                let x = left + (showRing ? ringSize + gap : 0)
                attributed.draw(at: NSPoint(x: x, y: (rect.height - textSize.height) / 2))
            }
            return true
        }
        image.isTemplate = isTemplate
        return image
    }

    /// A filled triangle with an exclamation mark cut out of it.
    private static func drawProblem(at origin: NSPoint, color: NSColor) {
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: origin.x + x, y: origin.y + y) }
        let triangle = NSBezierPath()
        triangle.move(to: point(6.5, 11))
        triangle.line(to: point(1, 1.2))
        triangle.line(to: point(12, 1.2))
        triangle.close()
        // The outline rounds the corners. It overlaps the fill, so both have to
        // be opaque, which the system's label color isn't.
        color.withAlphaComponent(1).set()
        triangle.lineWidth = 1.6
        triangle.lineJoinStyle = .round
        triangle.stroke()
        triangle.append(NSBezierPath(roundedRect: NSRect(origin: point(5.8, 4.4), size: NSSize(width: 1.4, height: 3.9)), xRadius: 0.7, yRadius: 0.7))
        triangle.append(NSBezierPath(ovalIn: NSRect(origin: point(5.7, 1.9), size: NSSize(width: 1.6, height: 1.6))))
        triangle.windingRule = .evenOdd
        triangle.fill()
    }

    private static func draw(_ strokes: [ActivityStroke], color: NSColor, in rect: NSRect) {
        let size = Activity.markSize
        // Strokes count from the top, the image from the bottom.
        func point(_ x: Double, _ y: Double) -> NSPoint {
            NSPoint(x: x * size, y: (rect.height + size) / 2 - y * size)
        }
        for stroke in strokes {
            let path = NSBezierPath()
            path.lineWidth = stroke.width * size
            path.lineCapStyle = .round
            path.move(to: point(stroke.x1, stroke.y1))
            path.line(to: point(stroke.x2, stroke.y2))
            color.withAlphaComponent(stroke.alpha).setStroke()
            path.stroke()
        }
    }
}
