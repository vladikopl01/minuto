import SwiftUI

struct UndoStopButton: View {
    let kind: SessionKind
    let deadline: ContinuousClock.Instant
    let isVisible: Bool
    let undo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: undo) {
            Label("Undo", systemImage: "arrow.uturn.backward")
                .font(.body.weight(.medium))
                .frame(minWidth: 84, minHeight: 36)
                .background {
                    // Reopening the popover must pick up the original eight-second window.
                    TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1 / 30, paused: !isVisible)) { _ in
                        let fraction = ContinuousClock.now.duration(to: deadline) / TimerModel.undoWindow
                        kind.tint.opacity(0.20)
                            .scaleEffect(x: min(1, max(0, fraction)), anchor: .leading)
                    }
                }
                .background(.fill.tertiary)
                .clipShape(.rect(cornerRadius: 7))
                .contentShape(.rect(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Undo stop")
        .help("Undo stop")
    }
}

struct GoalConfetti: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launched = false

    var body: some View {
        if reduceMotion {
            HStack {
                Image(systemName: "sparkles")
                Spacer()
                Image(systemName: "sparkles")
            }
            .foregroundStyle(.tint)
            .frame(width: 106, height: 34, alignment: .center)
            .frame(maxHeight: .infinity, alignment: .bottom)
        } else {
            KeyframeAnimator(initialValue: 0.0, trigger: launched) { progress in
                GoalParticles(progress: progress)
            } keyframes: { _ in
                LinearKeyframe(1, duration: 2.2)
            }
            .onAppear { launched = true }
        }
    }
}

private struct GoalParticles: View {
    let progress: Double
    private static let colors: [Color] = [.blue, .orange, .mint, .pink, .indigo, .yellow]

    var body: some View {
        Canvas { context, size in
            // Deterministic launch angles keep each strip on the same arc across frames.
            for index in 0..<28 {
                let phase = Double(index) * 2.4
                let t = progress - Double(index % 5) * 0.018
                guard t > 0 else { continue }
                let speed = 440 + 115 * cos(phase * 3)
                let x = size.width / 2 + sin(phase) * 145 * (1 - exp(-3 * t)) + 6 * sin(t * 11 + phase)
                let y = size.height - 18 - speed * t + 490 * t * t
                var piece = context
                piece.opacity = min(1, (1 - progress) * 5)
                piece.translateBy(x: x, y: y)
                piece.rotate(by: .radians(phase + t * (index.isMultiple(of: 2) ? 8 : -10)))
                piece.scaleBy(x: 0.35 + 0.65 * abs(cos(phase + 10 * t)), y: 1)
                let rect = CGRect(x: -2, y: -3.5, width: 4, height: 7)
                piece.fill(
                    Path(roundedRect: rect, cornerRadius: 1), with: .color(Self.colors[index % Self.colors.count]))
            }
        }
    }
}
