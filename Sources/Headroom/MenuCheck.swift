// SPDX-License-Identifier: MIT
//
// Debug builds only: opens the real menu, opens and closes its sections, and
// checks that it hangs from the menu bar the whole time. SwiftUI owns that
// window, so only a running app can tell. Run with
// HEADROOM_MENU_CHECK=1 .build/debug/Headroom; it exits with 1 on a failure.

#if DEBUG
import AppKit
import HeadroomCore
import SwiftUI

@MainActor
enum MenuCheck {
    static let isOn = ProcessInfo.processInfo.environment["HEADROOM_MENU_CHECK"] != nil

    private static let started = Date()
    private static var failures = 0

    static func model() -> AppModel {
        let now = Date()
        let usage = Usage(extra: ExtraUsage(used: 304.02, limit: 500, currency: "USD"))
        return AppModel(preview: UsageResult(usage: usage, source: "Claude Code", plan: "enterprise"),
                        ledger: Snapshot.sampleLedger(now: now), sessions: Snapshot.sampleSessions(now: now))
    }

    static func run() async {
        let defaults = Preferences.shared.defaults
        let all = MenuPart.serialize(Set(MenuPart.allCases))
        func set(_ parts: String) { defaults.set(parts, forKey: PrefKey.expandedSections) }

        set("")
        await pause(3)
        print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        MenuBarToggle.toggle()
        await watch("open the menu, all sections closed")
        guard let menu else { print("FAIL: the menu did not open"); exit(1) }
        let short = menu.frame.height
        // Sessions is the first of three rows of 44 points above the footer,
        // and stays this far from the top however much is open below it.
        let row = short - (40 + 3 * 44 - 20)
        click(menu, fromTop: row)
        await watch("click Sessions open", tallerThan: short)
        click(menu, fromTop: row)
        await watch("click Sessions closed", height: short)
        set(all)
        await watch("open all sections", tallerThan: short)
        let tall = menu.frame.height
        screenshot("open")
        set("")
        await watch("close all sections", height: short)
        screenshot("closed")
        await reopen()
        await watch("reopen the menu", height: short)
        set(all)
        await watch("open all sections again", height: tall)
        await reopen()
        await watch("reopen the menu, sections still open", height: tall)
        await reopen { set("") }
        await watch("reopen the menu, sections closed meanwhile", height: short)
        screenshot("reopened")
        set(all)
        await pause(0.1)
        set("")
        await watch("close the sections halfway through opening", height: short)
        set("")
        exit(failures == 0 ? 0 : 1)
    }

    private static var menu: NSWindow? {
        NSApp.windows.first { MenuBarToggle.isMenuWindow($0) && $0.isVisible }
    }

    private static var icon: NSWindow? { NSApp.windows.first(where: MenuBarToggle.isStatusBarWindow) }

    private static func reopen(meanwhile change: () -> Void = {}) async {
        MenuBarToggle.toggle()
        await pause(0.8)
        change()
        await pause(0.2)
        MenuBarToggle.toggle()
    }

    /// Follows the menu's window for a moment, printing each new frame, then
    /// checks that it hangs from the menu bar and is as tall as it should be.
    /// The menu is centered in a window that is too tall.
    private static func watch(_ step: String, height: CGFloat? = nil, tallerThan least: CGFloat = 0) async {
        print("\(step):")
        var last = NSRect.zero
        var gap: CGFloat = .infinity
        for _ in 0..<40 {
            if let menu, let icon {
                gap = icon.frame.minY - menu.frame.maxY
                if menu.frame != last {
                    last = menu.frame
                    print("  \(Int(Date().timeIntervalSince(started) * 1000)) ms: \(menu.frame), \(gap) below the menu bar")
                }
            }
            await pause(0.01)
        }
        if abs(gap) > 12 { fail("the menu is \(gap) points below the menu bar") }
        if last.height <= least { fail("the window is still \(last.height) points tall") }
        if let height, abs(last.height - height) > 1 { fail("the window is \(last.height) points tall, not \(height)") }
    }

    private static func fail(_ message: String) {
        failures += 1
        print("  FAIL: \(message)")
    }

    private static func click(_ window: NSWindow, fromTop y: CGFloat) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: 60, y: window.frame.height - y), modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }

    private static func screenshot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["HEADROOM_MENU_CHECK_DIR"] else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "\(dir)/\(name).png"]
        try? task.run()
        task.waitUntilExit()
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
    }
}
#endif
