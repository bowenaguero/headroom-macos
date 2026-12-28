// SPDX-License-Identifier: MIT
//
// Keeps the menu's window as tall as the menu.
//
// Built with the macOS 15 SDK and run on macOS 26, MenuBarExtra grows its
// window with the menu but never shrinks it. A menu that got shorter then
// floats in the middle of the taller, see-through window, away from the
// menu bar.

import AppKit
import SwiftUI

extension View {
    /// Shrinks the menu bar window to this view whenever it gets shorter.
    func fitsMenuWindow() -> some View { background(MenuWindowFitter()) }
}

private struct MenuWindowFitter: NSViewRepresentable {
    func makeNSView(context: Context) -> FitterView { FitterView() }
    func updateNSView(_ view: FitterView, context: Context) {}
}

/// Sits behind the menu, so its height is the menu's.
private final class FitterView: NSView {
    private var scheduled = false

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        schedule()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        schedule()
    }

    /// A window can't be resized in the middle of its own layout.
    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.scheduled = false
            self?.fit()
        }
    }

    private func fit() {
        guard let window, MenuBarToggle.isMenuWindow(window), frame.height > 0 else { return }
        let extra = window.frame.height - window.frameRect(forContentRect: NSRect(origin: .zero, size: frame.size)).height
        // Growing works, and is left to SwiftUI.
        guard extra >= 1 else { return }
        var fitted = window.frame
        fitted.size.height -= extra
        // The origin is at the bottom: this keeps the top where it is.
        fitted.origin.y += extra
        window.setFrame(fitted, display: true)
    }
}
