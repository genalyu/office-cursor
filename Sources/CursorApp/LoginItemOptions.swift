import AppKit
import ServiceManagement

final class LoginItemOptions: NSStackView {
    private let toggle = NSSwitch()
    private let settings = NSButton(title: "打开登录项设置…", target: nil, action: nil)
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let queue = DispatchQueue(label: "OfficeCursor.login-item", qos: .userInitiated)
    private var busy = false

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 4
        toggle.target = self
        toggle.action = #selector(change)
        toggle.isEnabled = false
        settings.target = self
        settings.action = #selector(openSettings)
        settings.isHidden = true
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.preferredMaxLayoutWidth = 480
        detail.isHidden = true
        toggle.setAccessibilityLabel("登录 Mac 时启动 Office Cursor")
        let row = WorkspaceLayout.row("登录 Mac 时启动 Office Cursor", toggle)
        addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        addArrangedSubview(detail)
        addArrangedSubview(settings)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func openSettings() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func change() { refresh(desired: toggle.state == .on) }

    func refresh(desired: Bool? = nil) {
        guard !busy else { return }
        busy = true
        toggle.isEnabled = false
        queue.async {
            if let desired {
                // Even a failed request can leave a registration awaiting system approval.
                try? LoginItemRegistration.setEnabled(desired)
            }
            let status = SMAppService.mainApp.status
            let registered = status == .enabled || status == .requiresApproval
            let showError = desired.map { $0 != registered } ?? false
            DispatchQueue.main.async { [weak self] in
                self?.display(status, failed: showError)
            }
        }
    }

    private func display(_ status: SMAppService.Status, failed: Bool) {
        busy = false
        let pending = status == .requiresApproval
        toggle.state = status == .enabled || pending ? .on : .off
        toggle.isEnabled = true
        if pending {
            detail.stringValue = "等待 macOS 允许登录启动。"
        } else if failed {
            detail.stringValue = "macOS 未能确认登录项。可在系统设置中查看或管理 Office Cursor。"
        } else {
            detail.stringValue = ""
        }
        detail.isHidden = detail.stringValue.isEmpty
        settings.isHidden = detail.isHidden
        (window as? SetupWindow)?.resizeForOptions()
    }
}
