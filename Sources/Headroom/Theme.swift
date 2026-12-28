// SPDX-License-Identifier: MIT
//
// Colors and type from the Geist design system. Usage is drawn in plain ink;
// amber and red appear only when something runs high.
//
// A step's number says what it is for: 100-300 fill components, 400-600 are
// borders, 700-800 are solid fills, 900 is secondary text and 1000 primary.

import AppKit
import HeadroomCore
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }

    /// A color with a light and a dark value.
    convenience init(light: UInt32, dark: UInt32) {
        self.init(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        }
    }
}

extension Color {
    /// A color with a light and a dark value.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(light: light, dark: dark))
    }
}

enum Theme {
    static let background100 = Color(light: 0xffffff, dark: 0x000000)
    static let background200 = Color(light: 0xfafafa, dark: 0x000000)
    /// Behind an open section, quieter than anything Geist names.
    static let panel = Color(light: 0xf7f7f7, dark: 0x111111)
    static let gray100 = Color(light: 0xf2f2f2, dark: 0x1a1a1a)
    static let gray200 = Color(light: 0xebebeb, dark: 0x1f1f1f)
    static let gray400 = Color(light: 0xeaeaea, dark: 0x2e2e2e)
    static let gray500 = Color(light: 0xc9c9c9, dark: 0x454545)
    static let gray700 = Color(light: 0x8f8f8f, dark: 0x8f8f8f)
    static let gray900 = Color(light: 0x4d4d4d, dark: 0xa0a0a0)
    static let gray1000 = Color(light: 0x171717, dark: 0xededed)
    static let blue700 = Color(light: 0x006bff, dark: 0x006efe)
    static let blue900 = Color(nsColor: menuBarAttention)
    static let green700 = Color(light: 0x28a948, dark: 0x00ac3a)
    static let amber100 = Color(light: 0xfff6de, dark: 0x2a1700)
    static let amber400 = Color(light: 0xffdc73, dark: 0x5b3000)
    static let amber700 = Color(light: 0xffae00, dark: 0xffae00)
    static let amber900 = Color(light: 0xaa4d00, dark: 0xff9300)
    static let red700 = Color(light: 0xfc0035, dark: 0xf13242)
    static let red900 = Color(light: 0xd8001b, dark: 0xff565f)

    /// Corner radius of buttons, fields and notes.
    static let controlRadius: CGFloat = 6
    /// Corner radius of cards.
    static let cardRadius: CGFloat = 12

    /// Fill color for a percentage; plain ink when colors are off or usage is low.
    static func fill(_ percent: Double, colors: Bool) -> Color {
        guard colors else { return gray1000 }
        switch severity(percent) {
        case .ok: return gray1000
        case .warn: return amber700
        case .high: return amber900
        case .critical: return red700
        }
    }

    /// Text color for a value: plain until it runs high, then a step dark
    /// enough to read as text.
    static func text(_ percent: Double, colors: Bool) -> Color {
        guard colors else { return gray1000 }
        switch severity(percent) {
        case .ok: return gray1000
        case .warn, .high: return amber900
        case .critical: return red900
        }
    }

    /// Claude needs you. Blue, since amber already means running low.
    static let menuBarAttention = NSColor(light: 0x0068d6, dark: 0x52a8ff)

    /// Tones for the menu bar, readable on light and dark bars. They resolve
    /// when the icon is drawn.
    static func menuBar(_ percent: Double) -> NSColor? {
        switch severity(percent) {
        case .ok: return nil
        case .warn: return NSColor(light: 0xaa4d00, dark: 0xffae00)
        case .high: return NSColor(light: 0xaa4d00, dark: 0xff9300)
        case .critical: return NSColor(light: 0xd8001b, dark: 0xff565f)
        }
    }
}

extension Font {
    enum GeistWeight: String {
        case regular = "Geist-Regular"
        case medium = "Geist-Medium"
        case semibold = "Geist-SemiBold"
    }

    static func geist(_ size: CGFloat, _ weight: GeistWeight = .regular) -> Font {
        .custom(weight.rawValue, fixedSize: size)
    }
}

enum GeistFonts {
    /// Makes the bundled fonts available to this app. If they are missing,
    /// text falls back to the system font.
    static func register() {
        var folder = Bundle.main.resourceURL?.appendingPathComponent("Fonts", isDirectory: true)
        #if DEBUG
        // `swift run` has no app bundle; read them from the source tree.
        if Bundle.main.bundleURL.pathExtension != "app" {
            folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources/Fonts", isDirectory: true)
        }
        #endif
        guard let folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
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

/// The day of a reset, such as "Tue", or its time when that is soon.
func formatResetDay(_ date: Date, now: Date = Date()) -> String {
    if date.timeIntervalSince(now) <= 20 * 3600 { return formatClock(date, now: now) }
    let f = DateFormatter()
    f.setLocalizedDateFormatFromTemplate("EEE")
    return f.string(from: date)
}

/// When something began: a time today, or a weekday or date with it.
func formatSince(_ date: Date, now: Date = Date()) -> String {
    let time = DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
    let midnight = Calendar.current.startOfDay(for: now)
    if date >= midnight { return time }
    let f = DateFormatter()
    f.setLocalizedDateFormatFromTemplate(midnight.timeIntervalSince(date) < 6 * 86400 ? "EEE" : "MMMd")
    return "\(f.string(from: date)) \(time)"
}

/// A reset date such as "Jan 1", with the time when it isn't local midnight
/// ("Dec 31, 4:00 PM"), since monthly limits reset at midnight UTC.
func formatResetDate(_ date: Date, time: Bool = true) -> String {
    let f = DateFormatter()
    let dayOnly = !time || Calendar.current.startOfDay(for: date) == date
    f.setLocalizedDateFormatFromTemplate(dayOnly ? "MMMd" : "MMMdjmm")
    return f.string(from: date)
}
