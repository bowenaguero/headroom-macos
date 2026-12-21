// SPDX-License-Identifier: MIT
//
// A keyboard shortcut, as saved in the settings and shown to the user.
// Platform-neutral, so the formatting and parsing can be tested anywhere;
// the app turns it into a Carbon hot key.

import Foundation

public struct Shortcut: Equatable, Sendable {
    public struct Modifiers: OptionSet, Equatable, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    /// The virtual key code (kVK_*).
    public var keyCode: UInt32
    public var modifiers: Modifiers
    /// What the key shows, such as "U", "Space" or "F5".
    public var key: String

    public init(keyCode: UInt32, modifiers: Modifiers, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// A global shortcut needs Command, Control or Option, so typing alone never triggers it.
    /// Function keys are the exception.
    public var isValid: Bool {
        !modifiers.intersection([.command, .control, .option]).isEmpty || Shortcut.isFunctionKey(keyCode)
    }

    static func isFunctionKey(_ code: UInt32) -> Bool {
        // kVK_F1...kVK_F20 are scattered; these are their codes.
        [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90].contains(code)
    }

    /// "⌃⌥⇧⌘U", in the order macOS menus use.
    public var display: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s + key
    }

    /// Saved form: "keyCode:modifiers:key".
    public var serialized: String { "\(keyCode):\(modifiers.rawValue):\(key)" }

    public init?(serialized text: String) {
        let parts = text.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let code = UInt32(parts[0]), let mods = UInt(parts[1]), !parts[2].isEmpty else { return nil }
        self.init(keyCode: code, modifiers: Modifiers(rawValue: mods), key: String(parts[2]))
    }

    /// Names for keys whose character is blank or unclear.
    public static func keyName(keyCode: UInt32, characters: String?) -> String {
        let named: [UInt32: String] = [
            49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
            106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        ]
        if let name = named[keyCode] { return name }
        let text = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return text.isEmpty ? "Key \(keyCode)" : text
    }
}
