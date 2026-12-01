import AppKit

// AppKit actions and timer callbacks enter on the main thread.
final class ReleaseUpdater: NSObject {
    var onChange: (String?) -> Void = { _ in }
    private var available: GitHubUpdate?
    private var checking = false
    private var interactive = false
    private var installing = false
    private var prepared: PreparedUpdate?
    private var timer: Timer?
    private var build: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }

    func start() {
        guard Bundle.main.bundleIdentifier == GitHubUpdate.identifier else { return }
        check(manual: false)
        timer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check(manual: false) }
        }
    }

    @objc func checkManually() { check(manual: true) }

    private func check(manual: Bool) {
        guard !installing else { return }
        interactive = interactive || manual
        guard !checking else { return }
        checking = true
        Task { @MainActor in
            do {
                available = try await GitHubUpdate.check(after: build)
                onChange(available.map { "更新到第 " + String($0.build) + " 版…" })
                if interactive {
                    if let available { offer(available) }
                    else { inform("已是最新版本", "GitHub 上没有适用于本机且高于第 " + String(build) + " 版的更新。") }
                }
            } catch {
                if interactive { inform("检查更新失败", error.localizedDescription) }
            }
            checking = false
            interactive = false
        }
    }

    func openAvailable() {
        if let available, !installing { offer(available) } else { checkManually() }
    }

    private func offer(_ update: GitHubUpdate) {
        let alert = NSAlert()
        alert.messageText = "更新 Office Cursor"
        alert.informativeText = "当前为第 " + String(build) + " 版。下载第 " + String(update.build) + " 版后，Office Cursor 会在当前写入完成后重新启动。"
        alert.addButton(withTitle: "下载并重启")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        installing = true
        onChange("正在下载并校验…")
        Task { @MainActor in
            do {
                prepared = try await update.download(for: Bundle.main.bundleURL)
                NSApp.terminate(nil)
                // A deferred quit may be refused if the current Office write cannot finish.
            } catch { reset(error) }
        }
    }

    func cancelRestart() {
        guard let prepared else { return }
        try? FileManager.default.removeItem(at: prepared.staged.deletingLastPathComponent())
        reset(UpdateFailure("当前编辑会话仍在使用，请稍后重新更新。"))
    }

    func finishOnQuit() {
        guard let prepared else { return }
        do {
            try prepared.install { try PreparedUpdate.run("/usr/bin/open", ["-n", "-g", $0.path]) }
        } catch {
            inform("更新失败", error.localizedDescription)
            try? PreparedUpdate.run("/usr/bin/open", ["-n", "-g", prepared.installed.path])
        }
    }

    private func reset(_ error: Error) {
        prepared = nil
        installing = false
        onChange(available.map { "更新到第 " + String($0.build) + " 版…" })
        inform("更新未完成", error.localizedDescription)
    }

    private func inform(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
