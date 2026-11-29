import Foundation

/// Bound read-only Apple-event calls while leaving native writes uninterrupted.
enum BridgeProcess {
    static let timeoutMessage = "读取 PowerPoint 超时。请确认文稿可以正常操作，并查看 macOS 或 PowerPoint 是否有待处理的弹窗，然后重试。"

    static func isReadOnly(_ arguments: [String]) -> Bool {
        arguments.isEmpty || arguments == ["document"] || (arguments.count == 2 && arguments[0] == "capture")
    }

    private final class Deadline {
        private let lock = NSLock()
        private var expired = false
        func expire() { lock.lock(); expired = true; lock.unlock() }
        var didExpire: Bool { lock.lock(); defer { lock.unlock() }; return expired }
    }

    static func collect(_ process: Process, arguments: [String], readTimeout: TimeInterval = 30, applicationName: String = "PowerPoint") throws -> Data {
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let deadline = Deadline()
        let terminate = DispatchWorkItem {
            guard process.isRunning else { return }
            deadline.expire()
            process.terminate()
        }
        let forceReadExit = DispatchWorkItem {
            // Only read-only scripts reach this timer. A stuck reader must not
            // leave the controller permanently busy after ignoring SIGTERM.
            if process.isRunning {
                deadline.expire()
                kill(process.processIdentifier, SIGKILL)
            }
        }
        if isReadOnly(arguments) {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + readTimeout, execute: terminate)
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + readTimeout + 1, execute: forceReadExit)
        }
        defer { terminate.cancel(); forceReadExit.cancel() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if deadline.didExpire { throw BridgeFailure(timeoutMessage.replacingOccurrences(of: "PowerPoint", with: applicationName)) }
        return data
    }
}
