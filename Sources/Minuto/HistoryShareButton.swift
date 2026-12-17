import SwiftUI

// SwiftUI's ShareLink doesn't expose the picker delegate for adding a local CSV action.
struct HistoryShareButton: NSViewRepresentable {
    let csv: HistoryCSV
    let export: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSButton {
        let name = "Share or export all sessions"
        let image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: name)
        let button = NSButton(
            image: image ?? NSImage(), target: context.coordinator, action: #selector(Coordinator.share))
        button.bezelStyle = .toolbar
        button.setAccessibilityLabel(name)
        // The system picker must be shown on mouse-down.
        button.sendAction(on: .leftMouseDown)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.source = self
        button.isEnabled = context.environment.isEnabled
    }

    @MainActor
    final class Coordinator: NSObject, @MainActor NSSharingServicePickerDelegate {
        var source: HistoryShareButton
        private var picker: NSSharingServicePicker?

        init(_ source: HistoryShareButton) { self.source = source }

        @objc func share(_ button: NSButton) {
            let picker = NSSharingServicePicker(items: [source.csv.itemProvider()])
            self.picker = picker
            picker.delegate = self
            picker.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }

        func sharingServicePicker(
            _ sharingServicePicker: NSSharingServicePicker, sharingServicesForItems items: [Any],
            proposedSharingServices proposedServices: [NSSharingService]
        ) -> [NSSharingService] {
            let icon = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: nil)
            let export = NSSharingService(
                title: "Export as CSV…", image: icon ?? NSImage(), alternateImage: nil, handler: source.export)
            return [export] + proposedServices
        }

        func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?)
        {
            picker = nil
        }
    }
}
