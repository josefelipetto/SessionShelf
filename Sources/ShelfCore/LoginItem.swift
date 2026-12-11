import ServiceManagement

package enum LoginItemError: Error { case unconfirmed }

package protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

package extension LoginItemService {
    // The setting belongs to macOS. A user can change it in System Settings
    // while the menu is open, so apply the requested value, not a blind toggle.
    func setOpenAtLogin(_ enabled: Bool) throws -> SMAppService.Status {
        let current = status
        if enabled && (current == .enabled || current == .requiresApproval) { return current }
        if !enabled && (current == .notRegistered || current == .notFound) { return current }
        do {
            if enabled { try register() } else { try unregister() }
        } catch {
            let updated = status
            if enabled && (updated == .requiresApproval || updated == .enabled) { return updated }
            if !enabled && updated == .notRegistered { return updated }
            throw error
        }
        let updated = status
        if enabled && updated != .enabled && updated != .requiresApproval { throw LoginItemError.unconfirmed }
        if !enabled && updated == .enabled { throw LoginItemError.unconfirmed }
        return updated
    }
}
