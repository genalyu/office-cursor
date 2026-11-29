import AppKit
import Carbon
import CursorCore
import MacIntegration
@testable import CursorApp

let document = URL(fileURLWithPath: CommandLine.arguments[1])
let cli = URL(fileURLWithPath: CommandLine.arguments[2])
UserDefaults.standard.setVolatileDomain(["acceptWithTab": true], forName: UserDefaults.argumentDomain)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func wait(_ message: String, until ready: () -> Bool) {
    let deadline = Date().addingTimeInterval(35)
    while !ready() && Date() < deadline {
        if let event = app.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.03),
                                     inMode: .default, dequeue: true) { app.sendEvent(event) }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }
    precondition(ready(), message)
}
wait("Open the disposable Word fixture") {
    (try? WordBridge.currentDocumentURL()) == OfficeDocument(url: document)?.url &&
        OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) == .word
}
let original = try WordBridge.capture(in: document)!
var inline: WordInlineReview!
var reviewed: [String] = []
var writes = 0
let session = WordSession { event in
    switch event {
    case .preview(_, _, let edit, _, _):
        reviewed.append(edit.after)
        inline.configure(content: NSAttributedString(string: edit.after))
    case .phase:
        inline.configure(content: nil)
    case .accepted:
        writes += 1
    default: break
    }
}
final class Actions: NSObject { @objc func unused() {} }
let actions = Actions()
let panel = WordReviewPanel(owner: actions, accept: #selector(Actions.unused), dismiss: #selector(Actions.unused))
inline = WordInlineReview(session: session, panel: panel)
session.start(WordAPIPredictor(executable: cli), document: document, instruction: "")
wait("Display the first nonactivating Tab preview") { panel.isVisible && reviewed == ["Skipped in Word"] }
precondition(panel.confirm.title.contains("Tab") && !panel.isKeyWindow, "Unexpected preview: shortcut=\(panel.confirm.title), keyWindow=\(panel.isKeyWindow), prefersTab=\(AcceptShortcut.prefersTab)")
wait("An ignored preview must advance") { panel.isVisible && reviewed == ["Skipped in Word", "Reviewed in Word"] }
let beforeAccept = try WordBridge.capture(in: document)
precondition(original == beforeAccept && writes == 0)
func hotkey(_ id: UInt32) {
    var event: EventRef?
    precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0,
                             EventAttributes(kEventAttributeNone), &event) == noErr)
    defer { ReleaseEvent(event) }
    var payload = EventHotKeyID(signature: 0x50505443, id: id)
    precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &payload) == noErr)
    _ = SendEventToEventTarget(event, GetApplicationEventTarget())
}
hotkey(1)
precondition(!session.writing && panel.isVisible)
hotkey(2)
precondition(session.writing && !panel.isVisible)
wait("One accepted Word write") { writes == 1 }
let saved = try WordBridge.capture(in: document)!
precondition(saved.body == original.body.replacingOccurrences(of: original.paragraphs[0].text, with: "Reviewed in Word\r"))
precondition(OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) == .word)
hotkey(2)
precondition(!session.writing)
session.stop()
print("Verified foreground Word, skipped preview, continued prediction, registered Tab handler, one native write and release.")
