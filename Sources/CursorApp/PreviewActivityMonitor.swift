import Foundation
import Darwin

/// Sample the visible PowerPoint window; wake a hidden preview only for session commands.
final class PreviewActivityMonitor {
    private let check: () -> Void
    private var timer: Timer?
    private var commands: DispatchSourceFileSystemObject?
    private let needsCommandPolling: Bool

    init(directory: URL?, check: @escaping () -> Void) {
        self.check = check
        let descriptor = directory.map { open($0.path, O_EVTONLY) } ?? -1
        needsCommandPolling = directory != nil && descriptor < 0
        if descriptor >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
            source.setEventHandler(handler: check)
            source.setCancelHandler { close(descriptor) }
            commands = source
            source.resume()
        }
    }

    func setForeground(_ foreground: Bool) {
        if foreground || needsCommandPolling {
            if timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.check() }
            }
        } else {
            timer?.invalidate()
            timer = nil
        }
        check()
    }

    func recheckCommands() { check() }

    deinit {
        timer?.invalidate()
        commands?.cancel()
    }
}
