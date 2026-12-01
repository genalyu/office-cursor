import AppKit
import CursorCore
import MacIntegration
@testable import CursorApp

if CommandLine.arguments.dropFirst().first == "--launch-native-worker" {
    NativeSessionLauncher.launchWorker(arguments: Array(CommandLine.arguments.dropFirst(2)))
}
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let controller = Controller(codexExecutable: root.appendingPathComponent("codex"))
application.delegate = controller

func wait(_ description: String, for condition: () -> Bool) {
    let deadline = Date(timeIntervalSinceNow: 45)
    while Date() < deadline && !condition() {
        if let event = application.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.03), inMode: .default, dequeue: true) {
            application.sendEvent(event)
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }
    guard condition() else {
        FileHandle.standardError.write(Data(("Timed out: " + description + " (" + controller.phase.rawValue + ")\n").utf8))
        exit(1)
    }
}

func checkHidden() {
    precondition(application.windows.compactMap { $0 as? SetupWindow }.allSatisfy { !$0.isVisible })
}

func openDocument(_ name: String, in editor: OfficeHost) {
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = ["-b", editor.bundleIdentifier, root.appendingPathComponent(name).path]
    try! open.run()
    open.waitUntilExit()
    precondition(open.terminationStatus == 0)
    wait(editor.displayName) { OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) == editor }
}

application.finishLaunching()
checkHidden()
precondition(!controller.applicationShouldHandleReopen(application, hasVisibleWindows: false))
checkHidden()
openDocument("Public-Follow.docx", in: .word)
wait("Word preview") { controller.phase == .preview }
checkHidden()
openDocument("Public-Follow.pptx", in: .powerPoint)
wait("PowerPoint model call") { FileManager.default.fileExists(atPath: root.appendingPathComponent("slide-request").path) }
checkHidden()
let wordRequests = root.appendingPathComponent("word-requests")
let previousRequests = try Data(contentsOf: wordRequests).count
openDocument("Public-Follow.docx", in: .word)
wait("Word model call after stopping PowerPoint") {
    ((try? Data(contentsOf: wordRequests).count) ?? 0) > previousRequests && controller.phase == .preview
}
checkHidden()
NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate(options: [])
wait("Other apps leave the assistant idle") { controller.phase == .standby }
checkHidden()
let reopen = Process()
reopen.executableURL = URL(fileURLWithPath: "/usr/bin/open")
reopen.arguments = [Bundle.main.bundlePath]
try! reopen.run()
reopen.waitUntilExit()
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.7))
checkHidden()
let opened = application.sendAction(NSSelectorFromString("openSetup"), to: controller, from: nil)
precondition(opened && application.windows.compactMap { $0 as? SetupWindow }.contains { $0.isVisible })
print("Verified quiet launch/reopen, Word → PowerPoint → Word predictions, standby and explicit window opening.")
