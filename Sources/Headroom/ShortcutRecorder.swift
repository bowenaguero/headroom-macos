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
            HStack(spacing: 8) {
                if !recording {
                    Text(current?.display ?? "Off")
                        .font(.geist(14))
                        .foregroundStyle(current == nil ? Theme.gray900 : Theme.gray1000)
                }
                Button(recording ? "Press keys…" : "Set…") {
                    recording ? stop() : start()
                }
                .buttonStyle(GeistButtonStyle())
                .accessibilityLabel(recording ? "Press the new shortcut" : "Set the shortcut")
                Button {
                    shortcut = ""
                } label: {
                    Image(systemName: "delete.left")
                }
                .buttonStyle(GeistButtonStyle(kind: .icon))
                .help("Turn the shortcut off")
                .accessibilityLabel("Turn the shortcut off")
                .disabled(current == nil || recording)
            }
            if let hint {
                SettingsHelp(text: hint)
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
