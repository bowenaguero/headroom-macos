// SPDX-License-Identifier: MIT
//
// Colors, after the GNOME extension's stylesheet: one calm accent, with
// amber, orange and rose only when something runs high.

import AppKit
import HeadroomCore
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

enum Theme {
    static let accent = Color(hex: 0x26a69a)
    static let steady = Color(hex: 0x3c8ce7)
    static let warn = Color(hex: 0xe8a317)
    static let high = Color(hex: 0xf0773a)
    static let critical = Color(hex: 0xe5455f)

    /// Fill color for a percentage; the accent when colors are off or usage is low.
    static func fill(_ percent: Double, colors: Bool) -> Color {
        guard colors else { return accent }
        switch severity(percent) {
        case .ok: return accent
        case .warn: return warn
        case .high: return high
        case .critical: return critical
        }
    }

    /// Text color for a value: plain until it runs high.
    static func text(_ percent: Double, colors: Bool) -> Color {
        guard colors, severity(percent) != .ok else { return .primary }
        return fill(percent, colors: colors)
    }

    /// Brighter tones for the menu bar, readable on light and dark bars.
    static func menuBar(_ percent: Double) -> NSColor? {
        switch severity(percent) {
        case .ok: return nil
        case .warn: return NSColor(srgbRed: 0xe8 / 255, green: 0xa3 / 255, blue: 0x17 / 255, alpha: 1)
        case .high: return NSColor(srgbRed: 0xf0 / 255, green: 0x77 / 255, blue: 0x3a / 255, alpha: 1)
        case .critical: return NSColor(srgbRed: 0xe5 / 255, green: 0x45 / 255, blue: 0x5f / 255, alpha: 1)
        }
    }
}

/// Formats a reset time like the GNOME extension: "23:45", or "Wed 23:45" when it is far off.
func formatClock(_ date: Date?, now: Date = Date()) -> String {
    guard let date else { return "" }
    let time = DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
    let hours = date.timeIntervalSince(now) / 3600
    if hours > 20 {
        let f = DateFormatter()
        // A weekday is enough within the week; further out, name the date.
        f.setLocalizedDateFormatFromTemplate(hours > 6 * 24 ? "EEE MMM d" : "EEE")
        return "\(f.string(from: date)) \(time)"
    }
    return time
}

/// A reset date such as "Jan 1", with the time when it isn't local midnight
/// ("Dec 31, 4:00 PM"), since monthly limits reset at midnight UTC.
func formatResetDate(_ date: Date) -> String {
    let f = DateFormatter()
    let midnight = Calendar.current.startOfDay(for: date) == date
    f.setLocalizedDateFormatFromTemplate(midnight ? "MMMd" : "MMMdjmm")
    return f.string(from: date)
}
