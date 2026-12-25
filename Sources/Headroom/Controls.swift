// SPDX-License-Identifier: MIT
//
// Geist controls for the menu and the Settings window.

import SwiftUI

/// Buttons: solid ink for the main action, a border for the rest, and no
/// frame until hovered for icons and quiet links.
struct GeistButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, tertiary, link, icon }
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
                .font(kind == .icon ? .system(size: 14, weight: .medium) : .geist(small ? 12 : 14, kind == .tertiary ? .regular : .medium))
                .foregroundStyle(text(active))
                .padding(.horizontal, kind == .icon ? 0 : small ? 8 : 12)
                .frame(width: kind == .icon ? 32 : nil, height: small ? 24 : 32)
                .background(shape.fill(fill(active)))
                .overlay { if kind == .secondary { shape.strokeBorder(Theme.gray400) } }
                .contentShape(shape)
                .opacity(enabled ? 1 : 0.5)
                .onHover { hovering = $0 }
        }

        private var small: Bool { kind == .tertiary || kind == .link }

        private func text(_ active: Bool) -> Color {
            switch kind {
            case .primary: return Theme.background100
            case .secondary, .link: return Theme.gray1000
            case .tertiary, .icon: return active ? Theme.gray1000 : Theme.gray900
            }
        }

        private func fill(_ active: Bool) -> Color {
            switch kind {
            case .primary: return active ? Theme.gray1000.opacity(0.85) : Theme.gray1000
            case .secondary: return active ? Theme.gray100 : Theme.background100
            case .tertiary, .link, .icon: return active ? Theme.gray200 : .clear
            }
        }
    }
}

/// A row of choices in one frame, with the current one filled.
struct GeistSegments<Label: View>: View {
    var title: String
    @Binding var selection: String
    var options: [(value: String, label: String)]
    /// Draws a choice, from its value and label.
    @ViewBuilder var label: (String, String) -> Label

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    label(option.value, option.label)
                        .font(.geist(12, .medium))
                        .foregroundStyle(on ? Theme.gray1000 : Theme.gray900)
                        .padding(.horizontal, 8)
                        .frame(height: 20)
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

extension GeistSegments where Label == Text {
    init(title: String, selection: Binding<String>, options: [(value: String, label: String)]) {
        self.init(title: title, selection: selection, options: options) { Text($1) }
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
                .fill(isOn ? Theme.blue700 : Theme.gray500)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle().fill(.white)
                        .padding(3)
                }
                .frame(width: 44, height: 24)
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
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: 7))
            }
            .font(.geist(14))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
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
        HStack(spacing: 8) {
            Text(label).font(.geist(14).monospacedDigit()).padding(.trailing, 4)
            button("minus", to: value - step)
            button("plus", to: value + step)
        }
        .accessibilityRepresentation {
            Stepper(value: $value, in: range, step: step) { Text("\(title) \(label)") }
        }
    }

    private func button(_ symbol: String, to target: Double) -> some View {
        Button {
            value = min(range.upperBound, max(range.lowerBound, target))
        } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).frame(width: 6)
        }
        .buttonStyle(GeistButtonStyle(kind: .secondary))
        .disabled(!range.contains(target))
    }
}

/// A group of settings: a title and an explanation over a card of rows.
struct SettingsCard<Content: View>: View {
    var title: String
    var help: String?
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.geist(14, .semibold))
                if let help {
                    Text(help).font(.geist(13)).lineSpacing(2).foregroundStyle(Theme.gray900)
                        .fixedSize(horizontal: false, vertical: true)
                }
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
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.geist(14))
                if let help { SettingsHelp(text: help) }
            }
            Spacer(minLength: 0)
            control
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .overlay(alignment: .top) { if !first { Rule() } }
    }
}

/// A row that is a text field: its name in small type over the value.
struct SettingsField<Accessory: View>: View {
    var title: String
    @Binding var text: String
    var prompt: String
    var first = false
    var secure = false
    var onSubmit: () -> Void = {}
    /// Buttons after the pencil.
    @ViewBuilder var accessory: Accessory
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.geist(12)).foregroundStyle(Theme.gray900)
                Group {
                    if secure {
                        SecureField(title, text: $text, prompt: Text(prompt))
                    } else {
                        TextField(title, text: $text, prompt: Text(prompt))
                    }
                }
                .textFieldStyle(.plain)
                .font(.geist(14).monospacedDigit())
                .labelsHidden()
                .focused($focused)
                .onSubmit(onSubmit)
            }
            Button { focused = true } label: { Image(systemName: "pencil") }
                .buttonStyle(GeistButtonStyle(kind: .icon))
                .accessibilityHidden(true)
            accessory
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.blue700, lineWidth: 2).padding(4)
            }
        }
        .overlay(alignment: .top) { if !first { Rule() } }
        .opacity(enabled ? 1 : 0.5)
    }
}

extension SettingsField where Accessory == EmptyView {
    init(title: String, text: Binding<String>, prompt: String, first: Bool = false, onSubmit: @escaping () -> Void = {}) {
        self.init(title: title, text: text, prompt: prompt, first: first, secure: false, onSubmit: onSubmit) { EmptyView() }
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
