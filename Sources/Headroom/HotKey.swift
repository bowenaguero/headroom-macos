// SPDX-License-Identifier: MIT
//
// The keyboard shortcut that opens Headroom's menu from anywhere.
//
// It is a Carbon hot key: still the system's API for global shortcuts, and
// unlike watching all key presses it needs no Accessibility permission.

import AppKit
import Carbon.HIToolbox
import HeadroomCore

/// Used from the main thread only.
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    /// Runs when the shortcut is pressed.
    var action: (() -> Void)?

    /// Registers `shortcut`, replacing the previous one. Returns false if
    /// macOS refused it, usually because another app already uses it.
    @discardableResult
    func register(_ shortcut: Shortcut?) -> Bool {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard let shortcut, shortcut.isValid else { return true }
        installHandler()
        let id = EventHotKeyID(signature: OSType(0x4844_524D), id: 1) // "HDRM"
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.keyCode, Self.carbonModifiers(shortcut.modifiers), id,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else { return false }
        hotKey = ref
        return true
    }

    private func installHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKeyCenter.shared.action?() }
            return noErr
        }, 1, &spec, nil, &handler)
    }

    static func carbonModifiers(_ m: Shortcut.Modifiers) -> UInt32 {
        var out = 0
        if m.contains(.command) { out |= cmdKey }
        if m.contains(.option) { out |= optionKey }
        if m.contains(.control) { out |= controlKey }
        if m.contains(.shift) { out |= shiftKey }
        return UInt32(out)
    }

    static func modifiers(from flags: NSEvent.ModifierFlags) -> Shortcut.Modifiers {
        var m: Shortcut.Modifiers = []
        if flags.contains(.command) { m.insert(.command) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.control) { m.insert(.control) }
        if flags.contains(.shift) { m.insert(.shift) }
        return m
    }
}

/// Opens or closes the menu bar window.
///
/// SwiftUI's MenuBarExtra has no API for this, so it clicks the status item's
/// button, which lives in a window of the private class NSStatusBarWindow.
enum MenuBarToggle {
    @MainActor
    static func toggle() {
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where isStatusBarWindow(window) {
            if let button = findButton(in: window.contentView) {
                button.performClick(nil)
                return
            }
        }
    }

    /// Whether a window is the one that holds the menu bar icon.
    static func isStatusBarWindow(_ window: NSWindow) -> Bool {
        window.className.contains("StatusBarWindow")
    }

    /// Whether a window is the one that opens from the menu bar icon.
    static func isMenuWindow(_ window: NSWindow) -> Bool {
        window.className.contains("MenuBarExtraWindow")
    }

    @MainActor
    private static func findButton(in view: NSView?) -> NSStatusBarButton? {
        guard let view else { return nil }
        if let button = view as? NSStatusBarButton { return button }
        for sub in view.subviews {
            if let found = findButton(in: sub) { return found }
        }
        return nil
    }
}
