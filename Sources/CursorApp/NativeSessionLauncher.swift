import Foundation

private final class BootstrapCancellation {
    private let lock = NSLock()
    private var value = false
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

struct NativeEditInstruction: Encodable {
    let text: String
    let document: String
    let slideID: Int
}

enum NativeSessionLauncher {
    static func environment(codex: URL? = nil, bundleURL: URL = Bundle.main.bundleURL,
                            inherited: [String: String] = ProcessInfo.processInfo.environment,
                            home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String: String] {
        var environment = inherited
        let home = home.path
        // Source builds live under <repository>/dist; Finder does not inherit a venv.
        let projectPython = bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".venv/bin").path
        let paths = [projectPython, codex?.deletingLastPathComponent().path, environment["PATH"], "/opt/homebrew/bin", "/usr/local/bin", home + "/anaconda3/bin", home + "/miniconda3/bin", "/usr/bin"].compactMap { $0 }
        environment["PATH"] = paths.joined(separator: ":")
        environment["PYTHONUNBUFFERED"] = "1"
        environment["PPT_CURSOR_MANAGED_SESSION"] = "1"
        return environment
    }

    static func process(script: URL, document: URL, codex: URL?, references: [(url: URL, name: String)], includePage: Bool, instructionFile: URL? = nil) -> Process {
        let process = Process()
        process.environment = environment(codex: codex)
        // Resolve in a separate native process: no UI blocking, credential reads,
        // or consumption of the API settings waiting on standard input.
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--launch-native-worker", script.path, "session", document.path]
            + (includePage ? ["--include-page"] : [])
            + (instructionFile.map { ["--instruction-file", $0.path] } ?? [])
            + references.flatMap { ["--named-reference", $0.url.path, $0.name] }
        return process
    }

    static func launchWorker(arguments: [String]) -> Never {
        // Keep the bootstrap, probes and eventual worker in one stoppable group.
        _ = setpgid(0, 0)
        let cancellation = BootstrapCancellation()
        // Reap a stuck probe before exiting, including probes ignoring SIGTERM.
        signal(SIGTERM, SIG_IGN)
        let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
        termination.setEventHandler { cancellation.cancel() }
        termination.resume()
        FileHandle.standardOutput.write(Data("PPT_CURSOR_PHASE=检查环境\n".utf8))
        let environment = ProcessInfo.processInfo.environment
        let resolved = EnvironmentDiagnostics.python(environment: environment, probe: { url, environment, timeout in
            EnvironmentDiagnostics.probePython(url, environment: environment, timeout: timeout,
                                               cancelled: { cancellation.isCancelled })
        }, cancelled: { cancellation.isCancelled })
        if cancellation.isCancelled { exit(0) }
        guard let python = resolved.url else {
            let detail = resolved.timedOut ? "Python 环境检查超时。请打开环境检查，修复 Python/Pillow 后重试。"
                : "找不到装有 Pillow 的 Python 3 环境。请打开环境检查，按安装步骤处理后重试。"
            FileHandle.standardError.write(Data((detail + "\n").utf8))
            exit(5)
        }
        if let directory = environment["PPT_CURSOR_CONTROL_DIRECTORY"],
           FileManager.default.fileExists(atPath: URL(fileURLWithPath: directory).appendingPathComponent("stop").path) { exit(0) }
        FileHandle.standardOutput.write(Data("PPT_CURSOR_PHASE=读取\n".utf8))
        // exec preserves stdin (including API settings), arguments and process identity.
        termination.cancel()
        signal(SIGTERM, SIG_DFL)
        let pointers = ([python.path] + EnvironmentDiagnostics.workerArguments(for: python, arguments)).map { strdup($0) } + [nil]
        pointers.withUnsafeBufferPointer { buffer in
            _ = execv(python.path, buffer.baseAddress!)
        }
        for pointer in pointers { free(pointer) }
        FileHandle.standardError.write(Data("Python 无法启动。请打开环境检查后重试。\n".utf8))
        exit(5)
    }

    static func stop(_ process: Process, completion: @escaping (Error?) -> Void = { _ in }) {
        guard process.isRunning else { DispatchQueue.main.async { completion(nil) }; return }
        guard let directory = process.environment?["PPT_CURSOR_CONTROL_DIRECTORY"] else {
            let error = NSError(domain: "OfficeCursor.Shutdown", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "缺少会话控制目录，无法安全结束。请等待本次操作完成后重试。"])
            DispatchQueue.main.async { completion(error) }; return
        }
        let root = URL(fileURLWithPath: directory)
        do { try Data().write(to: root.appendingPathComponent("stop"), options: .atomic) }
        catch { DispatchQueue.main.async { completion(error) }; return }
        DispatchQueue.global(qos: .userInitiated).async {
            // The worker holds this lock across preview writeback AND its checkpoint.
            // Wait off the UI thread; never time out by killing a possibly active write.
            let descriptor = open(root.appendingPathComponent("preview.lock").path, O_CREAT | O_RDWR, 0o600)
            guard descriptor >= 0 else {
                let error = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                DispatchQueue.main.async { completion(error) }; return
            }
            defer { close(descriptor) }
            while flock(descriptor, LOCK_EX) != 0 {
                if errno == EINTR { continue }
                let error = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                DispatchQueue.main.async { completion(error) }; return
            }
            if process.isRunning {
                let pid = process.processIdentifier
                if getpgid(pid) == pid { kill(-pid, SIGTERM) }
                else { process.terminate() }
            }
            DispatchQueue.main.async { completion(nil) }
        }
    }
}
