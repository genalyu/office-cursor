import AppKit
import CursorCore
import MacIntegration
@testable import CursorApp

if CommandLine.arguments.dropFirst().first == "--launch-native-worker" {
    NativeSessionLauncher.launchWorker(arguments: Array(CommandLine.arguments.dropFirst(2)))
}
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--show-staged-preview" {
    try StagedPreview.display(directory: URL(fileURLWithPath: CommandLine.arguments[2]))
    exit(0)
}
if CommandLine.arguments.count == 4 && CommandLine.arguments[1] == "--render-slide-thumbnail" {
    SystemSlidePreview.render(input: URL(fileURLWithPath: CommandLine.arguments[2]),
                              output: URL(fileURLWithPath: CommandLine.arguments[3]))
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
    let expected = root.appendingPathComponent(name).resolvingSymlinksInPath()
    wait(editor.displayName + " opens the requested fixture") {
        guard OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) == editor else { return false }
        let current = editor == .word ? (try? WordBridge.currentDocumentURL()) : (try? PowerPointBridge.currentDocumentURL())
        return current?.resolvingSymlinksInPath() == expected
    }
}

func returnToEditor(_ editor: OfficeHost) {
    let app = NSRunningApplication.runningApplications(withBundleIdentifier: editor.bundleIdentifier).first!
    app.activate(options: [.activateIgnoringOtherApps])
    wait(editor.displayName + " returns to foreground") { app.isActive }
}

let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first!
func backgroundOffice() {
    finder.activate(options: [])
    wait("Finder foreground") { finder.isActive }
}

func calls(_ name: String) -> Int {
    (try? Data(contentsOf: root.appendingPathComponent(name)).count) ?? 0
}

openDocument("Public-Follow.docx", in: .word)
backgroundOffice()
application.finishLaunching()
checkHidden()
precondition(!controller.applicationShouldHandleReopen(application, hasVisibleWindows: false))
wait("Word preview prepared behind Finder on launch") { controller.phase == .preview }
precondition(OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) == nil)
precondition(calls("word-requests") == 1, "Expected a single background Word request")
precondition(!application.windows.contains { $0 is WordReviewPanel && $0.isVisible })
returnToEditor(.word)
wait("Prepared Word review appears") { application.windows.contains { $0 is WordReviewPanel && $0.isVisible } }
precondition(calls("word-requests") == 1)
precondition(application.sendAction(NSSelectorFromString("acceptWordInline"), to: controller, from: nil))
wait("Word acceptance") {
    (try? WordBridge.capture(in: root.appendingPathComponent("Public-Follow.docx")))?.body.contains("Reviewed in Word") == true
}

openDocument("Public-Follow.pptx", in: .powerPoint)
backgroundOffice()
wait("PowerPoint preview prepared behind Finder") { controller.phase == .waiting && calls("slide-requests") == 1 }
precondition(OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) == nil)
returnToEditor(.powerPoint)
wait("Previously prepared PowerPoint review appears") { controller.phase == .preview }
precondition(calls("slide-requests") == 1)
precondition(application.sendAction(NSSelectorFromString("accept"), to: controller, from: nil))
wait("PowerPoint acceptance") {
    (try? PowerPointBridge.capture())?.objects.contains { $0.text == "Reviewed" } == true
}
let wordCalls = calls("word-requests")
returnToEditor(.word)
wait("Following Word after using PowerPoint") { calls("word-requests") > wordCalls && controller.phase == .ready }
backgroundOffice()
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
print("Verified quiet launch/reopen, Word → PowerPoint → Word background preparation, foreground acceptance without a second model call, and explicit window opening.")
