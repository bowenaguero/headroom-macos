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
    ///   - activity: what Claude is doing, or nil for nothing
    static func make(fraction: Double?, text: String?, color: NSColor?, showRing: Bool = true, activity: Activity? = nil) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        // With a color anywhere, the plain parts have to find their own ink.
        let isTemplate = color == nil && activity?.color == nil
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
        let left = activity == nil ? 0 : dividerX + 1 + Activity.dividerGap
        let width = ceil(left + (showRing ? ringSize : 0) + gap + textSize.width)

        let image = NSImage(size: NSSize(width: max(width, 1), height: height), flipped: false) { rect in
            if let activity {
                draw(activity.strokes, color: activity.color ?? ink, in: rect)
                doing?.draw(at: NSPoint(x: Activity.markSize + Activity.gap, y: (rect.height - doingSize.height) / 2))
                ink.withAlphaComponent(0.3).setFill()
                NSRect(x: dividerX, y: (rect.height - Activity.dividerHeight) / 2, width: 1, height: Activity.dividerHeight).fill()
            }
            if showRing {
                let ringRect = NSRect(x: left + lineWidth / 2, y: (rect.height - ringSize) / 2 + lineWidth / 2,
                                      width: ringSize - lineWidth, height: ringSize - lineWidth)
                let track = NSBezierPath(ovalIn: ringRect)
                track.lineWidth = lineWidth
                ink.withAlphaComponent(isTemplate ? 0.28 : 0.25).setStroke()
                track.stroke()

                if let fraction, fraction > 0 {
                    let center = NSPoint(x: ringRect.midX, y: ringRect.midY)
                    let arc = NSBezierPath()
                    // Clockwise from twelve o'clock.
                    arc.appendArc(withCenter: center, radius: ringRect.width / 2, startAngle: 90,
                                  endAngle: 90 - 360 * CGFloat(min(1, fraction)), clockwise: true)
                    arc.lineWidth = lineWidth
                    arc.lineCapStyle = .round
                    (color ?? ink).setStroke()
                    arc.stroke()
                }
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
