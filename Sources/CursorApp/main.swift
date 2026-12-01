import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CursorCore
import MacIntegration

final class Controller: NSObject, NSApplicationDelegate {
    private let codexExecutable: URL?
    init(codexExecutable: URL? = CodexInstallation.executable()) {
        self.codexExecutable = codexExecutable
        super.init()
    }

    private let commandMenu = NSMenu()
    private let updater = ReleaseUpdater()
    private let activity = EditingActivity()
    private let overview = PopoverState()
    private let sessionPopover = NSPopover()
    private var detailText = ""
    private let startup = StartupPreferences()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let status = NSMenuItem(title: "打开要编辑的 PowerPoint 文稿", action: nil, keyEquivalent: "")
    private let toggle = NSMenuItem(title: "开始预测", action: #selector(toggleMonitoring), keyEquivalent: "")
    private lazy var setup = SetupWindow(owner: self, includePageChanged: #selector(refreshNativeSettings), chooseImages: #selector(chooseImages), modelSettings: #selector(chooseModel), toggleTab: #selector(toggleTab), prefersTab: useTab, toggleSession: #selector(toggleMonitoring), retry: #selector(retryPrediction), returnToEditor: #selector(returnToPowerPoint), accept: #selector(accept), dismiss: #selector(dismiss), submitInstruction: #selector(submitInstruction), environmentCheck: #selector(openEnvironment), checkUpdates: #selector(checkUpdates))
    private lazy var environmentWindow = EnvironmentWindow(modelState: { [weak self] in
        if self?.api != nil { return .unlockedAPI }
        if ModelSettings.hasSavedConnection { return .savedAPI }
        return self?.codexExecutable != nil ? .cli : .missing
    }, configureModel: { [weak self] in self?.chooseModel() })
    @objc private func checkUpdates() { updater.checkManually() }
    @objc private func openEnvironment() { environmentWindow.show(for: host) }
    private var host: OfficeHost = .powerPoint
    private var wordDocument: URL?
    private var wordBinding: UUID?
    private lazy var wordInline: WordInlineReview = {
        let panel = WordReviewPanel(owner: self, accept: #selector(acceptWordInline), dismiss: #selector(dismiss))
        return WordInlineReview(session: wordSession, panel: panel)
    }()
    @objc private func acceptWordInline() { wordInline.acceptVisible() }
    private lazy var wordSession: WordSession = WordSession { [weak self] event in
        guard let self, self.host == .word else { return }
        switch event {
        case .phase(let phase, let detail):
            self.wordInline.configure(content: nil)
            self.setPhase(phase)
            self.message(detail)
        case .preview(_, let paragraph, let edit, let summary, let picture):
            self.recordActivity(.word, accepted: false)
            self.setPhase(.preview)
            self.message("在 Word 左下角核对建议，或在此采纳。")
            let content = self.setup.showWordPreview(edit, paragraph: paragraph, summary: summary, picture: picture)
            self.wordInline.configure(content: content, image: picture?.image, sourceURL: picture?.metadata.sourceURL)
        case .documentChanged(let detail):
            self.wordInline.configure(content: nil)
            self.wordDocument = nil
            self.setPhase(.document)
            self.message(detail)
            self.scheduleForegroundCheck(after: 1)
        case .accepted(let instruction):
            self.recordActivity(.word, accepted: true)
            self.setup.clearInstruction(ifMatching: instruction)
        case .finishedWrite:
            if self.terminationPending { NSApp.reply(toApplicationShouldTerminate: true) }
            else { self.scheduleForegroundCheck() }
        }
        self.updateSessionControls()
    }

    private var observedEditor: OfficeHost?
    private var editorsWithoutDocument = Set<OfficeHost>()

    private func predictionEditor() -> OfficeHost? {
        if let front = OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) { return front }
        let officeApps = NSWorkspace.shared.runningApplications.filter { OfficeHost(bundleIdentifier: $0.bundleIdentifier) != nil }
        let candidates = officeApps.filter { app in
            guard let editor = OfficeHost(bundleIdentifier: app.bundleIdentifier) else { return false }
            return !editorsWithoutDocument.contains(editor)
        }
        let running = candidates.isEmpty ? officeApps : candidates
        if let observedEditor, running.contains(where: { OfficeHost(bundleIdentifier: $0.bundleIdentifier) == observedEditor }) {
            return observedEditor
        }
        // On a quiet launch use the foremost Office window behind the user's current app.
        guard running.count > 1 else { return OfficeHost(bundleIdentifier: running.first?.bundleIdentifier) }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows where window[kCGWindowLayer as String] as? Int == 0 {
            if let pid = window[kCGWindowOwnerPID as String] as? pid_t,
               let app = running.first(where: { $0.processIdentifier == pid }) {
                return OfficeHost(bundleIdentifier: app.bundleIdentifier)
            }
        }
        return OfficeHost(bundleIdentifier: running.first?.bundleIdentifier)
    }
    private func waitForOfficeDocument(in editor: OfficeHost) {
        guard startup.followsOffice else { return }
        if OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) == nil {
            let running = Set(NSWorkspace.shared.runningApplications.compactMap { OfficeHost(bundleIdentifier: $0.bundleIdentifier) })
            editorsWithoutDocument.insert(editor)
            if running.isSubset(of: editorsWithoutDocument) { editorsWithoutDocument.removeAll() }
        }
        scheduleForegroundCheck(after: predictionEditor() == editor ? 2 : 0)
    }

    private var foregroundCheck: DispatchWorkItem?
    private var badgePhase: Phase?

    private func scheduleForegroundCheck(after delay: TimeInterval = 0.18) {
        foregroundCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.followForeground() }
        foregroundCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func followForeground() {
        guard !terminationPending, !connectingModel, modelLookup == nil else { return }
        let editor = predictionEditor()
        observedEditor = editor
        setup.displayHost(editor?.displayName ?? "等待 Office")
        if host != editor || !startup.followsOffice {
            wordBinding = nil
            documentLookup = nil
            awaitingDocument = false
            if wordSession.active {
                wordSession.stop()
                if wordSession.writing { return }
            }
            if monitoring { monitoring = false; invalidate() }
            if nativeProcess != nil {
                if !stoppingNativeSession { stopNativeSession() }
                afterNativeStop = { [weak self] in self?.followForeground() }
                return
            }
            if host != editor {
                wordDocument = nil
                imageImport?.cancel()
                imageImport = nil
                images.removeAll()
            }
        }
        if let editor, host != editor {
            host = editor
            setup.setWordMode(editor == .word)
        }
        guard !stoppingNativeSession else { return }
        defer { updateSessionControls() }
        guard startup.followsOffice else { setPhase(.paused); return }
        guard let editor else { setPhase(.standby); return }
        if needsModelUnlock { setPhase(.locked); return }
        guard api != nil || codexExecutable != nil else {
            setPhase(.environment)
            message("请从设置配置模型连接。")
            return
        }
        switch editor {
        case .word:
            guard !wordSession.active, !wordSession.writing, wordBinding == nil else { return }
            bindWordDocument(startOnSelection: true)
        case .powerPoint:
            guard nativeProcess == nil, !monitoring, documentLookup == nil else { return }
            followsActiveDocument = true
            awaitingDocument = true
            checkForDocument()
        }
    }

    private func bindWordDocument(startOnSelection: Bool = false) {
        guard wordBinding == nil, !wordSession.writing, !needsModelUnlock, !connectingModel,
              modelLookup == nil, !terminationPending else { return }
        wordSession.stop()
        let token = UUID()
        wordBinding = token
        wordDocument = nil
        updateSessionControls()
        setPhase(.read)
        message("正在确认 Word 文稿名称…")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try WordBridge.currentDocumentURL() }
            DispatchQueue.main.async {
                guard self.host == .word, self.wordBinding == token else { return }
                self.wordBinding = nil
                switch result {
                case .success(let url?):
                    self.wordDocument = url
                    self.setPhase(.ready)
                    self.message("已定位文稿，将根据光标所在页生成建议。")
                    if startOnSelection, self.predictionEditor() == .word, self.startup.followsOffice { self.generateWord("") }
                case .success(nil):
                    self.setPhase(.document)
                    self.message("等待 Word 打开本地 DOCX。")
                    self.waitForOfficeDocument(in: .word)
                case .failure(let error):
                    self.setPhase(.readFailed)
                    self.message(error.localizedDescription)
                }
                self.updateSessionControls()
            }
        }
    }

    private func generateWord(_ instruction: String) {
        guard !wordSession.writing, !connectingModel, modelLookup == nil else { return }
        guard let wordDocument else { bindWordDocument(); return }
        setup.didSubmit(instruction)
        awaitingDocument = false
        let predictor: WordAPIPredictor
        if let api { predictor = WordAPIPredictor(settings: api) }
        else if !ModelSettings.hasSavedConnection, let cli = codexExecutable {
            predictor = WordAPIPredictor(executable: cli)
        } else { setPhase(.error); message("请在模型连接中配置或解锁现有连接。"); return }
        wordSession.start(predictor, document: wordDocument, instruction: instruction)
    }

    private var documentLookup: UUID?
    private var awaitingDocument = false
    private var followsActiveDocument = true
    private var checkingDocument = false
    private var nextDocumentCheck = Date.distantPast
    private var nativeDocument: URL?
    private var documentFollow = DocumentFollowPolicy()
    private var hasNativePreview = false
    private var nativeProcess: Process?
    private var stoppingNativeSession = false
    private var afterNativeStop: (() -> Void)?
    private var terminationPending = false
    private var nativeDirectory: URL?
    private var frame: NSRect?
    private var calibratedWindow: PowerPointWindow?
    private var overlay: NSPanel?
    private var suggestionPanel: SuggestionPanel?
    private var api: APISettings?
    private var needsModelUnlock: Bool { modelLookup == nil && api == nil && ModelSettings.hasSavedConnection }
    private var modelLookup: UUID?
    private var connectingModel = false
    private var images: [ReferenceImage] = []
    private var predictWithImportedImages = false
    private var imageImport: Task<Void, Never>?
    private var history = EditHistory()
    private var monitoring = false
    private var reading = false
    private var inference: PredictionRun?
    private var applying = false
    private var inFlightContext: EditContext?
    private var hiddenSuggestion: (SlideSnapshot, Prediction)?
    private let retryItem = NSMenuItem(title: "重试上次预测", action: #selector(retryPrediction), keyEquivalent: "")
    private var failedContext: EditContext? {
        didSet { retryItem.isHidden = failedContext == nil && nativeProcess == nil }
    }
    private var waiting: EditContext?
    private var pending: (SlideSnapshot, Prediction)?
    private var generation = 0
    private lazy var shortcut = AcceptShortcut { [weak self] in self?.accept() }
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var launchObserver: NSObjectProtocol?
    private var terminationObserver: NSObjectProtocol?
    private var dragMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        WorkspaceTheme.apply(WorkspaceTheme.selection)
        let mainMenu = NSMenu()
        let applicationMenu = NSMenu(title: "Office Cursor")
        applicationMenu.addItem(withTitle: "打开快速面板", action: #selector(openQuickPanel), keyEquivalent: "").target = self
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: "退出 Office Cursor", action: #selector(quit), keyEquivalent: "q").target = self
        mainMenu.addItem(withTitle: "Office Cursor", action: nil, keyEquivalent: "").submenu = applicationMenu
        let editMenu = NSMenu(title: "编辑")
        for (title, selector, key) in [("撤销", "undo:", "z"), ("重做", "redo:", "Z"),
                                       ("剪切", "cut:", "x"), ("复制", "copy:", "c"),
                                       ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        mainMenu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = editMenu
        NSApp.mainMenu = mainMenu
        item.button?.toolTip = "Office Cursor"
        let menu = commandMenu
        menu.addItem(status)
        menu.addItem(.separator())
        for (title, action) in [("采纳当前建议", #selector(accept)),
                                ("忽略当前建议", #selector(dismiss)), ("选择本次编辑的图片素材…", #selector(chooseImages)),
                                ("清空图片素材", #selector(clearImages)), ("模型连接…", #selector(chooseModel)), ("环境检查…", #selector(openEnvironment)), ("退出 Office Cursor", #selector(quit))] {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
        }
        retryItem.target = self
        retryItem.isHidden = true
        menu.addItem(retryItem)
        menu.addItem(tabOption)
        tabOption.target = self
        tabOption.state = useTab ? .on : .off
        toggle.target = self
        menu.insertItem(toggle, at: 3)
        let settings = menu.insertItem(withTitle: "打开主窗口…", action: #selector(openSetup), keyEquivalent: "", at: 1)
        settings.target = self
        item.button?.target = self
        item.button?.action = #selector(openStatusItem(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updater.onChange = { [weak self] title in self?.overview.updateTitle = title }
        updater.start()
        sessionPopover.behavior = .transient
        setPhase(.startup)
        restoreModelConnection()
        updateTimer()
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                     object: nil, queue: .main) { [weak self] event in
            guard let self else { return }
            if let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               let editor = OfficeHost(bundleIdentifier: app.bundleIdentifier) {
                self.observedEditor = editor
                self.editorsWithoutDocument.removeAll()
            }
            if let directory = self.nativeDirectory { self.updateWorkerFocus(in: directory) }
            if self.host == .word { self.wordInline.focusChanged() }
            self.scheduleForegroundCheck()
            self.updateTimer()
        }
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                                                            object: nil, queue: .main) { [weak self] event in
            guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  OfficeHost(bundleIdentifier: app.bundleIdentifier) != nil else { return }
            self?.scheduleForegroundCheck()
        }
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                                                object: nil, queue: .main) { [weak self] event in
            guard let self, let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let editor = OfficeHost(bundleIdentifier: app.bundleIdentifier) else { return }
            if editor == .word {
                self.wordBinding = nil
                self.wordDocument = nil
            }
            self.scheduleForegroundCheck()
        }
    }

    @objc private func openQuickPanel() {
        if let button = item.button { openStatusItem(button) }
    }

    @objc private func openStatusItem(_ button: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            sessionPopover.performClose(nil)
            commandMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
            return
        }
        if sessionPopover.isShown { sessionPopover.performClose(nil); return }
        updateOverview()
        overview.days = activity.days
        let view = SessionPopover(state: overview) { [weak self] action in self?.performPopover(action) }
        let controller = NSHostingController(rootView: view)
        sessionPopover.contentViewController = controller
        sessionPopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func performPopover(_ action: PopoverAction) {
        sessionPopover.performClose(nil)
        switch action {
        case .update: updater.openAvailable()
        case .session:
            toggleMonitoring()
        case .general, .workspace:
            openSetup()
            setup.showPage(action == .general ? .general : .editor)
        case .quit: quit()
        }
    }

    private func recordActivity(_ host: OfficeHost, accepted: Bool) {
        activity.record(host, accepted: accepted)
        if sessionPopover.isShown { overview.days = activity.days }
    }

    private var modelLabel: String {
        api?.model ?? (ModelSettings.hasSavedConnection ? UserDefaults.standard.string(forKey: "modelName") ?? "API" : "Codex CLI")
    }

    private func updateOverview() {
        let document = observedEditor == host ? (host == .word ? wordDocument : nativeDocument) : nil
        let value = SessionOverview(editor: observedEditor?.displayName ?? "待命", model: modelLabel,
                                    document: document?.lastPathComponent ?? "",
                                    phase: phase.title(elapsed: Date().timeIntervalSince(phaseStarted)),
                                    detail: detailText, primary: toggle.title, enabled: toggle.isEnabled)
        if overview.overview != value { overview.overview = value }
    }

    private func restoreModelConnection() {
        let request = UUID()
        modelLookup = request
        DispatchQueue.global(qos: .userInitiated).async {
            let restored = ModelSettings.restore()
            DispatchQueue.main.async {
                guard self.modelLookup == request else { return }
                self.modelLookup = nil
                self.api = restored
                self.setPhase(self.needsModelUnlock ? .locked : .standby)
                self.updateSessionControls()
                self.followForeground()
            }
        }
    }

    private func checkForDocument(userRequested: Bool = false) {
        guard host == .powerPoint, awaitingDocument, documentLookup == nil, nativeProcess == nil,
              (startup.followsOffice && predictionEditor() == .powerPoint) || userRequested else { return }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.Powerpoint").isEmpty {
            openNativeSession(userRequested: userRequested)
        } else {
            message("请在 PowerPoint 中打开本地 PPTX")
        }
    }

    @objc private func refreshNativeSettings() {
        guard let document = nativeDocument, nativeProcess != nil else { return }
        stopNativeSession()
        startNativeSession(document)
    }

    private func openNativeSession(userRequested: Bool) {
        guard nativeProcess == nil else { message("开放式预测已启动，可从菜单停止"); return }
        guard documentLookup == nil else { return }
        let request = UUID()
        documentLookup = request
        setPhase(.read)
        message("正在读取 PowerPoint 当前文稿…")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard self.documentLookup == request else { return }
            self.message("正在读取当前文稿。如果 macOS 提示 Office Cursor 请求控制 PowerPoint，请处理授权弹窗。")
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try PowerPointBridge.currentDocumentURL() }
            DispatchQueue.main.async {
                guard self.documentLookup == request else { return }
                self.documentLookup = nil
                guard (self.startup.followsOffice && self.predictionEditor() == .powerPoint) || (userRequested && NSApp.isActive) else {
                    self.setPhase(.document)
                    self.scheduleForegroundCheck()
                    return
                }
                switch result {
                case .success(let document?):
                    self.startNativeSession(document)
                case .success(nil):
                    self.setPhase(.document)
                    self.message("请打开或保存本地 PPTX")
                    self.waitForOfficeDocument(in: .powerPoint)
                case .failure(let error):
                    self.awaitingDocument = false
                    self.setPhase(.readFailed)
                    self.updateSessionControls()
                    self.message(error.localizedDescription)
                }
            }
        }
    }

    private func updateWorkerFocus(in directory: URL) {
        let marker = directory.appendingPathComponent("powerpoint-background")
        // The native reader still checks focus if it changes after this notification.
        if frontmost {
            if FileManager.default.fileExists(atPath: marker.path) { try? FileManager.default.removeItem(at: marker) }
        } else if !FileManager.default.fileExists(atPath: marker.path) {
            FileManager.default.createFile(atPath: marker.path, contents: Data())
        }
    }

    private func startNativeSession(_ document: URL, instruction: NativeEditInstruction? = nil) {
        guard !connectingModel else { return }
        if stoppingNativeSession {
            afterNativeStop = { [weak self] in self?.startNativeSession(document, instruction: instruction) }
            return
        }
        guard nativeProcess == nil else { return }
        defer { updateSessionControls() }
        setPhase(.read)
        awaitingDocument = false
        guard api != nil || !ModelSettings.hasSavedConnection else {
            setPhase(.locked)
            message(Phase.locked.explanation)
            return
        }
        guard let script = Bundle.main.url(forResource: "stage-drawing", withExtension: "py") else {
            setPhase(.environment)
            message("应用组件不完整，请运行环境检查，或重新下载打包的预览版")
            return
        }
        // Prediction reads the PowerPoint document. Only the canvas overlay needs screen access.
        let session = FileManager.default.temporaryDirectory.appendingPathComponent("PPT-Cursor-" + UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: session, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let references = try images.enumerated().map { index, image in
                let folder = session.appendingPathComponent(String(index))
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                let stem = URL(fileURLWithPath: image.name).deletingPathExtension().lastPathComponent
                let url = folder.appendingPathComponent(stem + ".png")
                try image.png.write(to: url)
                return (url, image.name)
            }
            var instructionFile: URL?
            if let instruction {
                let file = session.appendingPathComponent("instruction.json")
                let data = try JSONEncoder().encode(instruction)
                guard FileManager.default.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                instructionFile = file
            }
            let process = NativeSessionLauncher.process(script: script, document: document, codex: codexExecutable, references: references, includePage: setup.includePage.state == .on, instructionFile: instructionFile)
            if let api {
                let settings = try JSONEncoder().encode(api)
                guard settings.count <= 4096 else { message("模型名称或密钥过长"); try? FileManager.default.removeItem(at: session); return }
                let input = Pipe()
                try input.fileHandleForWriting.write(contentsOf: settings)
                try input.fileHandleForWriting.close()
                process.standardInput = input
                process.arguments?.append("--api-stdin")
            }
            process.environment?["TMPDIR"] = session.path
            process.environment?["PPT_CURSOR_CONTROL_DIRECTORY"] = session.path
            let output = Pipe()
            process.standardOutput = output
            process.standardError = output
            updateWorkerFocus(in: session)
            try process.run()
            if monitoring { monitoring = false; invalidate() }
            nativeDocument = document
            nativeProcess = process
            nativeDirectory = session
            updateSessionControls()
            DispatchQueue.global(qos: .utility).async {
                var pending = Data()
                var lastLine = ""
                func report(_ data: Data) {
                    let line = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !line.isEmpty else { return }
                    lastLine = String(line.prefix(240))
                    let status = lastLine
                    DispatchQueue.main.async {
                        guard self.nativeProcess === process else { return }
                        if status == "PPT_CURSOR_ACCEPTED" {
                            self.recordActivity(.powerPoint, accepted: true)
                            return
                        }
                        if status.hasPrefix("已采纳，") {
                            if let instruction { self.setup.clearInstruction(ifMatching: instruction.text) }
                        }
                        guard !self.stoppingNativeSession else { return }
                        if status.hasPrefix("PPT_CURSOR_PREVIEW=") {
                            let directory = URL(fileURLWithPath: String(status.dropFirst("PPT_CURSOR_PREVIEW=".count))).resolvingSymlinksInPath()
                            guard directory.path.hasPrefix(session.resolvingSymlinksInPath().path + "/"),
                                  let image = NSImage(contentsOf: directory.appendingPathComponent("after.png")) else { return }
                            let summary = (try? String(contentsOf: directory.appendingPathComponent("summary.txt"), encoding: .utf8)) ?? "当前建议"
                            let diagram = FileManager.default.fileExists(atPath: directory.appendingPathComponent("geometry-preview").path)
                            let infoData = try? Data(contentsOf: directory.appendingPathComponent("preview-info.json"))
                            let info = infoData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Bool] }
                            self.recordActivity(.powerPoint, accepted: false)
                            self.hasNativePreview = true
                            self.setup.showPreview(image: image, summary: (diagram ? "位置/尺寸示意 · " : "") + summary,
                                                   direct: info?["direct"] ?? false, source: self.previewSource(in: directory))
                            return
                        }
                        if status.hasPrefix("PPT_CURSOR_PHASE="),
                           let next = Phase(event: String(status.dropFirst("PPT_CURSOR_PHASE=".count))) {
                            self.setPhase(next)
                            return
                        }
                        if !status.hasPrefix("preview: ") { self.message(status) }

                    }
                }
                let reader = output.fileHandleForReading
                while true {
                    let chunk = reader.availableData
                    if chunk.isEmpty { break }
                    pending.append(chunk)
                    while let newline = pending.firstIndex(of: 10) {
                        report(Data(pending[..<newline]))
                        pending.removeSubrange(...newline)
                    }
                    if pending.count > 8192 { pending = Data(pending.suffix(8192)) }
                }
                report(pending)
                process.waitUntilExit()
                let finalStatus = process.terminationStatus == 0 ? "开放式预测已结束" :
                    "开放式预测已退出（" + String(process.terminationStatus) + "）" + lastLine
                try? FileManager.default.removeItem(at: session)
                DispatchQueue.main.async {
                    guard self.nativeProcess === process else { return }
                    self.nativeProcess = nil
                    self.nativeDirectory = nil
                    self.nativeDocument = nil
                    let stopped = self.stoppingNativeSession
                    self.stoppingNativeSession = false
                    self.updateSessionControls()
                    if self.terminationPending {
                        NSApp.reply(toApplicationShouldTerminate: true)
                        return
                    }
                    if stopped {
                        if self.phase == .stopping { self.setPhase(.paused); self.message("开放式预测已停止") }
                        let next = self.afterNativeStop
                        self.afterNativeStop = nil
                        next?()
                        return
                    }
                    self.setPhase(SessionPhase.workerExit(process.terminationStatus, detail: lastLine))
                    self.message(finalStatus)
                }
            }
            if instruction != nil && NSApp.isActive { returnToPowerPoint() }
            message("正在为“" + document.lastPathComponent + "”启动开放式预测…")
        } catch {
            try? FileManager.default.removeItem(at: session)
            setPhase(.error)
            message(error.localizedDescription)
            return
        }
    }

    @objc private func stopNativeSession() {
        afterNativeStop = nil
        documentFollow.invalidate()
        awaitingDocument = false
        documentLookup = nil
        guard !stoppingNativeSession else { return }
        guard let process = nativeProcess else {
            nativeDocument = nil
            setPhase(.paused)
            updateSessionControls()
            message("已暂停，点击开始预测即可继续")
            return
        }
        stoppingNativeSession = true
        setPhase(.stopping)
        message("正在结束会话；本次写入和恢复缓存完成后停止。")
        updateSessionControls()
        NativeSessionLauncher.stop(process) { [weak self] error in
            guard let self, self.nativeProcess === process, let error else { return }
            self.stoppingNativeSession = false
            self.afterNativeStop = nil
            self.setPhase(.failed)
            self.message("未能安全结束会话，请等待本次操作完成后重试。" + error.localizedDescription)
            self.updateSessionControls()
            if self.terminationPending {
                self.terminationPending = false
                NSApp.reply(toApplicationShouldTerminate: false)
                self.updater.cancelRestart()
            }
        }
        // Keep process ownership and its private directory until the output reader
        // observes actual exit. Replacements are queued rather than overlapped.
    }

    private func updateSessionControls() {
        defer { if sessionPopover.isShown { updateOverview() } }
        let active = startup.followsOffice
        let locked = needsModelUnlock
        toggle.title = locked ? "解锁模型连接" : (active ? "暂停自动预测" : "恢复自动预测")
        setup.setRunning(followsOffice: active, sessionActive: wordSession.active || nativeProcess != nil || monitoring, canRetry: (host == .word && wordDocument != nil) || nativeProcess != nil || failedContext != nil, model: modelLabel, document: host == .word ? wordDocument?.lastPathComponent : nativeDocument?.lastPathComponent, needsUnlock: locked)
        setup.setConnecting(connectingModel)
        setup.setStopping(stoppingNativeSession)
        toggle.isEnabled = !stoppingNativeSession && !connectingModel && modelLookup == nil
        retryItem.isEnabled = !stoppingNativeSession
        retryItem.isHidden = nativeProcess == nil && failedContext == nil
        retryItem.title = nativeProcess != nil ? "重新预测当前页" : "重试上次预测"
    }

    private func sendSessionCommand(_ command: String) {
        guard let directory = nativeDirectory else { return }
        do { try Data().write(to: directory.appendingPathComponent(command), options: .atomic) }
        catch { message("操作未发送：" + error.localizedDescription) }
    }

    @objc private func submitInstruction() {
        guard !stoppingNativeSession else { message("正在结束上一次操作，完成后可提交新要求。"); return }
        guard !connectingModel, modelLookup == nil else { message("请先完成模型连接"); return }
        guard phase != .apply, !applying else { message("请等当前修改写入完成后再提交要求"); return }
        let text = setup.requestedInstruction
        guard !text.isEmpty, text.unicodeScalars.count <= 2000 else {
            message("请输入 1–2000 字的本次修改要求"); return
        }
        guard api != nil || !ModelSettings.hasSavedConnection else {
            setPhase(.locked); message(Phase.locked.explanation); return
        }
        if host == .word { generateWord(text); return }
        setup.didSubmit(text)
        stopNativeSession()
        if monitoring { monitoring = false; invalidate() }
        let request = UUID()
        documentLookup = request
        setPhase(.read)
        message("正在将要求绑定到当前文稿和页面…")
        updateSessionControls()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () throws -> (URL, NativeEditInstruction) in
                guard let snapshot = try PowerPointBridge.capture(),
                      let document = try PowerPointBridge.currentDocumentURL() else {
                    throw NSError(domain: "OfficeCursor.Instruction", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "请先在 PowerPoint 中打开并保存本地 PPTX。"])
                }
                return (document, NativeEditInstruction(text: text, document: snapshot.document, slideID: snapshot.slideID))
            }
            DispatchQueue.main.async {
                guard self.documentLookup == request else { return }
                self.documentLookup = nil
                switch result {
                case .success(let (document, instruction)):
                    self.followsActiveDocument = true
                    self.startNativeSession(document, instruction: instruction)
                case .failure(let error):
                    self.setPhase(.readFailed)
                    self.message(error.localizedDescription)
                }
                self.updateSessionControls()
            }
        }
    }

    @objc private func returnToPowerPoint() {
        if host == .word {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: host.bundleIdentifier).first { setup.orderOut(nil); app.activate(options: []) }
            else { message("请先打开 Word 文稿。") }; return
        }
        guard let powerpoint = NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.Powerpoint").first else {
            message("请先在 PowerPoint 中打开本地 PPTX")
            return
        }
        setup.orderOut(nil)
        powerpoint.activate(options: [.activateIgnoringOtherApps])
    }

    @objc private func openSetup() {
        updateSessionControls()
        let prefix = phase.rawValue + " · "
        setup.update(status.title.hasPrefix(prefix) ? String(status.title.dropFirst(prefix.count)) : phase.explanation)
        NSApp.activate(ignoringOtherApps: true)
        setup.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if nativeProcess != nil {
            terminationPending = true
            stopNativeSession()
            return .terminateLater
        }
        if host == .word && wordSession.writing { terminationPending = true; wordSession.stop(); return .terminateLater }
        if applying { terminationPending = true; return .terminateLater }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        if wordSession.active { wordSession.stop() }
        inference?.cancel()
        updater.finishOnQuit()
    }

    private var frontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() == "com.microsoft.powerpoint"
    }
    private typealias Phase = SessionPhase
    private(set) var phase: SessionPhase = .paused
    private var phaseStarted = Date()

    private func previewSource(in directory: URL) -> URL? {
        struct Source: Decodable { let sourceURL: URL }
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("asset-source.json")) else { return nil }
        return (try? JSONDecoder().decode(Source.self, from: data))?.sourceURL
    }

    private func refreshStatusTitle() {
        if badgePhase != phase {
            let image = NSImage(systemSymbolName: phase.symbol, accessibilityDescription: phase.rawValue)
                ?? NSImage(systemSymbolName: "circle", accessibilityDescription: phase.rawValue)
            image?.isTemplate = true
            item.button?.image = image
            item.button?.title = ""
            item.button?.imagePosition = .imageOnly
            item.button?.setAccessibilityLabel("Office Cursor · " + phase.rawValue)
            badgePhase = phase
        }
        setup.updatePhase(phase.title(elapsed: Date().timeIntervalSince(phaseStarted)))
        if sessionPopover.isShown { updateOverview() }
    }

    private func setPhase(_ next: Phase) {
        defer { updateTimer() }
        guard next != phase else { refreshStatusTitle(); return }
        phase = next
        phaseStarted = Date()
        if ![.preview, .waiting, .apply].contains(next) { setup.clearPreview(); hasNativePreview = false }
        if next == .apply { documentFollow.invalidate() }
        setup.setApplying(next == .apply)
        if let directory = nativeDirectory {
            let record = ["phase": next.rawValue, "time": ISO8601DateFormatter().string(from: Date())]
            if let data = try? JSONSerialization.data(withJSONObject: record) {
                let url = directory.appendingPathComponent("session-events.jsonl")
                if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
                if let handle = try? FileHandle(forWritingTo: url) {
                    defer { try? handle.close() }
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: data + Data([10]))
                }
            }
        }
        refreshStatusTitle()
        status.title = next.rawValue
        detailText = next.explanation
        setup.update(next.explanation)
        if sessionPopover.isShown { updateOverview() }
        item.button?.toolTip = next.rawValue
    }

    private func message(_ value: String) {
        detailText = value
        if sessionPopover.isShown { updateOverview() }
        status.title = phase.rawValue + " · " + value
        item.button?.toolTip = status.title
        setup.update(value)
        if CommandLine.arguments.contains("--verbose") {
            FileHandle.standardError.write(Data((value + "\n").utf8))
        }
    }
    private func invalidate() {
        if nativeProcess == nil && !connectingModel { setPhase(monitoring ? .read : .paused) }
        generation += 1
        inference?.cancel()
        inference = nil
        pending = nil
        failedContext = nil
        hiddenSuggestion = nil
        inFlightContext = nil
        waiting = nil
        if let dragMonitor {
            NSEvent.removeMonitor(dragMonitor)
            self.dragMonitor = nil
        }
        shortcut.disable()
        suggestionPanel?.orderOut(nil)
        suggestionPanel = nil
        overlay?.orderOut(nil)
        overlay = nil
    }
    private let tabOption = NSMenuItem(title: "用 Tab 采纳可见建议", action: #selector(toggleTab), keyEquivalent: "")
    private var useTab: Bool { AcceptShortcut.prefersTab }

    @objc private func toggleTab() {
        let enabled = !useTab
        AcceptShortcut.prefersTab = enabled
        tabOption.state = enabled ? .on : .off
        setup.tabOption.state = tabOption.state
        if let (state, proposal) = pending {
            invalidate()
            if frontmost { show(state, proposal) } else { hiddenSuggestion = (state, proposal) }
        }
        if host == .word { wordInline.shortcutChanged() }
        if nativeProcess != nil { sendSessionCommand("refresh-shortcut") }
    }

    @objc private func dismiss() {
        if host == .word { wordSession.dismiss(); return }
        if nativeProcess != nil { sendSessionCommand("dismiss-preview"); return }
        if let (state, suggestion) = pending ?? hiddenSuggestion {
            history.recordDismissal(suggestion.summary, on: state)
        }
        invalidate()
        message("已忽略，继续编辑即可")
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func toggleMonitoring() {
        if needsModelUnlock {
            guard !connectingModel, !stoppingNativeSession else { return }
            guard let request = ModelSettings.unlockRequest() else { chooseModel(); return }
            connect(request)
            return
        }
        guard !connectingModel, modelLookup == nil else { return }
        startup.followsOffice.toggle()
        if !startup.followsOffice {
            foregroundCheck?.cancel()
            wordBinding = nil
            documentLookup = nil
            awaitingDocument = false
            wordSession.stop()
            if monitoring { monitoring = false; invalidate() }
            if nativeProcess != nil { stopNativeSession() }
            else if !wordSession.writing { setPhase(.paused) }
        } else {
            setPhase(.standby)
            followForeground()
        }
        updateSessionControls()
    }

    @objc private func retryPrediction() {
        if host == .word { generateWord(setup.requestedInstruction); return }
        guard !stoppingNativeSession else { return }
        if nativeProcess != nil {
            sendSessionCommand("retry")
            message("正在重新预测当前页。")
            return
        }
        guard monitoring, let context = failedContext else { return }
        failedContext = nil
        waiting = context
        message("正在重新核对幻灯片…")
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.Powerpoint").first?.activate(options: [])
        poll()
    }

    @objc private func chooseModel() {
        guard !stoppingNativeSession, phase != .apply, !applying else { message("请等当前操作完成后再切换模型。"); return }
        guard !connectingModel else { message("请先处理系统钥匙串授权弹窗"); return }
        guard let choice = ModelSettings.choose(current: api) else { return }
        connect(choice)
    }

    private func connect(_ choice: ModelConnectionRequest) {
        wordBinding = nil
        if host == .word { wordSession.stop() }
        modelLookup = nil
        if nativeProcess != nil || awaitingDocument || documentLookup != nil { stopNativeSession() }
        monitoring = false
        invalidate()
        connectingModel = true
        setPhase(.authorizing)
        updateSessionControls()
        ModelSettings.resolve(choice) { [weak self] result in
            guard let self else { return }
            self.connectingModel = false
            switch result {
            case .failure(let error):
                self.setPhase(self.needsModelUnlock ? .locked : .error)
                self.message(error.localizedDescription)
            case .success(let connection):
                switch connection {
                case .cli: self.api = nil
                case .api(let settings): self.api = settings
                }
                self.setPhase(self.startup.followsOffice ? .standby : .paused)
                self.message("已选择 " + (self.api?.model ?? "Codex CLI"))
                if self.stoppingNativeSession { self.afterNativeStop = { [weak self] in self?.followForeground() } }
            }
            self.updateSessionControls()
            self.scheduleForegroundCheck()
        }
    }

    @objc private func clearImages() {
        imageImport?.cancel()
        imageImport = nil
        invalidate()
        images.removeAll()
        predictWithImportedImages = false
        message("已清空素材")
        refreshNativeSettings()
    }

    @objc private func chooseImages() {
        guard !stoppingNativeSession else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .svg]
        panel.allowsMultipleSelection = true
        panel.message = "选择供预测使用的图片。模型会收到文件名及缩略图。重新选择将替换本次素材。"
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        imageImport?.cancel()
        let interrupted = waiting ?? inFlightContext
        invalidate()
        waiting = interrupted
        message("正在载入 " + String(urls.count) + " 张素材…")
        imageImport = Task { @MainActor in
            let worker = Task.detached(priority: .userInitiated) {
                try urls.map { url in
                    try Task.checkCancellation()
                    return try autoreleasepool { try ImageImport.read(url) }
                }
            }
            let result = await withTaskCancellationHandler {
                await worker.result
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            imageImport = nil
            switch result {
            case .success(let imported):
                images = imported
                predictWithImportedImages = true
                message("已载入 " + String(imported.count) + " 张素材")
                refreshNativeSettings()
            case .failure(let error): message(error.localizedDescription)
            }
            poll()
        }
    }

    private var editingWithPointer: Bool {
        NSEvent.pressedMouseButtons & 1 != 0
    }

    private func hideDuringCanvasDrag() {
        guard let ready = pending, frontmost, let frame, frame.contains(NSEvent.mouseLocation),
              suggestionPanel?.frame.contains(NSEvent.mouseLocation) != true else { return }
        invalidate()
        hiddenSuggestion = ready
    }

    private func followPowerPointDocument() {
        guard !stoppingNativeSession, followsActiveDocument, phase != .apply, let process = nativeProcess, let document = nativeDocument,
              !checkingDocument, Date() >= nextDocumentCheck else { return }
        nextDocumentCheck = Date().addingTimeInterval(frontmost ? 2 : 5)
        checkingDocument = true
        let observationGeneration = documentFollow.generation
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try PowerPointBridge.currentDocumentURL() }
            DispatchQueue.main.async {
                self.checkingDocument = false
                guard !self.stoppingNativeSession, self.nativeProcess === process, case .success(let current?) = result else { return }
                guard self.documentFollow.shouldFollow(current, active: document, generation: observationGeneration,
                                                      applying: self.phase == .apply) else {
                    if current.resolvingSymlinksInPath() != document.resolvingSymlinksInPath() {
                        self.nextDocumentCheck = Date().addingTimeInterval(0.5)
                    }
                    return
                }
                self.stopNativeSession()
                self.imageImport?.cancel()
                self.images.removeAll()
                self.startNativeSession(current)
            }
        }
    }

    private func updateTimer() {
        let elapsed: Bool
        switch phase {
        case .startup, .read, .predict, .search, .render, .apply, .stopping: elapsed = true
        default: elapsed = false
        }
        let needed = elapsed || (frontmost && monitoring) || nativeProcess != nil
        if needed && timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in self?.poll() }
            timer?.tolerance = 0.1
        } else if !needed {
            timer?.invalidate()
            timer = nil
        }
    }

    private func poll() {
        refreshStatusTitle()
        guard !connectingModel else { return }
        followPowerPointDocument()
        guard monitoring, frontmost, !reading, !applying else { return }
        // A held drag may pause between mouse movements. Sample the committed slide after release.
        guard !editingWithPointer else {
            hideDuringCanvasDrag()
            return
        }
        if let old = calibratedWindow, let ppt = NSWorkspace.shared.frontmostApplication {
            guard let current = PowerPointWindow.front(of: ppt), old.id == current.id else {
                invalidate()
                frame = nil
                calibratedWindow = nil
                monitoring = false
                toggle.title = "开始预测"
                history.reset()
                message("PowerPoint 窗口已改变，请重新定位画布")
                return
            }
            if old.frame.size != current.frame.size {
                let ready = pending ?? hiddenSuggestion
                let interrupted = waiting ?? inFlightContext
                invalidate()
                hiddenSuggestion = ready
                waiting = interrupted
                frame = nil
                calibratedWindow = current
            } else if old.frame.origin != current.frame.origin {
                frame = frame?.offsetBy(dx: current.frame.minX - old.frame.minX, dy: current.frame.minY - old.frame.minY)
                calibratedWindow = current
                if let frame {
                    overlay?.setFrame(frame, display: true)
                    suggestionPanel?.position(at: frame)
                }
            }
        }
        reading = true
        let revision = generation
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try PowerPointBridge.capture() }
            DispatchQueue.main.async {
                self.reading = false
                guard self.monitoring, self.frontmost, !self.editingWithPointer, revision == self.generation else { return }
                switch result {
                case .success(let value):
                    guard let state = value else { self.invalidate(); self.history.reset(); return }
                    let previous = self.history.current
                    let viewChanged = previous.map {
                        $0.viewZoom != state.viewZoom || $0.width != state.width || $0.height != state.height
                    } ?? false
                    if self.frame == nil || viewChanged {
                        if viewChanged { self.invalidate() }
                        guard let window = self.calibratedWindow, CGPreflightScreenCaptureAccess(),
                              let page = PageLocator.locate(in: window, aspect: state.width / state.height) else {
                            self.invalidate()
                            self.frame = nil
                            self.monitoring = false
                            self.history.reset()
                            self.toggle.title = "开始预测"
                            self.message("页面显示范围已改变，请重新定位幻灯片画布")
                            return
                        }
                        self.frame = page
                    }
                    let edit = self.history.observe(state)
                    if previous != state || self.predictWithImportedImages {
                        var context = self.predictWithImportedImages ? self.history.currentContext : edit
                        context?.imagesJustImported = self.predictWithImportedImages
                        self.predictWithImportedImages = false
                        self.invalidate()
                        self.waiting = context
                        self.message(context == nil ? "已读取当前页" : "正在判断下一步…")
                        return
                    }
                    if let (baseline, suggestion) = self.hiddenSuggestion, baseline == state {
                        self.hiddenSuggestion = nil
                        self.show(state, suggestion)
                    } else {
                        self.startPrediction()
                    }
                case .failure(let error):
                    self.invalidate()
                    self.message(error.localizedDescription)
                }
            }
        }
    }

    private func startPrediction() {
        guard imageImport == nil, inference == nil, let context = waiting else { return }
        setPhase(.predict)
        waiting = nil
        let references = images
        var currentPage: Data?
        if setup.includePage.state == .on, let window = calibratedWindow, let frame {
            currentPage = PageLocator.previewData(in: window, expected: frame, aspect: context.current.width / context.current.height)
        }
        let connection = api
        let page = currentPage
        let run = PredictionRun()
        inference = run
        inFlightContext = context
        let revision = generation
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () throws -> Prediction in
                if let connection {
                    return try APIPredictor(settings: connection).predict(context, images: references, currentPage: page, run: run)
                }
                guard let executable = self.codexExecutable else {
                    throw NSError(domain: "OfficeCursor", code: 1, userInfo: [NSLocalizedDescriptionKey: "请安装并登录 Codex CLI"])
                }
                return try Predictor(executable: executable).predict(context, images: references, currentPage: page, run: run)
            }
            DispatchQueue.main.async {
                // A cancelled request can finish after the next prediction has started.
                guard self.inference === run, self.generation == revision else { return }
                self.inference = nil
                self.inFlightContext = nil
                switch result {
                case .success(let suggestion):
                    guard !suggestion.edits.isEmpty || !suggestion.artwork.isEmpty else { self.message("当前页暂无可见改动"); return }
                    // PowerPoint may have changed during inference, between two polling ticks.
                    // Publish only after a fresh capture confirms the baseline and the mouse is up.
                    self.generation += 1 // Reject any capture already in flight when inference finished.
                    self.recordActivity(.powerPoint, accepted: false)
                    self.hiddenSuggestion = (context.current, suggestion)
                    self.poll()
                case .failure(let error):
                    self.failedContext = context
                    self.message(error.localizedDescription + " · 可从菜单重试上次预测")
                }
            }
        }
    }

    private func show(_ state: SlideSnapshot, _ prediction: Prediction) {
        guard let frame else { return }
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        let moving = Set(prediction.edits.map(\.id))
        let needsAppearance = state.objects.contains { moving.contains($0.id) && PreviewCanvas.supportsAppearancePreview($0) }
        let localPage = needsAppearance ? calibratedWindow.flatMap {
            PageLocator.pageImage(in: $0, expected: frame, aspect: state.width / state.height)
        } : nil
        let canvas = PreviewCanvas(slide: state, suggestion: prediction, frame: NSRect(origin: .zero, size: frame.size), diagnosticBackground: false, images: images, pageImage: localPage)
        guard canvas.canPreviewAllArtwork else {
            failedContext = history.currentContext
            message("建议中的图片无法预览，可从菜单重试上次预测")
            return
        }
        panel.contentView = canvas
        panel.orderFrontRegardless()
        overlay = panel
        pending = (state, prediction)
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            self?.hideDuringCanvasDrag()
        }
        let registerTab = AcceptShortcut.allowsTab(editingText: state.editingText)
        let shortcutLabel = shortcut.registerPreferred(useTab: registerTab)
        let controls = SuggestionPanel(summary: prediction.summary, shortcutLabel: shortcutLabel,
                                       owner: self, accept: #selector(accept), dismiss: #selector(dismiss), page: frame)
        suggestionPanel = controls
        controls.orderFrontRegardless()
        setPhase(.preview)
        message(prediction.summary + (shortcutLabel.map { " · " + $0 + " 采纳" } ?? " · 点击采纳"))
    }

    @objc private func accept() {
        if host == .word { wordSession.accept(); return }
        guard !stoppingNativeSession else { return }
        if nativeProcess != nil {
            guard hasNativePreview else { return }
            setPhase(.apply)
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.Powerpoint").first?.activate(options: [])
            sendSessionCommand("accept-preview")
            return
        }
        guard frontmost, !editingWithPointer, !applying, let (state, proposal) = pending else { return }
        guard let expectedWindow = calibratedWindow,
              let powerpoint = NSWorkspace.shared.frontmostApplication,
              let currentWindow = PowerPointWindow.front(of: powerpoint),
              currentWindow.id == expectedWindow.id,
              currentWindow.frame == expectedWindow.frame else {
            invalidate()
            message("PowerPoint 窗口已改变，已收起旧建议")
            poll()
            return
        }
        let references = images
        setPhase(.apply)
        applying = true
        invalidate()
        let revision = generation
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try PowerPointBridge.apply(proposal, to: state, images: references) }
            DispatchQueue.main.async {
                self.applying = false
                if self.terminationPending { NSApp.reply(toApplicationShouldTerminate: true); return }
                self.setPhase(.read)
                guard revision == self.generation else { return }
                switch result {
                case .success(let state):
                    self.recordActivity(.powerPoint, accepted: true)
                    _ = self.history.observe(state, acceptedSuggestion: proposal.summary)
                    self.message("已采纳")
                case .failure(let error): self.message(error.localizedDescription)
                }
            }
        }
    }
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--show-staged-preview" {
    do { try StagedPreview.display(directory: URL(fileURLWithPath: CommandLine.arguments[2])) }
    catch {
        FileHandle.standardError.write(Data(("无法显示当前页预览：" + error.localizedDescription + "\n").utf8))
        exit(1)
    }
    exit(0)
}

if CommandLine.arguments.dropFirst().first == "--render-slide-thumbnail" {
    guard CommandLine.arguments.count == 4 else { exit(64) }
    SystemSlidePreview.render(input: URL(fileURLWithPath: CommandLine.arguments[2]),
                              output: URL(fileURLWithPath: CommandLine.arguments[3]))
}

// Internal bootstrap exits/execs before creating a controller or reading credentials.
if CommandLine.arguments.dropFirst().first == "--launch-native-worker" {
    NativeSessionLauncher.launchWorker(arguments: Array(CommandLine.arguments.dropFirst(2)))
}

// Runs through the packaged resource path and native automation bridge without logging slide content.
if CommandLine.arguments.dropFirst().elementsEqual(["--check-canvas"]) {
    guard let ppt = NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.Powerpoint").first,
          let window = PowerPointWindow.front(of: ppt), let slide = try? PowerPointBridge.capture(),
          let rect = PageLocator.locate(in: window, aspect: slide.width / slide.height) else { exit(1) }
    print("Window: \(window.frame), page: \(rect)")
    exit(0)
}

if CommandLine.arguments.dropFirst().elementsEqual(["--check-powerpoint"]) {
    do {
        if let slide = try PowerPointBridge.capture() {
            print("Connected: slide \(slide.slideID), \(slide.objects.count) objects, \(slide.width) × \(slide.height) pt")
        } else { print("Connected: no active slide.") }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
}

if CommandLine.arguments.dropFirst().elementsEqual(["--configure-bailian"]) {
    let key = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { exit(1) }
    _ = try ModelSettings.save(base: ModelSettings.beijing, model: "qwen4-max", key: key)
    exit(0)
}
if CommandLine.arguments.dropFirst().elementsEqual(["--check-model"]) {
    guard let settings = ModelSettings.restore() else { print("Codex CLI"); exit(1) }
    print(settings.model, settings.baseURL)
    exit(0)
}

if CommandLine.arguments.dropFirst().first == "--check-environment" {
    let host: OfficeHost
    switch Array(CommandLine.arguments.dropFirst(2)) {
    case [], ["powerpoint"]: host = .powerPoint
    case ["word"]: host = .word
    default:
        FileHandle.standardError.write(Data("Usage: OfficeCursor --check-environment [word|powerpoint]\n".utf8))
        exit(64)
    }
    let codex = CodexInstallation.executable()
    let report = EnvironmentDiagnostics.check(environment: NativeSessionLauncher.environment(codex: codex),
        host: host, application: NSWorkspace.shared.urlForApplication(withBundleIdentifier: host.bundleIdentifier),
        resources: Bundle.main.resourceURL,
        model: ModelSettings.hasSavedConnection ? .savedAPI : (codex != nil ? .cli : .missing))
    print(report.text)
    exit(report.missingCount == 0 ? 0 : 1)
}
if CommandLine.arguments.dropFirst().elementsEqual(["--show-environment-check"]) {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let window = EnvironmentWindow(modelState: {
        ModelSettings.hasSavedConnection ? .savedAPI : (CodexInstallation.executable() != nil ? .cli : .missing)
    }, onClose: { NSApp.terminate(nil) })
    window.show()
    app.run()
    exit(0)
}

let application = NSApplication.shared
let controller = Controller()
application.setActivationPolicy(.accessory)
application.delegate = controller
application.run()
