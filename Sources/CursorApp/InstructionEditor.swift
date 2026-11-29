import AppKit

/// A plain-text, multiline request editor with explicit submission.
final class InstructionTextView: NSTextView {
    var onChange: (() -> Void)?
    var onSubmit: (() -> Void)?
    var placeholder = "例如：把标题改为市场分析，或添加太阳能电站照片"

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty else { return }
        let inset = textContainerInset
        let padding = textContainer?.lineFragmentPadding ?? 0
        (placeholder as NSString).draw(in: NSRect(x: inset.width + padding, y: inset.height,
            width: bounds.width - 2 * (inset.width + padding), height: bounds.height - 2 * inset.height),
            withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 13),
                             .foregroundColor: NSColor.placeholderTextColor])
    }

    override func didChangeText() {
        super.didChangeText()
        onChange?()
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76),
           event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           !hasMarkedText() {
            onSubmit?()
            return
        }
        super.keyDown(with: event)
    }

    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(self) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(self) }
}

final class InstructionEditor: NSScrollView {
    let editor = InstructionTextView()

    init(onSubmit: @escaping () -> Void) {
        super.init(frame: .zero)
        borderType = .noBorder
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.masksToBounds = true
        hasVerticalScroller = true
        autohidesScrollers = true
        editor.onSubmit = onSubmit
        editor.font = .systemFont(ofSize: 13)
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.textContainerInset = NSSize(width: 6, height: 6)
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.minSize = NSSize(width: 0, height: 78)
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = NSSize(width: 512, height: CGFloat.greatestFiniteMagnitude)
        editor.setAccessibilityLabel("本次修改要求")
        documentView = editor
        heightAnchor.constraint(equalToConstant: 82).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var text: String {
        get { editor.string.trimmingCharacters(in: .whitespacesAndNewlines) }
        set {
            editor.string = newValue
            editor.onChange?()
            editor.needsDisplay = true
            editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
        }
    }
}
