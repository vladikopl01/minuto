import SwiftUI

struct SessionControls: View {
    static let height: CGFloat = 29
    private let activeWidth: CGFloat = 76

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    let timer: TimerModel

    private var isBreak: Bool { timer.selectedKind.isBreak }
    private var animation: Animation? { reduceMotion ? nil : .easeOut(duration: 0.15) }

    var body: some View {
        HStack(spacing: 9) {
            HStack(spacing: 4) {
                let presets = timer.sessions[presetsFor: timer.selectedKind]
                ForEach(presets.indices, id: \.self) { index in
                    presetButton(minutes: presets[index])
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity)

            modeSwitch
        }
        .frame(height: Self.height)
    }

    private var modeSwitch: some View {
        HStack(spacing: 2) {
            modeButton("Focus", icon: "target", selected: !isBreak)
            modeButton("Break", icon: "cup.and.saucer", selected: isBreak)
        }
        .background(alignment: isBreak ? .trailing : .leading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(.white.opacity(colorScheme == .dark ? 0.13 : 1))
                .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                .frame(width: activeWidth)
        }
        .padding(2)
        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 10))
        .animation(animation, value: isBreak)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Session type")
    }

    private func modeButton(_ title: LocalizedStringKey, icon: String, selected: Bool) -> some View {
        Button {
            if !selected { timer.switchMode() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .foregroundStyle(selected ? Color.accentColor.mix(with: .primary, by: 0.22) : .secondary)
                if selected {
                    Text(title).font(.callout.weight(.semibold))
                }
            }
            .frame(width: selected ? activeWidth : 34, height: 25)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func presetButton(minutes: Int) -> some View {
        let selected = timer.inputMinutes == minutes
        let shape = Capsule(style: .circular)
        return Button {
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
                .background(selected ? Color.accentColor.opacity(0.19) : Color.primary.opacity(0.06), in: shape)
                .overlay {
                    if selected {
                        shape.strokeBorder(contrast == .increased ? Color.primary : Color.accentColor.opacity(0.3))
                    }
                }
                .animation(animation, value: selected)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help("Set to \(minutes) minutes")
        .accessibilityLabel("Set to \(minutes) minutes")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
