// SPDX-License-Identifier: MIT
//
// A control for picking the keyboard shortcut: click it, then press the keys.

import AppKit
import HeadroomCore
import SwiftUI

struct ShortcutRecorder: View {
    @Binding var shortcut: String
    @State private var recording = false
    @State private var monitor: Any?
    @State private var hint: String?

    private var current: Shortcut? { Shortcut(serialized: shortcut) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    recording ? stop() : start()
                } label: {
                    Text(recording ? "Press keys…" : current?.display ?? "Record Shortcut")
                        .frame(minWidth: 110)
                        .monospacedDigit()
                }
                if current != nil && !recording {
                    Button {
                        shortcut = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .help("Turn the shortcut off")
                }
            }
            if let hint {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        hint = "Use ⌘, ⌃ or ⌥ with a key. Esc cancels."
        // Stop the current shortcut firing while a new one is typed.
        HotKeyCenter.shared.register(nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            hint = nil
            HotKeyCenter.shared.register(current)
        }
    }

    private func handle(_ event: NSEvent) {
        let code = UInt32(event.keyCode)
        let mods = HotKeyCenter.modifiers(from: event.modifierFlags.intersection(.deviceIndependentFlagsMask))
        if code == 53 && mods.isEmpty { // Esc
            stop()
            return
        }
        if (code == 51 || code == 117) && mods.isEmpty { // Delete clears it
            shortcut = ""
            stop()
            return
        }
        let candidate = Shortcut(keyCode: code, modifiers: mods,
                                 key: Shortcut.keyName(keyCode: code, characters: event.charactersIgnoringModifiers))
        guard candidate.isValid else {
            hint = "Add ⌘, ⌃ or ⌥ so typing doesn’t trigger it."
            return
        }
        shortcut = candidate.serialized
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hint = HotKeyCenter.shared.register(candidate) ? nil : "Another app is using \(candidate.display). Try another."
    }
}
