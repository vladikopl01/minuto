import ServiceManagement

protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

struct LaunchAtLogin {
    private let service: any LoginItemService
    private(set) var status = SMAppService.Status.notRegistered
    private(set) var errorMessage: String?

    init(service: any LoginItemService = SMAppService.mainApp) {
        self.service = service
    }

    // macOS owns this preference and can require approval or revoke it outside Minuto.
    mutating func refresh() {
        status = service.status
        errorMessage = nil
    }

    var isEnabled: Bool {
        get { status == .enabled }
        set {
            refresh()
            guard newValue != isEnabled, status != .requiresApproval else { return }
            do {
                if newValue {
                    try service.register()
                } else {
                    try service.unregister()
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            status = service.status
        }
    }
}
