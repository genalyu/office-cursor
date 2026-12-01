import AppKit
import CursorCore

final class SetupWindow: NSWindow {
    private let hostLabel = NSTextField(labelWithString: "等待 Office")
    private var wordMode = false
    private var drafts: [Bool: (String, String)] = [:]
    private let editorButton = NSButton()
    private let loginItem = LoginItemOptions()
    private var chrome: WorkspaceChrome!
    private var mediaSettings: NSView!
    private let appearancePicker = NSSegmentedControl(labels: WorkspaceTheme.labels, trackingMode: .selectOne, target: nil, action: nil)
    private var needsUnlock = false
    private var running = false
    private var hasDocument = false
    private var submittedRequest = ""
    private var wordPreviewHeight: NSLayoutConstraint!
    private let requestHint = NSTextField(wrappingLabelWithString: "")
    private let privacy = NSTextField(wrappingLabelWithString: "")
    private let assetsButton = NSButton()
    private let wordPreview = NSTextView()
    private let wordScroll = NSScrollView()
    private let sessionButton = NSButton()
    private let retryButton = NSButton()
    private let settings = NSButton()
    private var instruction: InstructionEditor!
    private let requestButton = NSButton()
    private let connection = NSTextField(labelWithString: "")
    private let state = NSTextField(wrappingLabelWithString: "")
    private let phaseLabel = NSTextField(labelWithString: "已暂停")
    private let previewImage = NSImageView()
    private let previewSummary = NSTextField(wrappingLabelWithString: "")
    private let acceptButton = NSButton()
    private let dismissButton = NSButton()
    private let sourceButton = NSButton()
    private var sourceURL: URL?
    private var reviewStack: NSStackView!
    private var connecting = false
    private var applying = false

    let tabOption = NSSwitch()
    let includePage = NSSwitch()

    init(owner: NSObject, includePageChanged: Selector, chooseImages: Selector, modelSettings: Selector, toggleTab: Selector, prefersTab: Bool, toggleSession: Selector, retry: Selector, returnToEditor: Selector, accept: Selector, dismiss: Selector, submitInstruction: Selector, environmentCheck: Selector, checkUpdates: Selector) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 882, height: 560),
                   styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        title = "Office Cursor"
        isReleasedWhenClosed = false
        isRestorable = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        contentMinSize = NSSize(width: 780, height: 400)
        let assets = assetsButton
        assets.title = "选择图片素材…"
        assets.target = owner
        assets.action = chooseImages
        settings.title = "模型连接…"
        settings.target = owner
        settings.action = modelSettings
        tabOption.setAccessibilityLabel("用 Tab 采纳可见建议")
        includePage.setAccessibilityLabel("向模型提供当前幻灯片截图")
        includePage.target = owner
        includePage.action = includePageChanged
        tabOption.target = owner
        tabOption.action = toggleTab
        tabOption.state = prefersTab ? .on : .off
        sessionButton.title = "开始预测"
        sessionButton.target = owner
        sessionButton.action = toggleSession
        sessionButton.bezelStyle = .rounded
        retryButton.title = "重新预测"
        retryButton.target = owner
        retryButton.action = retry
        connection.font = .systemFont(ofSize: 12, weight: .medium)
        let editor = editorButton
        editor.title = "返回 PowerPoint"
        editor.target = owner
        editor.action = returnToEditor
        instruction = InstructionEditor { [weak owner] in
            guard let owner else { return }
            NSApp.sendAction(submitInstruction, to: owner, from: nil)
        }
        requestButton.title = "按要求生成建议"
        requestButton.target = owner
        requestButton.action = submitInstruction
        requestButton.bezelStyle = .rounded
        requestButton.bezelColor = .controlAccentColor
        instruction.editor.onChange = { [weak self] in self?.updateActions() }
        requestHint.stringValue = "⌘↩ 提交"
        requestHint.font = .systemFont(ofSize: 11)
        requestHint.textColor = .secondaryLabelColor
        let requestControls = NSStackView(views: [requestButton, sessionButton, editor, requestHint])
        requestControls.spacing = 10
        privacy.stringValue = "当前页与最近编辑会发送给模型。需要配图时自动搜索公开图片。"
        privacy.font = .systemFont(ofSize: 11)
        privacy.textColor = .secondaryLabelColor
        let diagnostics = NSButton(title: "环境检查…", target: owner, action: environmentCheck)
        state.textColor = .secondaryLabelColor
        state.font = .systemFont(ofSize: 12)
        phaseLabel.font = .monospacedDigitSystemFont(ofSize: 16, weight: .semibold)
        phaseLabel.setAccessibilityIdentifier("session-phase")
        previewImage.imageScaling = .scaleProportionallyUpOrDown
        previewImage.setAccessibilityLabel("当前建议预览")
        previewImage.heightAnchor.constraint(equalToConstant: 190).isActive = true
        previewSummary.font = .systemFont(ofSize: 12, weight: .medium)
        acceptButton.title = "采纳当前建议"
        acceptButton.target = owner
        acceptButton.action = accept
        acceptButton.bezelStyle = .rounded
        acceptButton.bezelColor = .controlAccentColor
        dismissButton.title = "忽略，换一条"
        dismissButton.target = owner
        dismissButton.action = dismiss
        sourceButton.title = "素材来源 ↗"
        sourceButton.target = self
        sourceButton.action = #selector(openSource)
        sourceButton.isHidden = true
        wordPreview.isEditable = false
        wordPreview.isRichText = false
        wordPreview.font = .systemFont(ofSize: 14)
        wordPreview.autoresizingMask = [.width]
        wordPreview.textContainer?.widthTracksTextView = true
        wordScroll.documentView = wordPreview
        wordScroll.hasVerticalScroller = true
        wordScroll.autohidesScrollers = true
        wordScroll.wantsLayer = true
        wordScroll.layer?.cornerRadius = 7
        wordScroll.layer?.masksToBounds = true
        wordPreview.textContainerInset = NSSize(width: 8, height: 8)
        wordScroll.isHidden = true
        wordPreviewHeight = wordScroll.heightAnchor.constraint(equalToConstant: 120)
        wordPreviewHeight.isActive = true
        reviewStack = NSStackView(views: [wordScroll, previewImage, previewSummary, NSStackView(views: [acceptButton, dismissButton, sourceButton])])
        reviewStack.orientation = .vertical
        reviewStack.alignment = .leading
        reviewStack.spacing = 8
        reviewStack.isHidden = true
        connection.textColor = .secondaryLabelColor
        connection.lineBreakMode = .byTruncatingMiddle
        connection.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let statusRow = NSStackView(views: [phaseLabel, connection])
        statusRow.spacing = 12
        let statusCard = WorkspaceLayout.card([WorkspaceLayout.row("自动跟随", hostLabel),
                                               WorkspaceLayout.column([statusRow, state], spacing: 6)])
        let requestContent = WorkspaceLayout.column([instruction, requestControls, privacy], spacing: 12)
        let requestCard = WorkspaceLayout.card([requestContent])
        for view in [instruction as NSView, privacy] {
            view.widthAnchor.constraint(equalTo: requestContent.widthAnchor).isActive = true
        }
        for view in [previewImage as NSView, wordScroll, previewSummary] {
            view.widthAnchor.constraint(equalTo: reviewStack.widthAnchor).isActive = true
        }
        for label in [state, previewSummary, privacy] {
            label.preferredMaxLayoutWidth = 492
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let session = WorkspaceLayout.page([WorkspaceLayout.label("当前会话", 15, .semibold), statusCard, reviewStack,
                                            WorkspaceLayout.label("修改要求", 15, .semibold), requestCard])
        appearancePicker.selectedSegment = WorkspaceTheme.selection
        appearancePicker.target = self
        appearancePicker.action = #selector(changeAppearance)
        let update = NSButton(title: "检查更新…", target: owner, action: checkUpdates)
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        let general = WorkspaceLayout.page([WorkspaceLayout.label("外观", 15, .semibold),
            WorkspaceLayout.card([WorkspaceLayout.row("明暗", appearancePicker)]),
            WorkspaceLayout.label("协作偏好", 15, .semibold), WorkspaceLayout.card([WorkspaceLayout.row("用 Tab 采纳可见建议", tabOption), loginItem]),
            WorkspaceLayout.card([WorkspaceLayout.row("Office Cursor · 第 " + build + " 版", update)])])
        let media = WorkspaceLayout.card([WorkspaceLayout.row("参考图片", assets), WorkspaceLayout.row("向模型提供当前幻灯片截图", includePage)])
        mediaSettings = media
        let config = WorkspaceLayout.page([WorkspaceLayout.label("模型与运行环境", 15, .semibold),
            WorkspaceLayout.card([WorkspaceLayout.row("模型服务", settings), WorkspaceLayout.row("本机依赖", diagnostics)]),
            media, retryButton])
        chrome = WorkspaceChrome(pages: [session, general, config])
        chrome.onSelect = { [weak self] page in
            if page == .general { self?.loginItem.refresh() }
        }
        contentView = chrome
        updateActions()
        center()
    }

    func setWordMode(_ word: Bool) {
        if wordMode != word {
            drafts[wordMode] = (instruction.editor.string, submittedRequest)
            wordMode = word
            let draft = drafts[word] ?? ("", "")
            submittedRequest = draft.1
            instruction.text = draft.0
        }
        editorButton.title = word ? "返回 Word" : "返回 PowerPoint"
        instruction.editor.placeholder = word ? "例如：为本页选一张能说明主题的图片" : "例如：把标题改为市场分析，或添加太阳能电站照片"
        privacy.stringValue = word ? "当前页正文、已有配图说明和修改要求会发送给模型。需要配图时自动搜索公开素材。" : "当前页与最近编辑会发送给模型。需要素材时自动联网搜索。"
        mediaSettings.isHidden = word
        clearPreview()
    }

    func showWordPreview(_ edit: WordTextEdit, paragraph: WordParagraph, summary: String, picture: WordPicture?) -> NSAttributedString {
        if let picture {
            wordScroll.isHidden = true
            previewImage.isHidden = false
            let anchor = String(paragraph.editableText.prefix(42))
            let caption = "插入到「" + anchor + "」之后\n" + picture.metadata.title + " · " + picture.metadata.license
            showPreview(image: picture.image, summary: caption, direct: true, source: picture.metadata.sourceURL)
            return NSAttributedString(string: caption, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
        }
        previewImage.isHidden = true
        wordScroll.isHidden = false
        let content: NSAttributedString
        let textAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor]
        switch edit.operation {
        case .insertImageAfter: return NSAttributedString(string: summary)
        case .setHeadingLevel:
            guard let from = paragraph.outlineLevel, let to = edit.headingLevel else { return NSAttributedString(string: summary) }
            func label(_ level: Int) -> String { level == 0 ? "正文" : "标题 " + String(level) }
            let title = label(from) + " → " + label(to) + "（使用文稿样式）"
            content = NSAttributedString(string: title + "\n\n" + String(paragraph.editableText), attributes: textAttributes)
        case .setAlignment:
            guard let from = paragraph.alignment, let to = WordAlignment(rawValue: edit.after) else { return NSAttributedString(string: summary) }
            let detail = to == .distributed ? "（字间距以 Word 排版为准）" : ""
            let preview = NSMutableAttributedString(string: from.label + " → " + to.label + detail + "\n\n",
                                                    attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor])
            let style = NSMutableParagraphStyle()
            style.alignment = to.previewAlignment
            preview.append(NSAttributedString(string: String(paragraph.editableText), attributes: [
                .paragraphStyle: style, .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor
            ]))
            content = preview
        case .replaceText:
            content = NSAttributedString(string: "原文\n" + edit.before + "\n\n建议\n" + edit.after, attributes: textAttributes)
        case .insertBefore:
            content = NSAttributedString(string: "在此之前新增\n" + edit.after + "\n\n定位段落\n" + edit.before, attributes: textAttributes)
        case .insertAfter:
            content = NSAttributedString(string: "定位段落\n" + edit.before + "\n\n在此之后新增\n" + edit.after, attributes: textAttributes)
        }
        // Size short reviews to their content. Longer paragraphs keep their own scroll area.
        let measured = content.boundingRect(with: NSSize(width: 472, height: CGFloat.greatestFiniteMagnitude),
                                            options: [.usesLineFragmentOrigin, .usesFontLeading])
        wordPreviewHeight.constant = min(180, max(76, ceil(measured.height) + 20))
        wordPreview.textStorage?.setAttributedString(content)
        wordPreview.setAccessibilityHelp(summary)
        wordPreview.scrollRangeToVisible(NSRange(location: 0, length: 0))
        previewSummary.isHidden = true
        sourceButton.isHidden = true
        acceptButton.title = "采纳当前建议"
        reviewStack.isHidden = false
        updateActions()
        return content
    }

    func setRunning(followsOffice: Bool, sessionActive: Bool, canRetry: Bool, model: String, document: String?, needsUnlock: Bool) {
        self.needsUnlock = needsUnlock
        self.running = sessionActive
        hasDocument = document != nil
        sessionButton.title = needsUnlock ? "解锁模型连接" : (followsOffice ? "暂停自动预测" : "恢复自动预测")
        retryButton.isEnabled = canRetry
        retryButton.isHidden = !canRetry || needsUnlock
        connection.stringValue = model + (document.map { " · " + $0 } ?? "")
    }

    override func becomeKey() {
        super.becomeKey()
        if chrome?.selected == .general { loginItem.refresh() }
    }

    func displayHost(_ name: String) { hostLabel.stringValue = name }

    func showPage(_ page: WorkspacePage) { chrome.select(page) }
    func resizeForOptions() { chrome.needsLayout = true }

    @objc private func changeAppearance() {
        let selected = appearancePicker.selectedSegment
        UserDefaults.standard.set(selected, forKey: "workspaceAppearance")
        WorkspaceTheme.apply(selected)
    }

    func didSubmit(_ request: String) {
        submittedRequest = request
        updateActions()
    }

    private func updateActions() {
        let needsDocument = wordMode && !hasDocument
        let hasRequest = !instruction.text.isEmpty
        sessionButton.isHidden = false
        requestButton.isHidden = needsUnlock || !hasRequest || needsDocument || (running && instruction.text == submittedRequest)
        requestHint.isHidden = requestButton.isHidden
        editorButton.isHidden = !running
    }

    func setStopping(_ stopping: Bool) {
        if stopping {
            sessionButton.title = "正在结束…"
            sessionButton.isEnabled = false
            retryButton.isEnabled = false
            settings.isEnabled = false
            requestButton.isEnabled = false
        }
    }

    func updatePhase(_ value: String) {
        if phaseLabel.stringValue != value { phaseLabel.stringValue = value }
    }

    func setConnecting(_ connecting: Bool) {
        self.connecting = connecting
        settings.isEnabled = !connecting
        sessionButton.isEnabled = !connecting
        requestButton.isEnabled = !connecting && !applying
        if connecting { retryButton.isEnabled = false }
        updateActions()
    }

    @objc private func openSource() {
        if let sourceURL { NSWorkspace.shared.open(sourceURL) }
    }

    func showPreview(image: NSImage, summary: String, direct: Bool, source: URL?) {
        sourceURL = source.flatMap { $0.scheme == "https" && $0.host == "commons.wikimedia.org" ? $0 : nil }
        sourceButton.isHidden = sourceURL == nil
        acceptButton.title = direct ? "采纳当前建议" : "另存建议副本…"
        previewImage.image = image
        previewSummary.isHidden = false
        previewSummary.stringValue = summary
        reviewStack.isHidden = false
        acceptButton.isEnabled = true
        dismissButton.isEnabled = true
    }

    func clearPreview() {
        guard !reviewStack.isHidden else { return }
        reviewStack.isHidden = true
        wordScroll.isHidden = true
        wordPreview.string = ""
        previewImage.isHidden = false
        sourceURL = nil
        previewImage.image = nil
        previewSummary.stringValue = ""
    }

    func setApplying(_ applying: Bool) {
        self.applying = applying
        acceptButton.isEnabled = !applying
        dismissButton.isEnabled = !applying
        requestButton.isEnabled = !applying && !connecting
    }

    var requestedInstruction: String { instruction.text }

    func clearInstruction(ifMatching submitted: String) {
        if requestedInstruction == submitted { instruction.text = "" }
    }

    func update(_ value: String) {
        state.stringValue = value
        state.isHidden = value == phaseLabel.stringValue
    }
}

private extension WordAlignment {
    var label: String {
        switch self {
        case .left: return "左对齐"
        case .center: return "居中对齐"
        case .right: return "右对齐"
        case .justified: return "两端对齐"
        case .distributed: return "分散对齐"
        }
    }

    var previewAlignment: NSTextAlignment {
        switch self {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        case .justified, .distributed: return .justified
        }
    }
}
