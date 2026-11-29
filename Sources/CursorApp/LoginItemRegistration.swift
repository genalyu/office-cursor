import ServiceManagement

/// The system is the source of truth, including changes made in System Settings.
enum LoginItemRegistration {
    static func setEnabled(_ enabled: Bool, service: SMAppService = .mainApp) throws {
        let status = service.status
        let registered = status == .enabled || status == .requiresApproval
        guard registered != enabled else { return }
        if enabled { try service.register() } else { try service.unregister() }
    }
}
