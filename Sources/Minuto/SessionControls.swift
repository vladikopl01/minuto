import SwiftUI

extension SessionKind {
    var tint: Color { isBreak ? .breakAccent : .accentColor }
    var symbolTint: Color { tint.mix(with: .primary, by: 0.22) }
    var controlTint: Color { isBreak ? symbolTint : tint }
    var systemImage: String { isBreak ? "cup.and.saucer" : "target" }
}

extension View {
    func popoverShortcut(_ key: Character, when visible: Bool, help: String) -> some View {
        keyboardShortcut(visible ? KeyboardShortcut(KeyEquivalent(key)) : nil)
            .help("\(help) (⌘\(key.uppercased()))")
    }
}

struct SessionControls: View {
    static let height: CGFloat = 29

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let timer: TimerModel
    var isVisible = false

    private var isBreak: Bool { timer.selectedKind.isBreak }

    var body: some View {
        HStack(spacing: 9) {
            HStack(spacing: 4) {
                let presets = timer.sessions[presetsFor: timer.selectedKind]
                ForEach(presets.indices, id: \.self) { index in
                    presetButton(minutes: presets[index], index: index)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity)

            modeSwitch
        }
        .frame(height: Self.height)
    }

    private var modeSwitch: some View {
        let position: CGFloat = isBreak ? 1 : -1

        return HStack(spacing: 0) {
            modeButton(.focus)
            ModeTitle(position: position)
            modeButton(.rest)
        }
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(.white.opacity(colorScheme == .dark ? 0.13 : 1))
                .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                .frame(width: 76)
                .offset(x: position * 18)
        }
        .padding(2)
        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 10))
        .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: isBreak)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Session type")
    }

    private func modeButton(_ kind: SessionKind) -> some View {
        let selected = timer.selectedKind == kind
        return Button {
            // SwiftUI can reuse the shortcut action after the selection changes.
            if timer.selectedKind != kind { timer.switchMode() }
        } label: {
            Image(systemName: kind.systemImage)
                .foregroundStyle(selected ? kind.symbolTint : .secondary)
                .frame(width: 34, height: 25)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .popoverShortcut(kind.isBreak ? "b" : "f", when: isVisible, help: kind.title)
        .accessibilityLabel(kind.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func presetButton(minutes: Int, index: Int) -> some View {
        let selected = timer.focusUntil == nil && timer.inputMinutes == minutes
        let tint = timer.selectedKind.tint
        let shape = Capsule(style: .circular)
        return Button {
            timer.focusUntil = nil
            timer.durationInput = String(minutes)
        } label: {
            Text(TimerText.preset(minutes))
                .font(.callout.weight(selected ? .semibold : .medium).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(Color.primary.opacity(selected || contrast == .increased ? 1 : 0.72))
                .padding(.horizontal, 4)
                .frame(minWidth: 0, maxWidth: .infinity)
                .frame(height: 27)
                .background(selected ? tint.opacity(0.19) : Color.primary.opacity(0.06), in: shape)
                .overlay {
                    if selected {
                        shape.strokeBorder(contrast == .increased ? Color.primary : tint.opacity(0.3))
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .popoverShortcut(Character(String(index + 1)), when: isVisible, help: "Set to \(minutes) minutes")
        .accessibilityLabel("Set to \(minutes) minutes")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private nonisolated struct ModeTitle: View, Animatable {
    // Change the word at zero opacity, even when the user reverses mid-slide.
    var position: CGFloat

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Text(position > 0 ? "Break" : "Focus")
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .frame(width: 44)
            .opacity(abs(position))
            .offset(x: position * 8)
            .accessibilityHidden(true)
    }
}
