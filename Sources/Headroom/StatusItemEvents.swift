// SPDX-License-Identifier: MIT
//
// Scrolling over the menu bar icon and middle-clicking it.
//
// SwiftUI's MenuBarExtra has no API for either, but the icon lives in one of
// the app's own windows, so a local event monitor sees its events. Local
// monitors only get events sent to this app and need no permission.

import AppKit
import HeadroomCore

@MainActor
final class StatusItemEvents {
    private var monitor: Any?
    private var scroll = ScrollStepper()

    /// Called with a positive number for the next limit, negative for the previous one.
    var onScroll: ((Int) -> Void)?
    var onMiddleClick: (() -> Void)?
    var scrollEnabled: () -> Bool = { true }
    var middleClickEnabled: () -> Bool = { true }

    func start() {
        guard monitor == nil else { return }
        // PROBE-START
        NSEvent.addLocalMonitorForEvents(matching: .any) { e in
            if e.type != .appKitDefined { FileHandle.standardError.write("PROBE local type=\(e.type.rawValue) win=\(e.window?.className ?? "nil")\n".data(using: .utf8)!) }
            return e
        }
        NSEvent.addGlobalMonitorForEvents(matching: [.otherMouseDown, .otherMouseUp, .scrollWheel, .leftMouseDown, .rightMouseDown]) { e in
            FileHandle.standardError.write("PROBE global type=\(e.type.rawValue) btn=\(e.type == .scrollWheel ? -1 : e.buttonNumber) loc=\(NSEvent.mouseLocation)\n".data(using: .utf8)!)
        }
        // PROBE-END
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .otherMouseDown]) { [weak self] event in
            // AppKit calls local monitors on the main thread.
            let handled = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return handled ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        FileHandle.standardError.write("PROBE type=\(event.type.rawValue) win=\(event.window?.className ?? "nil") dy=\(event.scrollingDeltaY) precise=\(event.hasPreciseScrollingDeltas)\n".data(using: .utf8)!)
        guard let window = event.window, MenuBarToggle.isStatusBarWindow(window) else { return false }
        switch event.type {
        case .otherMouseDown:
            guard event.buttonNumber == 2, middleClickEnabled() else { return false }
            FileHandle.standardError.write("PROBE middle\n".data(using: .utf8)!)
            onMiddleClick?()
            return true
        case .scrollWheel:
            guard scrollEnabled() else { return false }
            // Momentum after the fingers lift would skip past limits.
            guard event.momentumPhase.isEmpty else { return true }
            if event.phase.contains(.began) { scroll.reset() }
            let steps = scroll.add(deltaY: Double(event.scrollingDeltaY), precise: event.hasPreciseScrollingDeltas)
            FileHandle.standardError.write("PROBE steps=\(steps)\n".data(using: .utf8)!)
            if steps != 0 { onScroll?(steps) }
            return true
        default:
            return false
        }
    }
}
