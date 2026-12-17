import SwiftUI

struct FocusTimeStepper: View {
    let label: String
    @Binding var value: String
    let minuteShortcuts: Bool
    let adjust: (Int) -> Void
    let start: () -> Void
    @FocusState private var editing: Bool
    @State private var selection: TextSelection?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        VStack(spacing: 0) {
            arrow(1)
            TextField(label, text: $value, selection: $selection, prompt: Text("–"))
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 36, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .frame(height: 44)
                .focused($editing)
                .accessibilityLabel("Focus until, \(label.lowercased())")
                .onSubmit(start)
                .onKeyPress(.upArrow) {
                    step(1)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    step(-1)
                    return .handled
                }
                .onChange(of: editing) { _, editing in
                    if editing {
                        selection = TextSelection(range: value.startIndex..<value.endIndex)
                    } else if value.count == 1, let digit = Int(value) {
                        value = "0\(digit)"
                    }
                }
            arrow(-1)
        }
        .frame(width: 78)
        .background(.fill.quaternary, in: shape)
        .overlay {
            shape.strokeBorder(editing ? Color.accentColor : .primary.opacity(0.10))
                .allowsHitTesting(false)
        }
    }

    private func step(_ delta: Int) {
        adjust(delta)
        if editing { selection = TextSelection(range: value.startIndex..<value.endIndex) }
    }

    private func arrow(_ delta: Int) -> some View {
        let action = delta > 0 ? "Increase" : "Decrease"
        let name = "\(action) \(label.lowercased())"
        return Button {
            step(delta)
        } label: {
            Image(systemName: delta > 0 ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .keyboardShortcut(minuteShortcuts ? KeyboardShortcut(delta > 0 ? "+" : "-") : nil)
        .foregroundStyle(.secondary)
        .accessibilityLabel(name)
        .help(name)
    }
}
