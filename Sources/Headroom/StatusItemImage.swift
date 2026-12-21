// SPDX-License-Identifier: MIT
//
// The menu bar icon: a small ring and the percentage, drawn into one image
// so the percentage can take the warning color. Without a warning it is a
// template image, which macOS tints to match the menu bar.

import AppKit
import HeadroomCore

enum StatusItemImage {
    static let height: CGFloat = 18
    static let ringSize: CGFloat = 14
    static let lineWidth: CGFloat = 2.2

    /// - Parameters:
    ///   - fraction: how full the ring is, 0 to 1; nil draws an empty ring
    ///   - text: the label, such as "42%" or "Week 18%"; nil for ring only
    ///   - color: warning color, or nil for the plain template look
    ///   - showRing: draw the ring
    static func make(fraction: Double?, text: String?, color: NSColor?, showRing: Bool = true) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let textColor: NSColor = color ?? .black
        let attributed = text.map { NSAttributedString(string: $0, attributes: [.font: font, .foregroundColor: textColor]) }
        let textSize = attributed?.size() ?? .zero
        let gap: CGFloat = (showRing && attributed != nil) ? 4 : 0
        let width = ceil((showRing ? ringSize : 0) + gap + textSize.width)

        let image = NSImage(size: NSSize(width: max(width, 1), height: height), flipped: false) { rect in
            if showRing {
                let ringRect = NSRect(x: lineWidth / 2, y: (rect.height - ringSize) / 2 + lineWidth / 2,
                                      width: ringSize - lineWidth, height: ringSize - lineWidth)
                let track = NSBezierPath(ovalIn: ringRect)
                track.lineWidth = lineWidth
                (color == nil ? NSColor.black.withAlphaComponent(0.28) : NSColor.labelColor.withAlphaComponent(0.25)).setStroke()
                track.stroke()

                if let fraction, fraction > 0 {
                    let center = NSPoint(x: ringRect.midX, y: ringRect.midY)
                    let arc = NSBezierPath()
                    // Clockwise from twelve o'clock.
                    arc.appendArc(withCenter: center, radius: ringRect.width / 2, startAngle: 90,
                                  endAngle: 90 - 360 * CGFloat(min(1, fraction)), clockwise: true)
                    arc.lineWidth = lineWidth
                    arc.lineCapStyle = .round
                    (color ?? .black).setStroke()
                    arc.stroke()
                }
            }
            if let attributed {
                let x = showRing ? ringSize + gap : 0
                attributed.draw(at: NSPoint(x: x, y: (rect.height - textSize.height) / 2))
            }
            return true
        }
        image.isTemplate = color == nil
        return image
    }
}
