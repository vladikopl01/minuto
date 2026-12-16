import Sparkle
import SwiftUI

@MainActor
@Observable
final class AppUpdates: NSObject, SPUUpdaterDelegate, @MainActor SPUStandardUserDriverDelegate {
    private let timer: TimerModel
    private var controller: SPUStandardUpdaterController?
    private var pendingInstall: (() -> Void)?
    private(set) var availableVersion: String?

    var updater: SPUUpdater? { controller?.updater }
    var waitingForTimer: Bool { pendingInstall != nil }

    init(timer: TimerModel) {
        self.timer = timer
        super.init()
        // Only release bundles carry a trusted update key. A local build must never replace itself.
        guard Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }

    func updater(
        _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        postponeIfBusy(installHandler)
    }

    func postponeIfBusy(_ install: @escaping () -> Void) -> Bool {
        guard timer.run != nil else { return false }
        pendingInstall = install
        return true
    }

    func installIfIdle() {
        guard timer.run == nil, let install = pendingInstall else { return }
        pendingInstall = nil
        install()
    }

    // A background app has no Dock icon to draw attention to a scheduled update.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if !handleShowingUpdate { availableVersion = update.displayVersionString }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        availableVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
        pendingInstall = nil
    }
}

struct UpdatesSettings: View {
    let updates: AppUpdates
    @State private var canCheck = false
    @State private var automatic = false
    @State private var downloads = false

    var body: some View {
        Form {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            LabeledContent("Minuto", value: "\(version) (\(build))")
            if let updater = updates.updater {
                Section {
                    Toggle(
                        "Check for updates automatically",
                        isOn: Binding(
                            get: { automatic }, set: { updater.automaticallyChecksForUpdates = $0 }
                        ))
                    Toggle(
                        "Download and install automatically",
                        isOn: Binding(
                            get: { automatic && downloads }, set: { updater.automaticallyDownloadsUpdates = $0 }
                        )
                    )
                    .disabled(!automatic)
                } footer: {
                    Text("Minuto waits until your timer ends before restarting.")
                }
                .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) { automatic = $0 }
                .onReceive(updater.publisher(for: \.automaticallyDownloadsUpdates)) { downloads = $0 }

                if updates.waitingForTimer {
                    Label("Update ready when your timer ends", systemImage: "clock")
                } else {
                    Button(updates.availableVersion == nil ? "Check for Updates…" : "Review Update…") {
                        updater.checkForUpdates()
                    }
                    .disabled(!canCheck)
                    .onReceive(updater.publisher(for: \.canCheckForUpdates)) { canCheck = $0 }
                }
            } else if let releases = URL(string: "https://github.com/vladikopl01/minuto/releases") {
                Section {
                    Link("View releases on GitHub", destination: releases)
                } footer: {
                    Text("You’re using a local build. Rebuild Minuto to update it.")
                }
            }
        }
        .toggleStyle(.switch)
    }
}
