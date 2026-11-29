import AppKit
import UniformTypeIdentifiers
import CursorCore
import MacIntegration

final class Controller: NSObject, NSApplicationDelegate {
    private let startup = StartupPreferences()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let status = NSMenuItem(title: "打开要编辑的 PowerPoint 文稿", action: nil, keyEquivalent: "")
    private let toggle = NSMenuItem(title: "开始预测", action: #selector(toggleMonitoring), keyEquivalent: "")
    private lazy var setup = SetupWindow(owner: self, includePageChanged: #selector(refreshNativeSettings), chooseImages: #selector(chooseImages), modelSettings: #selector(chooseModel), toggleTab: #selector(toggleTab), prefersTab: useTab, toggleSession: #selector(toggleMonitoring), retry: #selector(retryPrediction), returnToEditor: #selector(returnToPowerPoint), accept: #selector(accept), dismiss: #selector(dismiss), submitInstruction: #selector(submitInstruction), environmentCheck: #selector(openEnvironment))
    private lazy var environmentWindow = EnvironmentWindow(modelState: { [weak self] in
        if self?.api != nil { return .unlockedAPI }
        if ModelSettings.hasSavedConnection { return .savedAPI }
        return CodexInstallation.executable() != nil ? .cli : .missing
    }, configureModel: { [weak self] in self?.chooseModel() })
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
            self.setPhase(.preview)
            self.message("在 Word 左下角核对建议，或在此采纳。")
            let content = self.setup.showWordPreview(edit, paragraph: paragraph, summary: summary, picture: picture)
            self.wordInline.configure(content: content, image: picture?.image, sourceURL: picture?.metadata.sourceURL)
        case .documentChanged(let detail):
            self.wordInline.configure(content: nil)
            self.wordDocument = nil
            self.setPhase(.document)
            self.message(detail)
        case .accepted(let instruction):
            UserDefaults.standard.set(true, forKey: "hasUsedWord")
            self.setup.clearInstruction(ifMatching: instruction)
        case .finishedWrite:
            if self.terminationPending { NSApp.reply(toApplicationShouldTerminate: true) }
        }
        self.updateSessionControls()
    }

    @objc private func selectHost() {
        let target: OfficeHost = setup.hostPicker.selectedSegment == 1 ? .word : .powerPoint
        guard target != host else { return }
        guard !applying, !wordSession.writing, !stoppingNativeSession, phase != .apply, !connectingModel, modelLookup == nil else {
            setup.hostPicker.selectedSegment = host == .word ? 1 : 0
            message("请等当前操作完成后再切换")
            return
        }
        if host == .word { wordSession.stop() }
        if monitoring { monitoring = false; invalidate() }
        locationRequest = nil
        if nativeProcess != nil {
            stopNativeSession()
            afterNativeStop = { [weak self] in self?.showHost(target) }
        } else {
            documentLookup = nil
            awaitingDocument = false
            showHost(target)
        }
    }

    private func showHost(_ target: OfficeHost, userSelected: Bool = true) {
        host = target
        wordBinding = nil
        setup.setWordMode(target == .word)
        if needsModelUnlock {
            setPhase(.locked)
            updateSessionControls()
            return
        }
        if target == .word {
            setPhase(wordDocument == nil ? .document : .ready)
            message(wordDocument == nil ? "点击「选择当前文稿」以开始 Word 编辑。" : "请核对已选择的 Word 文稿，然后生成建议。")
            if userSelected { bindWordDocument() } else { prepareVisibleWordDocument() }
        } else {
            setPhase(awaitingDocument ? .document : .paused)
            message(awaitingDocument ? "等待 PowerPoint 前台文稿。" : "打开本地 PPTX 后开始预测。")
        }
        updateSessionControls()
    }

    private func followIdleEditor(_ editor: OfficeHost?) {
        let identifyingWord = wordBinding != nil || (host == .word && wordDocument == nil && phase == .readFailed)
        guard let editor, editor != host, [.paused, .document, .ready, .locked].contains(phase) || identifyingWord,
              nativeProcess == nil, !wordSession.active, !monitoring, !applying,
              locationRequest == nil, documentLookup == nil, !connectingModel, modelLookup == nil,
              !terminationPending, setup.requestedInstruction.isEmpty, imageImport == nil, images.isEmpty else { return }
        // Keep an established Word target until the user chooses another document.
        showHost(editor, userSelected: false)
    }

    private func prepareVisibleWordDocument() {
        guard host == .word, setup.isVisible, wordDocument == nil, setup.requestedInstruction.isEmpty,
              !wordSession.active, [.document, .paused, .ready].contains(phase) else { return }
        bindWordDocument()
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
                    self.message("请核对文稿名称，选择正文段落后生成建议。")
                    if startOnSelection { self.generateWord("") }
                case .success(nil):
                    self.setPhase(.document)
                    self.message("在 Word 打开 DOCX 后，点击「选择当前文稿」。")
                case .failure(let error):
                    self.setPhase(.readFailed)
                    self.message(error.localizedDescription)
                }
                self.updateSessionControls()
            }
        }
    }

    @objc private func selectWordDocument() {
        if host == .word { bindWordDocument() }
    }

    private func resumeInlineWordIfNeeded() {
        guard host == .word, !wordSession.active, wordBinding == nil, !needsModelUnlock,
              !connectingModel, modelLookup == nil, !terminationPending,
              setup.requestedInstruction.isEmpty, [.paused, .document, .ready].contains(phase),
              let path = UserDefaults.standard.string(forKey: "inlineWordDocument"),
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() == "com.microsoft.word" else { return }
        let token = UUID()
        wordBinding = token
        DispatchQueue.global(qos: .userInitiated).async {
            let url = try? WordBridge.currentDocumentURL()
            DispatchQueue.main.async {
                guard self.wordBinding == token else { return }
                self.wordBinding = nil
                self.updateSessionControls()
                guard self.host == .word, !self.wordSession.active, !self.terminationPending,
                      self.setup.requestedInstruction.isEmpty, let url,
                      UserDefaults.standard.string(forKey: "inlineWordDocument") == path,
                      url.resolvingSymlinksInPath().path == path,
                      NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() == "com.microsoft.word" else { return }
                self.wordDocument = url
                self.generateWord("")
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
        else if !ModelSettings.hasSavedConnection, let cli = CodexInstallation.executable() {
            predictor = WordAPIPredictor(executable: cli)
        } else { setPhase(.error); message("请在模型连接中配置或解锁现有连接。"); return }
        UserDefaults.standard.set(wordDocument.resolvingSymlinksInPath().path, forKey: "inlineWordDocument")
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
    private var locationRequest: UUID?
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
    private var terminationObserver: NSObjectProtocol?
    private var dragMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setup.wordDocumentButton.target = self
        setup.wordDocumentButton.action = #selector(selectWordDocument)
        setup.hostPicker.target = self
        setup.hostPicker.action = #selector(selectHost)
        let mainMenu = NSMenu()
        let applicationMenu = NSMenu(title: "Office Cursor")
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
        item.button?.image = NSImage(systemSymbolName: "rectangle.on.rectangle.angled", accessibilityDescription: "Office Cursor")
        item.button?.toolTip = "Office Cursor"
        let menu = NSMenu()
        menu.addItem(status)
        menu.addItem(.separator())
        for (title, action) in [("采纳当前建议", #selector(accept)),
                                ("忽略当前建议", #selector(dismiss)), ("选择本次编辑的图片素材…", #selector(chooseImages)),
                                ("清空图片素材", #selector(clearImages)), ("为其他文稿启动预测…", #selector(chooseNativeDocument)), ("模型连接…", #selector(chooseModel)), ("环境检查…", #selector(openEnvironment)), ("退出 Office Cursor", #selector(quit))] {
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
        let settings = menu.insertItem(withTitle: "打开控制窗口…", action: #selector(openSetup), keyEquivalent: "", at: 1)
        settings.target = self
        item.menu = menu
        let initialEditor = OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        setPhase(.read)
        if startup.needsWelcome(hasSavedConnection: ModelSettings.hasSavedConnection) {
            openSetup()
        }
        restoreModelConnection(initialEditor: initialEditor)
        updateTimer()
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                     object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let editor = OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            self.followIdleEditor(editor)
            if self.host == .word {
                self.wordInline.focusChanged()
                self.resumeInlineWordIfNeeded()
            }
            if let directory = self.nativeDirectory { self.updateWorkerFocus(in: directory) }
            self.updateTimer()
            if self.frontmost {
                if self.awaitingDocument { self.checkForDocument() }
                self.poll()
                return
            }
            guard self.monitoring, !self.connectingModel else { return }
            // An already submitted prediction uses an immutable snapshot. Its result
            // stays hidden until a foreground capture confirms that snapshot again.
            if self.inference != nil, self.inFlightContext != nil, self.pending == nil { return }
            let ready = self.pending ?? self.hiddenSuggestion
            let interrupted = self.waiting ?? self.inFlightContext
            let failed = self.failedContext
            self.invalidate()
            self.failedContext = failed
            self.hiddenSuggestion = ready
            self.waiting = interrupted
        }
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                                                object: nil, queue: .main) { [weak self] event in
            guard let self, let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let editor = OfficeHost(bundleIdentifier: app.bundleIdentifier) else { return }
            if editor == .word {
                self.wordBinding = nil
                self.wordDocument = nil
            }
            if self.host == editor { self.editorDidQuit(editor) }
        }
    }

    private func editorDidQuit(_ editor: OfficeHost) {
        guard !terminationPending, !stoppingNativeSession else { return }
        if needsModelUnlock {
            followIdleEditor(OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier))
            updateSessionControls()
            return
        }
        if editor == .word {
            wordSession.stop()
            if wordSession.writing { return }
            setPhase(.document)
            message("在 Word 打开 DOCX 后，点击「选择当前文稿」。")
        } else if nativeProcess != nil {
            stopNativeSession()
            afterNativeStop = { [weak self] in
                guard let self else { return }
                self.awaitingDocument = true
                self.setPhase(.document)
                self.followIdleEditor(OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier))
                self.updateSessionControls()
                self.checkForDocument()
            }
            return
        } else if awaitingDocument {
            documentLookup = nil
            setPhase(.document)
        }
        followIdleEditor(OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier))
        updateSessionControls()
    }

    private func restoreModelConnection(initialEditor: OfficeHost?) {
        let request = UUID()
        modelLookup = request
        message("正在读取已保存的模型连接…")
        DispatchQueue.global(qos: .userInitiated).async {
            let restored = ModelSettings.restore()
            DispatchQueue.main.async {
                guard self.modelLookup == request else { return }
                self.modelLookup = nil
                self.api = restored
                self.updateSessionControls()
                let front = NSWorkspace.shared.frontmostApplication
                let editor = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier
                    ? initialEditor : OfficeHost(bundleIdentifier: front?.bundleIdentifier)
                if self.needsModelUnlock {
                    self.setPhase(.locked)
                    self.followIdleEditor(editor)
                } else if CommandLine.arguments.contains("--start-editing") {
                    self.startEditing()
                } else {
                    self.awaitingDocument = self.startup.resumesPowerPoint
                    self.setPhase(self.awaitingDocument ? .document : .paused)
                    self.followIdleEditor(editor)
                    self.resumeInlineWordIfNeeded()
                    if self.host == .powerPoint {
                        self.message(self.awaitingDocument ? "等待 PowerPoint 前台文稿。" : "在 PowerPoint 打开本地 PPTX 后开始预测。")
                        self.checkForDocument()
                    }
                    self.updateSessionControls()
                }
            }
        }
    }

    private func awaitCurrentDocument() {
        guard !awaitingDocument else { return }
        followsActiveDocument = true
        startup.resumesPowerPoint = true
        awaitingDocument = true
        setPhase(.document)
        updateSessionControls()
        checkForDocument(userRequested: true)
    }

    private func checkForDocument(userRequested: Bool = false) {
        guard host == .powerPoint, awaitingDocument, documentLookup == nil, nativeProcess == nil,
              frontmost || userRequested else { return }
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
                guard self.frontmost || (userRequested && NSApp.isActive) else {
                    self.setPhase(.document)
                    self.followIdleEditor(OfficeHost(bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier))
                    return
                }
                switch result {
                case .success(let document?):
                    self.startNativeSession(document)
                case .success(nil):
                    self.setPhase(.document)
                    self.message("请打开或保存本地 PPTX")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.checkForDocument() }
                case .failure(let error):
                    self.awaitingDocument = false
                    self.setPhase(.readFailed)
                    self.updateSessionControls()
                    self.message(error.localizedDescription)
                }
            }
        }
    }

    @objc private func chooseNativeDocument() {
        guard !needsModelUnlock else { openSetup(); return }
        guard host == .powerPoint else { bindWordDocument(); return }
        guard !connectingModel else { message("请先处理系统钥匙串授权弹窗"); return }
        documentLookup = nil
        guard nativeProcess == nil else { message("请先停止当前开放式预测"); return }
        let chooser = NSOpenPanel()
        chooser.allowedContentTypes = [UTType(filenameExtension: "pptx")!]
        chooser.message = "选择已在 PowerPoint 打开的文稿。本次开放式预测使用 " + (api?.model ?? "Codex CLI") + "。"
        guard chooser.runModal() == .OK, let document = chooser.url else { return }
        followsActiveDocument = false
        startNativeSession(document)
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
            let process = NativeSessionLauncher.process(script: script, document: document, codex: CodexInstallation.executable(), references: references, includePage: setup.includePage.state == .on, instructionFile: instructionFile)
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
            if monitoring || locationRequest != nil { toggleMonitoring() }
            nativeDocument = document
            nativeProcess = process
            nativeDirectory = session
            startup.startedPowerPoint(followingEditor: followsActiveDocument)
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
                        if status.hasPrefix("已采纳，"), let instruction {
                            self.setup.clearInstruction(ifMatching: instruction.text)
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
                        if status.contains("无法自动定位画布") { self.openSetup() }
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
            returnToPowerPoint()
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
            }
        }
        // Keep process ownership and its private directory until the output reader
        // observes actual exit. Replacements are queued rather than overlapped.
    }

    private func updateSessionControls() {
        let active = host == .word ? wordSession.active : nativeProcess != nil || awaitingDocument || documentLookup != nil || monitoring
        let locked = needsModelUnlock
        toggle.title = locked ? "解锁模型连接" : (active ? "暂停预测" : "开始预测")
        setup.setRunning(active, canRetry: host == .word || nativeProcess != nil || failedContext != nil, model: api?.model ?? (ModelSettings.hasSavedConnection ? UserDefaults.standard.string(forKey: "modelName") ?? "API" : "Codex CLI"), document: host == .word ? wordDocument?.lastPathComponent : nativeDocument?.lastPathComponent, needsUnlock: locked)
        setup.wordDocumentButton.isEnabled = wordBinding == nil && !connectingModel && !wordSession.writing
        setup.setConnecting(connectingModel)
        setup.setStopping(stoppingNativeSession)
        toggle.isEnabled = !stoppingNativeSession && !connectingModel && modelLookup == nil && wordBinding == nil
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
        startup.openedControls()
        updateSessionControls()
        let prefix = phase.rawValue + " · "
        setup.update(status.title.hasPrefix(prefix) ? String(status.title.dropFirst(prefix.count)) : phase.explanation)
        NSApp.activate(ignoringOtherApps: true)
        setup.makeKeyAndOrderFront(nil)
        prepareVisibleWordDocument()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSetup()
        return true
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

    func applicationWillTerminate(_ notification: Notification) { inference?.cancel() }

    private var frontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() == "com.microsoft.powerpoint"
    }
    private typealias Phase = SessionPhase
    private var phase: Phase = .paused
    private var phaseStarted = Date()

    private func previewSource(in directory: URL) -> URL? {
        struct Source: Decodable { let sourceURL: URL }
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("asset-source.json")) else { return nil }
        return (try? JSONDecoder().decode(Source.self, from: data))?.sourceURL
    }

    private func refreshStatusTitle() {
        item.button?.title = phase.title(elapsed: Date().timeIntervalSince(phaseStarted))
        item.button?.imagePosition = .imageLeading
        setup.updatePhase(phase.title(elapsed: Date().timeIntervalSince(phaseStarted)))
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
        setup.update(next.explanation)
        item.button?.toolTip = next.rawValue
    }

    private func message(_ value: String) {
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
        if host == .word {
            if wordSession.active {
                UserDefaults.standard.removeObject(forKey: "inlineWordDocument")
                wordSession.stop()
            } else if NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() == "com.microsoft.word" {
                bindWordDocument(startOnSelection: true)
            } else { generateWord(setup.requestedInstruction) }
            return
        }
        guard !connectingModel else { message("请先处理系统钥匙串授权弹窗"); return }
        guard modelLookup == nil else { message("正在读取模型连接，请稍候"); return }
        if nativeProcess != nil || awaitingDocument || documentLookup != nil {
            startup.resumesPowerPoint = false
            stopNativeSession()
            return
        }
        if !monitoring && locationRequest == nil { awaitCurrentDocument(); return }
        if locationRequest != nil {
            locationRequest = nil
            monitoring = false
            invalidate()
            history.reset()
            toggle.title = "开始预测"
            message("已暂停")
            return
        }
        if !monitoring && frame == nil { startEditing(); return }
        monitoring.toggle()
        invalidate()
        history.reset()
        toggle.title = monitoring ? "暂停预测" : "开始预测"
        message(monitoring ? "正在读取当前页" : "已暂停")
    }

    @objc private func retryPrediction() {
        if host == .word { generateWord(setup.requestedInstruction); return }
        guard !stoppingNativeSession else { return }
        if nativeProcess != nil {
            sendSessionCommand("retry")
            message("已请求重新预测，切回 PowerPoint 后继续")
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.Powerpoint").first?.activate(options: [])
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
        let document = nativeDocument
        if nativeProcess != nil || awaitingDocument || documentLookup != nil { stopNativeSession() }
        let interrupted = waiting ?? inFlightContext ?? failedContext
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
                self.waiting = interrupted
                self.setPhase(.paused)
                self.message("已选择 " + (self.api?.model ?? "Codex CLI"))
                if let document { self.startNativeSession(document) }
                else if self.monitoring, interrupted != nil { self.poll() }
            }
            self.updateSessionControls()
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

    @objc private func startEditing() {
        awaitingDocument = false
        documentLookup = nil
        if nativeProcess != nil {
            stopNativeSession()
            afterNativeStop = { [weak self] in self?.startEditing() }
            return
        }
        guard locationRequest == nil else { return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            openSetup()
            message("自动定位需要屏幕录制权限。请在系统设置中允许 Office Cursor，然后重新打开应用。")
            return
        }

        guard let ppt = NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.Powerpoint").first else {
            message("请打开 PowerPoint 和要编辑的演示文稿，然后点击「定位画布并开始」。")
            openSetup()
            return
        }
        guard let window = PowerPointWindow.front(of: ppt) else {
            message("请显示 PowerPoint 的编辑窗口，然后点击「定位画布并开始」。")
            openSetup()
            return
        }
        let request = UUID()
        locationRequest = request
        toggle.title = "暂停预测"
        message("正在读取页面尺寸。若系统询问，请允许控制 PowerPoint。")
        ppt.activate(options: [])
        DispatchQueue.global(qos: .userInitiated).async {
            let capture = Result { try PowerPointBridge.capture() }
            DispatchQueue.main.async {
                guard self.locationRequest == request else { return }
                self.locationRequest = nil
                self.toggle.title = self.monitoring ? "暂停预测" : "开始预测"
                let slide: SlideSnapshot
                switch capture {
                case .success(let current?):
                    slide = current
                case .success(nil):
                    self.message("请先在 PowerPoint 编辑窗口打开一页幻灯片，再开始预测。")
                    self.openSetup()
                    return
                case .failure(let error):
                    self.message(error.localizedDescription)
                    self.openSetup()
                    return
                }
                self.setup.orderOut(nil)
                guard CGPreflightScreenCaptureAccess(), let current = PowerPointWindow.front(of: ppt),
                      current.id == window.id, slide.height > 0,
                      let page = PageLocator.locate(in: current, aspect: slide.width / slide.height) else {
                    self.openSetup()
                    self.message("无法自动定位画布。请在 PowerPoint 普通视图中完整显示当前页，然后重新定位。")
                    return
                }
                self.invalidate()
                self.frame = page
                self.calibratedWindow = current
                self.history.reset()
                _ = self.history.observe(slide)
                self.monitoring = true
                self.toggle.title = "暂停预测"
                ppt.activate(options: [])
                self.message("已定位画布，正在读取当前页")
            }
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
        guard !stoppingNativeSession, followsActiveDocument, frontmost, phase != .apply, let process = nativeProcess, let document = nativeDocument,
              !checkingDocument, Date() >= nextDocumentCheck else { return }
        nextDocumentCheck = Date().addingTimeInterval(2)
        checkingDocument = true
        let observationGeneration = documentFollow.generation
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try PowerPointBridge.currentDocumentURL() }
            DispatchQueue.main.async {
                self.checkingDocument = false
                guard !self.stoppingNativeSession, self.nativeProcess === process, self.frontmost, case .success(let current?) = result else { return }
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
        let needed = elapsed || (frontmost && (monitoring || nativeProcess != nil))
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
                guard let executable = CodexInstallation.executable() else {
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
                case .success(let state): _ = self.history.observe(state, acceptedSuggestion: proposal.summary); self.message("已采纳")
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
