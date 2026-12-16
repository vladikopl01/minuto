import ServiceManagement
import SwiftUI

struct SettingsView: View {
    static let windowID = "settings"

    @Bindable var timer: TimerModel
    let shortcut: TimerShortcut
    let updates: AppUpdates
    @State private var login = LaunchAtLogin()

    var body: some View {
        TabView {
            Tab("Timer", systemImage: "timer") {
                timerSettings
            }
            Tab("Sessions", systemImage: "clock") {
                SessionSettingsView(settings: $timer.sessions)
            }
            Tab("Appearance", systemImage: "circle.lefthalf.filled") {
                appearanceSettings
            }
            Tab("Updates", systemImage: "arrow.down.circle") {
                UpdatesSettings(updates: updates)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .formStyle(.grouped)
        .frame(minWidth: 520, minHeight: 280)
    }

    private var timerSettings: some View {
        Form {
            Section {
                if login.status == .requiresApproval {
                    LabeledContent {
                        Button("Open Login Items…", action: SMAppService.openSystemSettingsLoginItems)
                    } label: {
                        settingLabel("Launch at login", detail: "Allow Minuto in System Settings.")
                    }
                } else {
                    Toggle(isOn: $login.isEnabled) {
                        settingLabel("Launch at login", detail: login.errorMessage ?? "Open Minuto when you sign in.")
                    }
                }

                LabeledContent {
                    ShortcutRecorder(shortcut: shortcut)
                } label: {
                    settingLabel("Global shortcut", detail: shortcut.hint)
                }
            }

            Section {
                Toggle(isOn: $timer.pausesDuringSleep) {
                    settingLabel("Pause on sleep or lock", detail: "Resume when your Mac is awake and unlocked.")
                }

                Toggle(isOn: notificationPreference) {
                    settingLabel(
                        "Timer notifications",
                        detail: timer.notificationMessage ?? "Show an alert when the timer ends."
                    )
                }
                .disabled(timer.requestingNotificationPermission)
            }
        }
        .toggleStyle(.switch)
        .onAppear { login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login.refresh()
        }
    }

    private var appearanceSettings: some View {
        Form {
            Picker("Color scheme", selection: $timer.appearance) {
                Text("System").tag(AppAppearance.system)
                Text("Light").tag(AppAppearance.light)
                Text("Dark").tag(AppAppearance.dark)
            }
            .pickerStyle(.segmented)

            Picker("Menu bar time format", selection: $timer.menuBarTimeFormat) {
                ForEach(MenuBarTimeFormat.allCases, id: \.self) { format in
                    Text("\(format.title) · \(format.label(for: 8_400))").tag(format)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private var notificationPreference: Binding<Bool> {
        Binding(
            get: { timer.notificationsEnabled },
            set: { enabled in Task { await timer.setNotificationsEnabled(enabled) } }
        )
    }

    private func settingLabel(_ title: LocalizedStringKey, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.body.weight(.medium))
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SessionSettingsView: View {
    @Binding var settings: SessionSettings

    var body: some View {
        Form {
            SavedTimersSection(kind: .focus, settings: $settings)
            SavedTimersSection(kind: .rest, settings: $settings)

            Section {
                Toggle("Daily focus goal", isOn: $settings.goalEnabled)
                if settings.goalEnabled {
                    MinuteSetting(title: "Daily goal", value: $settings.goalMinutes)
                }
            }
        }
        .toggleStyle(.switch)
    }
}

private struct SavedTimersSection: View {
    let kind: SessionKind
    @Binding var settings: SessionSettings
    @State private var newPreset = ""

    private var presets: [Int] { settings[presetsFor: kind] }

    var body: some View {
        Section {
            if !presets.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: SessionSettings.presetLimit)) {
                    ForEach(presets, id: \.self) { minutes in
                        HStack {
                            Text(TimerText.preset(minutes))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer()
                            Button("Remove", systemImage: "xmark.circle.fill") {
                                settings.removePreset(minutes, for: kind)
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Remove \(minutes) minute \(kind.title) timer")
                            .help("Remove \(minutes) minute \(kind.title) timer")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.fill.quaternary, in: .capsule)
                    }
                }
            }
            if presets.count < SessionSettings.presetLimit {
                HStack {
                    TextField("\(kind.title) duration", text: $newPreset, prompt: Text("Minutes"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addPreset)
                    Button("Add", action: addPreset)
                        .disabled(preset == nil)
                }
            }
        } header: {
            HStack {
                Text("\(kind.title) timers")
                Spacer()
                Text("\(presets.count) of \(SessionSettings.presetLimit)")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var preset: Int? {
        guard let minutes = SessionSettings.minutes(from: newPreset), settings.canAddPreset(minutes, for: kind) else {
            return nil
        }
        return minutes
    }

    private func addPreset() {
        guard let preset else { return }
        settings.addPreset(preset, for: kind)
        newPreset = ""
    }
}

private struct MinuteSetting: View {
    let title: LocalizedStringKey
    @Binding var value: Int

    var body: some View {
        LabeledContent(title) {
            TextField(title, value: validValue, format: .number.grouping(.never))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(width: 68)
            Text("min").foregroundStyle(.secondary)
            Stepper(title, value: $value, in: SessionSettings.validMinutes)
                .labelsHidden()
        }
    }

    private var validValue: Binding<Int> {
        Binding(
            get: { value },
            set: { minutes in
                if SessionSettings.validMinutes.contains(minutes) { value = minutes }
            })
    }
}
