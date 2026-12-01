import AppKit

/// A Word review is readable without moving the insertion point or activating Office Cursor.
final class WordReviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    let confirm = NSButton()
    private let scroll = NSScrollView()
    private let text = NSTextView()
    private let photo = NSImageView()
    private let source = NSButton()
    private var sourceURL: URL?
    private var imageHeight: NSLayoutConstraint!

    init(owner: NSObject, accept: Selector, dismiss: Selector) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 190),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Office Cursor · Word 建议"
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        let surface = NSVisualEffectView()
        surface.material = .popover
        surface.state = .active
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 12
        contentView = surface
        text.drawsBackground = false
        text.isEditable = false
        text.isSelectable = false
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = text
        photo.imageScaling = .scaleProportionallyUpOrDown
        confirm.target = owner
        confirm.action = accept
        let skip = NSButton(title: "换一条", target: owner, action: dismiss)
        source.title = "素材来源"
        source.target = self
        source.action = #selector(openSource)
        source.isHidden = true
        let actions = NSStackView(views: [source, confirm, skip])
        for view in [photo as NSView, scroll, actions] {
            surface.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        imageHeight = photo.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            photo.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 10),
            photo.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -10),
            photo.topAnchor.constraint(equalTo: surface.topAnchor, constant: 8), imageHeight,
            scroll.leadingAnchor.constraint(equalTo: photo.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: photo.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: photo.bottomAnchor, constant: 4),
            scroll.bottomAnchor.constraint(equalTo: actions.topAnchor, constant: -6),
            actions.trailingAnchor.constraint(equalTo: photo.trailingAnchor), actions.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -8)
        ])
    }

    @objc private func openSource() {
        if let sourceURL { NSWorkspace.shared.open(sourceURL) }
    }

    func load(_ content: NSAttributedString, image: NSImage?, sourceURL: URL?) {
        self.sourceURL = sourceURL?.scheme == "https" && sourceURL?.host == "commons.wikimedia.org" ? sourceURL : nil
        source.isHidden = self.sourceURL == nil
        photo.image = image
        imageHeight.constant = image == nil ? 0 : 80
        text.textStorage?.setAttributedString(content)
        text.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    func position(in window: NSRect) -> Bool {
        let display = NSScreen.screens.max {
            let a = $0.visibleFrame.intersection(window), b = $1.visibleFrame.intersection(window)
            return a.width * a.height < b.width * b.height
        }
        guard let rect = PreviewPlacement.lowerLeft(window: window, aspect: photo.image == nil ? 1.9 : 1.45,
                                                     display: display?.visibleFrame), rect.height >= 105 else { return false }
        if frame != rect { setFrame(rect, display: true) }
        return true
    }
}

/// Watch only an explicitly started Word session while Word is in front.
/// Event counters detect activity without reading keystrokes or installing a keyboard tap.
final class WordInlineReview {
    let session: WordSession
    let panel: WordReviewPanel
    private lazy var hotkey = AcceptShortcut { [weak self] in self?.acceptVisible() }
    private var timer: Timer?
    private var backgroundTimer: Timer?
    private var hasPreview = false
    private var validated = false
    private var checking = false
    private var generation = 0
    private var windowID: CGWindowID?
    private var input: [UInt32] = []
    private var settleAt: TimeInterval = 0
    private var nextRecheck: TimeInterval = 0
    private var expiresAt: TimeInterval = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var editor: NSRunningApplication? {
        let app = NSWorkspace.shared.frontmostApplication
        return app?.bundleIdentifier?.lowercased() == "com.microsoft.word" ? app : nil
    }

    init(session: WordSession, panel: WordReviewPanel) {
        self.session = session
        self.panel = panel
    }

    func configure(content: NSAttributedString?, image: NSImage? = nil, sourceURL: URL? = nil) {
        hide()
        hasPreview = content != nil
        if let content { panel.load(content, image: image, sourceURL: sourceURL) }
        focusChanged()
    }

    private func hide() {
        generation += 1
        validated = false
        checking = false
        expiresAt = 0
        if panel.isVisible { panel.orderOut(nil) }
        hotkey.disable()
    }

    private func activity() -> [UInt32] {
        [CGEventType.keyDown, .leftMouseDown, .rightMouseDown].map {
            CGEventSource.counterForEventType(.combinedSessionState, eventType: $0)
        }
    }

    func focusChanged() {
        if session.active && editor == nil {
            if backgroundTimer == nil {
                backgroundTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
                    guard let self, self.editor == nil, self.session.canRecheck else { return }
                    self.session.recheck(whileCurrent: { [weak self] in self?.editor == nil }) { _ in }
                }
                backgroundTimer?.tolerance = 0.5
            }
        } else {
            backgroundTimer?.invalidate()
            backgroundTimer = nil
        }
        guard session.active, editor != nil else {
            timer?.invalidate()
            timer = nil
            hide()
            windowID = nil
            return
        }
        guard timer == nil else { return }
        input = activity()
        settleAt = now + 0.25
        timer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in self?.tick() }
        timer?.tolerance = 0.025
    }

    private func tick() {
        guard let editor, session.active else { focusChanged(); return }
        let events = activity()
        if events != input {
            input = events
            hide()
            settleAt = now + 0.65
        }
        guard !session.writing, now >= settleAt, !checking else { return }
        // Paste, dictation and native formatting can change Word without a HID event.
        // Reconcile those changes while the explicitly enabled document is foreground.
        if validated && now >= nextRecheck { validated = false }
        guard hasPreview || (!validated && session.canRecheck) else { return }
        guard let window = PowerPointWindow.front(of: editor) else { hide(); windowID = nil; return }
        if window.id != windowID {
            hide()
            windowID = window.id
        }
        if !validated {
            let revision = generation
            checking = true
            session.recheck(whileCurrent: { [weak self] in
                guard let self else { return false }
                return self.generation == revision && self.editor != nil
            }) { [weak self] unchanged in
                guard let self, self.generation == revision else { return }
                self.checking = false
                self.validated = unchanged
                self.nextRecheck = self.now + 4
            }
            return
        }
        guard hasPreview else { return }
        guard panel.position(in: window.frame) else { hide(); return }
        if !panel.isVisible {
            let shortcut = hotkey.registerPreferred(useTab: AcceptShortcut.prefersTab)
            panel.confirm.title = shortcut.map { "采纳  " + $0 } ?? "采纳"
            panel.orderFrontRegardless()
            expiresAt = now + 15
        } else if now >= expiresAt {
            session.dismiss()
        }
    }

    func shortcutChanged() { hide() }

    func acceptVisible() {
        guard panel.isVisible, let editor, let window = PowerPointWindow.front(of: editor),
              window.id == windowID else { hide(); return }
        session.accept()
    }
}
