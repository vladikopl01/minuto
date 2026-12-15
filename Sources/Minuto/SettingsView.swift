import ServiceManagement
import SwiftUI

struct SettingsView: View {
    static let windowID = "settings"

    @Bindable var timer: TimerModel
    let shortcut: TimerShortcut
    @State private var login = LaunchAtLogin()

    var body: some View {
        TabView {
            Tab("Timer", systemImage: "timer") {
                timerSettings
            }
            Tab("Appearance", systemImage: "circle.lefthalf.filled") {
                appearanceSettings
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
