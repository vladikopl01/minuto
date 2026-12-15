import ServiceManagement
import Testing
@testable import Minuto

struct LaunchAtLoginTests {
    private final class LoginService: LoginItemService {
        var status = SMAppService.Status.notRegistered
        var denyRemoval = false

        func register() { status = .requiresApproval }
        func unregister() throws {
            if denyRemoval { throw CocoaError(.fileWriteNoPermission) }
            status = .notRegistered
        }
    }

    @Test func launchFollowsApprovalAndChangesInSystemSettings() {
        let service = LoginService()
        var login = LaunchAtLogin(service: service)
        login.isEnabled = true
        #expect(login.status == .requiresApproval)
        #expect(!login.isEnabled)

        service.status = .enabled
        login.refresh()
        #expect(login.isEnabled)
        login.isEnabled = false
        #expect(service.status == .notRegistered)
        #expect(!login.isEnabled)
    }

    @Test func failedRemovalKeepsTheActualStatusAndShowsAnError() {
        let service = LoginService()
        service.status = .enabled
        service.denyRemoval = true
        var login = LaunchAtLogin(service: service)
        login.refresh()
        login.isEnabled = false
        #expect(login.isEnabled)
        #expect(login.errorMessage != nil)
        service.denyRemoval = false
        login.isEnabled = false
        #expect(!login.isEnabled)
        #expect(login.errorMessage == nil)
    }
}
