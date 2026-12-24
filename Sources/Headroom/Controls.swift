// SPDX-License-Identifier: MIT
//
// Geist controls for the menu and the Settings window.

import SwiftUI

/// Buttons: solid ink for the main action, a border for the rest, and no
/// frame until hovered for icons and quiet links.
struct GeistButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, tertiary, icon }
    var kind: Kind = .secondary

    func makeBody(configuration: Configuration) -> some View {
        Chrome(kind: kind, configuration: configuration)
    }

    private struct Chrome: View {
        var kind: Kind
        var configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        var body: some View {
            let active = enabled && (hovering || configuration.isPressed)
            let shape = RoundedRectangle(cornerRadius: Theme.controlRadius)
            configuration.label
                .font(.geist(kind == .tertiary ? 12 : 13, kind == .tertiary ? .regular : .medium))
                .foregroundStyle(text(active))
                .padding(.horizontal, kind == .icon ? 0 : kind == .tertiary ? 8 : 12)
                .frame(width: kind == .icon ? 28 : nil, height: kind == .icon ? 28 : kind == .tertiary ? 24 : 32)
                .background(shape.fill(fill(active)))
                .overlay { if kind == .secondary { shape.strokeBorder(Theme.gray400) } }
                .contentShape(shape)
                .opacity(enabled ? 1 : 0.5)
                .onHover { hovering = $0 }
        }

        private func text(_ active: Bool) -> Color {
            switch kind {
            case .primary: return Theme.background100
            case .secondary: return Theme.gray1000
            case .tertiary, .icon: return active ? Theme.gray1000 : Theme.gray900
            }
        }

        private func fill(_ active: Bool) -> Color {
            switch kind {
            case .primary: return active ? Theme.gray1000.opacity(0.85) : Theme.gray1000
            case .secondary: return active ? Theme.gray100 : Theme.background100
            case .tertiary, .icon: return active ? Theme.gray200 : .clear
            }
        }
    }
}

/// A row of choices in one frame, with the current one filled.
struct GeistSegments: View {
    var title: String
    @Binding var selection: String
    var options: [(value: String, label: String)]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.label)
                        .font(.geist(12, .medium))
                        .foregroundStyle(on ? Theme.gray1000 : Theme.gray900)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 4).fill(on ? Theme.gray200 : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.gray400))
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
            }
        }
    }
}

/// An on/off switch. The label is for assistive tools; rows draw their own.
struct GeistSwitch: View {
    var title: String
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Capsule()
                .fill(isOn ? Theme.blue700 : Theme.gray200)
                .overlay { if !isOn { Capsule().strokeBorder(Theme.gray500) } }
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white)
                        .overlay { if !isOn { Circle().strokeBorder(Theme.gray500) } }
                        .padding(isOn ? 2 : 0)
                }
                .frame(width: 32, height: 18)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.5)
        .animation(.easeOut(duration: 0.15), value: isOn)
        .accessibilityRepresentation { Toggle(title, isOn: $isOn) }
    }
}

/// A pop-up list of choices.
struct GeistSelect: View {
    var title: String
    @Binding var selection: String
    var options: [(value: String, label: String)]

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Text(options.first { $0.value == selection }?.label ?? selection)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.gray900)
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(GeistButtonStyle(kind: .secondary))
        .fixedSize()
        .accessibilityLabel(title)
    }
}

/// A value with buttons to lower and raise it.
struct GeistStepper: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var label: String

    var body: some View {
        HStack(spacing: 2) {
            button("minus", to: value - step)
            Text(label)
                .font(.geist(13, .medium).monospacedDigit())
                .frame(minWidth: 52)
            button("plus", to: value + step)
        }
        .padding(1)
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.gray400))
        .accessibilityRepresentation {
            Stepper(value: $value, in: range, step: step) { Text("\(title) \(label)") }
        }
    }

    private func button(_ symbol: String, to target: Double) -> some View {
        Button {
            value = min(range.upperBound, max(range.lowerBound, target))
        } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
        }
        .buttonStyle(GeistButtonStyle(kind: .icon))
        .disabled(!range.contains(target))
    }
}

/// The frame around a text field, which darkens while it has focus.
private struct GeistField: ViewModifier {
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .foregroundStyle(Theme.gray1000)
            .focused($focused)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.background100))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(focused ? Theme.gray1000 : Theme.gray400))
            .opacity(enabled ? 1 : 0.5)
    }
}

extension View {
    func geistField() -> some View { modifier(GeistField()) }
}

/// A group of settings: a title over a bordered card of rows.
struct SettingsCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius)
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.geist(14, .semibold)).tracking(-0.28)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(shape.fill(Theme.background100))
                .overlay(shape.strokeBorder(Theme.gray400))
        }
    }
}

/// A setting: its name and an explanation, with the control at the far end.
struct SettingsRow<Control: View>: View {
    var title: String
    var help: String?
    /// The first row in a card has no line above it.
    var first = false
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.geist(13, .medium))
                if let help { SettingsHelp(text: help) }
            }
            Spacer(minLength: 0)
            control
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 48)
        .overlay(alignment: .top) { if !first { Rule() } }
    }
}

/// Small explanatory or error text in Settings.
struct SettingsHelp: View {
    var text: String
    var isError = false

    var body: some View {
        Text(text)
            .font(.geist(12))
            .lineSpacing(2)
            .foregroundStyle(isError ? Theme.red900 : Theme.gray900)
            .fixedSize(horizontal: false, vertical: true)
    }
}
