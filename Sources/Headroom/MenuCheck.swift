// SPDX-License-Identifier: MIT
//
// Debug builds only: opens the real menu, goes through its tabs and back,
// and checks that it hangs from the menu bar the whole time. SwiftUI owns that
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

    /// With one session, so that the other tabs are taller.
    private static let shown: AppModel = {
        let now = Date()
        func reset(in hours: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(hours * 3600)) }
        let json: JSON = [
            "five_hour": ["utilization": 42, "resets_at": reset(in: 2)] as JSON,
            "seven_day": ["utilization": 46, "resets_at": reset(in: 80)] as JSON,
            "seven_day_opus": ["utilization": 40, "resets_at": reset(in: 80)] as JSON,
            "seven_day_fable": ["utilization": 30, "resets_at": reset(in: 80)] as JSON,
        ]
        let usage = (try? parseUsage(json)) ?? Usage()
        return AppModel(preview: UsageResult(usage: usage, source: "Claude Code", plan: "max"),
                        ledger: Snapshot.sampleLedger(now: now), sessions: Array(Snapshot.sampleSessions(now: now).prefix(1)))
    }()

    static func model() -> AppModel { shown }

    static func run() async {
        await pause(3)
        print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        MenuBarToggle.toggle()
        await watch("open the menu")
        guard let menu else { print("FAIL: the menu did not open"); exit(1) }
        let short = menu.frame.height
        screenshot("main")
        // The tabs are above the only session, which has two lines and the footer below.
        let tabs = short - (41 + 8 + 41 + 6 + 25)
        click(menu, x: 300, fromTop: tabs)
        await watch("click the tokens tab", tallerThan: short)
        let tall = menu.frame.height
        screenshot("tokens")
        click(menu, x: 180, fromTop: tabs)
        await watch("click the limits tab", tallerThan: short)
        if shown.tab != .limits { fail("the limits tab is not open") }
        screenshot("limits")
        click(menu, x: 60, fromTop: tabs)
        await watch("click the sessions tab", height: short)
        shown.tab = .tokens
        await watch("show the tokens", height: tall)
        await reopen()
        await watch("reopen the menu, back on its first tab", height: short)
        await reopen { shown.tab = .tokens }
        await watch("reopen the menu, on the tokens meanwhile", height: tall)
        shown.tab = .sessions
        await pause(0.05)
        shown.tab = .tokens
        await pause(0.05)
        shown.tab = .sessions
        await watch("go back and forth quickly", height: short)
        screenshot("reopened")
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

    private static func click(_ window: NSWindow, x: CGFloat, fromTop y: CGFloat) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: window.frame.height - y), modifierFlags: [],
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
