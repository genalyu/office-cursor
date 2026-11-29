import AppKit
import CursorCore

private final class SetupContentView: NSView {
    override var isFlipped: Bool { true }
}

final class SetupWindow: NSWindow {
    let wordDocumentButton = NSButton(title: "选择当前文稿", target: nil, action: nil)
    let hostPicker = NSSegmentedControl(labels: ["PowerPoint", "Word"], trackingMode: .selectOne, target: nil, action: nil)
    private let editorButton = NSButton()
    private let help = NSTextField(wrappingLabelWithString: "")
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

    let tabOption = NSButton(checkboxWithTitle: "用 Tab 采纳可见建议", target: nil, action: nil)
    let includePage = NSButton(checkboxWithTitle: "向模型提供当前幻灯片截图", target: nil, action: nil)

    init(owner: NSObject, includePageChanged: Selector, chooseImages: Selector, modelSettings: Selector, toggleTab: Selector, prefersTab: Bool, toggleSession: Selector, retry: Selector, returnToEditor: Selector, accept: Selector, dismiss: Selector, submitInstruction: Selector, environmentCheck: Selector) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 564),
                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "Office Cursor"
        isReleasedWhenClosed = false
        let heading = hostPicker
        hostPicker.selectedSegment = 0

        help.stringValue = "打开本地 PPTX，开始后切回 PowerPoint。"
        help.textColor = .secondaryLabelColor
        let assets = assetsButton
        assets.title = "选择图片素材…"
        assets.target = owner
        assets.action = chooseImages
        settings.title = "模型连接…"
        settings.target = owner
        settings.action = modelSettings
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
        let sessionControls = NSStackView(views: [sessionButton, retryButton, editor])
        instruction = InstructionEditor { [weak owner] in
            guard let owner else { return }
            NSApp.sendAction(submitInstruction, to: owner, from: nil)
        }
        requestButton.title = "按要求生成建议"
        requestButton.target = owner
        requestButton.action = submitInstruction
        requestButton.bezelStyle = .rounded
        requestHint.stringValue = "⌘↩ 生成 · ↩ 换行\n只针对当前页；留空时自动预测。"
        requestHint.font = .systemFont(ofSize: 11)
        requestHint.textColor = .secondaryLabelColor
        let requestControls = NSStackView(views: [requestButton, requestHint])
        requestControls.spacing = 10
        privacy.stringValue = "开始后，当前页与最近编辑会发送给模型；需要素材时自动联网搜索公开图片，你提供的图片是可选补充。截图默认关闭，密钥存于钥匙串。"
        privacy.font = .systemFont(ofSize: 11)
        privacy.textColor = .secondaryLabelColor
        let diagnostics = NSButton(title: "环境检查…", target: owner, action: environmentCheck)
        wordDocumentButton.isHidden = true
        let options = NSStackView(views: [assets, wordDocumentButton, settings, diagnostics])
        state.textColor = .secondaryLabelColor
        state.font = .systemFont(ofSize: 12)
        phaseLabel.font = .monospacedDigitSystemFont(ofSize: 18, weight: .semibold)
        phaseLabel.setAccessibilityIdentifier("session-phase")
        previewImage.imageScaling = .scaleProportionallyUpOrDown
        previewImage.setAccessibilityLabel("当前建议预览")
        previewImage.heightAnchor.constraint(equalToConstant: 190).isActive = true
        previewSummary.font = .systemFont(ofSize: 12, weight: .medium)
        acceptButton.title = "采纳当前建议"
        acceptButton.target = owner
        acceptButton.action = accept
        acceptButton.bezelStyle = .rounded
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
        wordScroll.isHidden = true
        wordScroll.heightAnchor.constraint(equalToConstant: 180).isActive = true
        reviewStack = NSStackView(views: [wordScroll, previewImage, previewSummary, NSStackView(views: [acceptButton, dismissButton, sourceButton])])
        reviewStack.orientation = .vertical
        reviewStack.alignment = .leading
        reviewStack.spacing = 8
        reviewStack.isHidden = true
        let stack = NSStackView(views: [heading, help, connection, phaseLabel, state, sessionControls, instruction, requestControls, reviewStack, options, includePage, tabOption, privacy])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        for label in [help, state, previewSummary, privacy] {
            label.preferredMaxLayoutWidth = 512
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let container = SetupContentView()
        container.translatesAutoresizingMaskIntoConstraints = false
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = container
        contentView = scroll
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.widthAnchor.constraint(equalToConstant: 512),
            container.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            help.widthAnchor.constraint(equalTo: stack.widthAnchor),
            privacy.widthAnchor.constraint(equalTo: stack.widthAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20),
            instruction.widthAnchor.constraint(equalTo: stack.widthAnchor),
            state.widthAnchor.constraint(equalTo: stack.widthAnchor),
            reviewStack.widthAnchor.constraint(equalTo: stack.widthAnchor),
            previewImage.widthAnchor.constraint(equalTo: stack.widthAnchor),
            wordScroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            previewSummary.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        center()
    }

    func setWordMode(_ word: Bool) {
        hostPicker.selectedSegment = word ? 1 : 0
        wordDocumentButton.isHidden = !word
        editorButton.title = word ? "返回 Word" : "返回 PowerPoint"
        help.stringValue = word ? "在 Word 正文中选择要修改的段落。" : "打开本地 PPTX，开始后切回 PowerPoint。"
        requestHint.stringValue = word ? "⌘↩ 生成 · ↩ 换行" : "⌘↩ 生成 · ↩ 换行\n只针对当前页；留空时自动预测。"
        instruction.editor.placeholder = word ? "例如：精简当前段落，保留数字和专有名词" : "例如：把标题改为市场分析，或添加太阳能电站照片"
        privacy.stringValue = word ? "当前段落、附近上下文和要求会发送给模型。配图时使用主题关键词搜索公开图片。" : "当前页与最近编辑会发送给模型。需要素材时自动联网搜索。"
        for option in [assetsButton, includePage, tabOption] { option.isHidden = word }
        clearPreview()
    }

    func showWordPreview(_ edit: WordTextEdit, paragraph: WordParagraph, summary: String, picture: WordPicture?) {
        if let picture {
            wordScroll.isHidden = true
            previewImage.isHidden = false
            let anchor = String(paragraph.text.dropLast().prefix(42))
            let caption = "插入到「" + anchor + "」之后\n" + picture.metadata.title + " · " + picture.metadata.license
            showPreview(image: picture.image, summary: caption, direct: true, source: picture.metadata.sourceURL)
            return
        }
        previewImage.isHidden = true
        wordScroll.isHidden = false
        let content: NSAttributedString
        let textAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor]
        switch edit.operation {
        case .insertImageAfter: return
        case .setAlignment:
            guard let from = paragraph.alignment, let to = WordAlignment(rawValue: edit.after) else { return }
            let detail = to == .distributed ? "（字间距以 Word 排版为准）" : ""
            let preview = NSMutableAttributedString(string: from.label + " → " + to.label + detail + "\n\n",
                                                    attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor])
            let style = NSMutableParagraphStyle()
            style.alignment = to.previewAlignment
            preview.append(NSAttributedString(string: String(paragraph.text.dropLast()), attributes: [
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
        wordPreview.textStorage?.setAttributedString(content)
        wordPreview.scrollRangeToVisible(NSRange(location: 0, length: 0))
        previewSummary.stringValue = summary
        sourceButton.isHidden = true
        acceptButton.title = "采纳当前建议"
        reviewStack.isHidden = false
        resizeContent(height: 800)
    }

    func setRunning(_ running: Bool, canRetry: Bool, model: String, document: String?) {
        sessionButton.title = running ? "暂停预测" : "开始预测"
        retryButton.isEnabled = canRetry
        connection.stringValue = model + (document.map { " · " + $0 } ?? (hostPicker.selectedSegment == 1 ? " · Word" : " · 等待本地 PPTX"))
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

    func updatePhase(_ value: String) { phaseLabel.stringValue = value }

    func setConnecting(_ connecting: Bool) {
        self.connecting = connecting
        settings.isEnabled = !connecting
        sessionButton.isEnabled = !connecting
        requestButton.isEnabled = !connecting && !applying
        if connecting { retryButton.isEnabled = false }
    }

    @objc private func openSource() {
        if let sourceURL { NSWorkspace.shared.open(sourceURL) }
    }

    private func resizeContent(height: CGFloat) {
        let available = (screen ?? NSScreen.main)?.visibleFrame.height ?? height + 30
        let size = frameRect(forContentRect: NSRect(x: 0, y: 0, width: 560, height: min(height, available - 40))).size
        setFrame(NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    func showPreview(image: NSImage, summary: String, direct: Bool, source: URL?) {
        sourceURL = source.flatMap { $0.scheme == "https" && $0.host == "commons.wikimedia.org" ? $0 : nil }
        sourceButton.isHidden = sourceURL == nil
        resizeContent(height: 834)
        acceptButton.title = direct ? "采纳当前建议" : "另存建议副本…"
        previewImage.image = image
        previewSummary.stringValue = summary
        reviewStack.isHidden = false
        acceptButton.isEnabled = true
        dismissButton.isEnabled = true
    }

    func clearPreview() {
        reviewStack.isHidden = true
        wordScroll.isHidden = true
        wordPreview.string = ""
        previewImage.isHidden = false
        sourceURL = nil
        resizeContent(height: 564)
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

    func update(_ value: String) { state.stringValue = value }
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
