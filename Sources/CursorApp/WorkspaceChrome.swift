import AppKit

enum WorkspacePage: Int, CaseIterable {
    case editor, general, configuration
    var title: String { ["编辑工作区", "通用", "应用配置"][rawValue] }
    var symbol: String { ["square.and.pencil", "slider.horizontal.3", "folder"][rawValue] }
}

enum WorkspaceTheme {
    static let labels = ["跟随系统", "浅色", "深色"]
    static var selection: Int {
        let value = UserDefaults.standard.object(forKey: "workspaceAppearance") as? Int ?? 2
        return labels.indices.contains(value) ? value : 2
    }
    static func apply(_ index: Int) {
        switch index {
        case 1: NSApp.appearance = NSAppearance(named: .aqua)
        case 2: NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
    static func color(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }
    static let canvas = color(light: 0xf7f7f9, dark: 0x1d1d20)
    static let rail = color(light: 0xeeeeF1, dark: 0x171719)
    static let card = color(light: 0xffffff, dark: 0x2d2d33)
    static let line = color(light: 0xdcdce1, dark: 0x404047)
}

private final class Surface: NSView {
    let fill: NSColor, radius: CGFloat
    init(_ fill: NSColor, radius: CGFloat = 0) {
        self.fill = fill
        self.radius = radius
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        fill.setFill()
        path.fill()
        if radius > 0 {
            WorkspaceTheme.line.setStroke()
            path.stroke()
        }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
}

enum WorkspaceLayout {
    static func label(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        return field
    }
    static func pin(_ child: NSView, to parent: NSView, x: CGFloat = 0, y: CGFloat = 0) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: x),
                                     child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -x),
                                     child.topAnchor.constraint(equalTo: parent.topAnchor, constant: y),
                                     child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -y)])
    }
    static func column(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }
    static func rule() -> NSBox {
        let line = NSBox()
        line.boxType = .separator
        return line
    }
    static func card(_ rows: [NSView]) -> NSView {
        let surface = Surface(WorkspaceTheme.card, radius: 10)
        let stack = column([], spacing: 0)
        pin(stack, to: surface, x: 16, y: 4)
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let divider = rule()
                stack.addArrangedSubview(divider)
                divider.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            let wrapper = NSView()
            pin(row, to: wrapper, y: 12)
            stack.addArrangedSubview(wrapper)
            wrapper.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return surface
    }
    static func row(_ title: String, _ control: NSView) -> NSStackView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        return NSStackView(views: [label(title, 13, .medium), spacer, control])
    }
    static func page(_ items: [NSView]) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let container = Surface(WorkspaceTheme.canvas)
        container.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = container
        let stack = column(items, spacing: 14)
        pin(stack, to: container, x: 28, y: 26)
        container.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true
        for view in items { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return scroll
    }
}

private final class RailButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        if state == .on {
            WorkspaceTheme.card.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        }
        super.draw(dirtyRect)
    }
}

final class WorkspaceChrome: NSView {
    private let heading = WorkspaceLayout.label("", 16, .semibold)
    private let glyph = NSImageView()
    private let body = Surface(WorkspaceTheme.canvas)
    private var buttons: [NSButton] = []
    private let pages: [NSView]
    var onSelect: ((WorkspacePage) -> Void)?
    private(set) var selected = WorkspacePage.editor

    init(pages: [NSView]) {
        self.pages = pages
        super.init(frame: .zero)
        let side = Surface(WorkspaceTheme.rail)
        let split = WorkspaceLayout.rule()
        let main = Surface(WorkspaceTheme.canvas)
        for view in [side, split, main] { addSubview(view); view.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([side.leadingAnchor.constraint(equalTo: leadingAnchor), side.topAnchor.constraint(equalTo: topAnchor),
            side.bottomAnchor.constraint(equalTo: bottomAnchor), side.widthAnchor.constraint(equalToConstant: 185),
            split.leadingAnchor.constraint(equalTo: side.trailingAnchor), split.widthAnchor.constraint(equalToConstant: 1),
            split.topAnchor.constraint(equalTo: topAnchor), split.bottomAnchor.constraint(equalTo: bottomAnchor),
            main.leadingAnchor.constraint(equalTo: split.trailingAnchor), main.trailingAnchor.constraint(equalTo: trailingAnchor),
            main.topAnchor.constraint(equalTo: topAnchor), main.bottomAnchor.constraint(equalTo: bottomAnchor)])
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.widthAnchor.constraint(equalToConstant: 25).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 25).isActive = true
        let brand = NSStackView(views: [icon, WorkspaceLayout.label("Office Cursor", 15, .semibold)])
        let nav = WorkspaceLayout.column([brand], spacing: 5)
        nav.setCustomSpacing(25, after: brand)
        side.addSubview(nav)
        nav.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([nav.topAnchor.constraint(equalTo: side.topAnchor, constant: 44),
            nav.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 10), nav.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -10)])
        for page in WorkspacePage.allCases {
            if page == .general {
                let title = WorkspaceLayout.label("设置", 11, .medium)
                title.textColor = .secondaryLabelColor
                nav.addArrangedSubview(title)
            }
            let button = RailButton(title: "  " + page.title, target: self, action: #selector(navigate(_:)))
            button.tag = page.rawValue
            button.isBordered = false
            button.alignment = .left
            button.font = .systemFont(ofSize: 13, weight: .medium)
            button.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel(page.title)
            nav.addArrangedSubview(button)
            NSLayoutConstraint.activate([button.widthAnchor.constraint(equalTo: nav.widthAnchor), button.heightAnchor.constraint(equalToConstant: 32)])
            if page == .editor { nav.setCustomSpacing(22, after: button) }
            buttons.append(button)
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let footer = WorkspaceLayout.label("Office Cursor  v" + version + " · " + build, 11)
        footer.textColor = .secondaryLabelColor
        side.addSubview(footer)
        footer.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([footer.leadingAnchor.constraint(equalTo: side.leadingAnchor, constant: 14), footer.bottomAnchor.constraint(equalTo: side.bottomAnchor, constant: -16)])
        let header = NSStackView(views: [glyph, heading])
        let rule = WorkspaceLayout.rule()
        for view in [header, rule, body] { main.addSubview(view); view.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([header.leadingAnchor.constraint(equalTo: main.leadingAnchor, constant: 24), header.topAnchor.constraint(equalTo: main.topAnchor, constant: 18),
            rule.topAnchor.constraint(equalTo: main.topAnchor, constant: 53), rule.leadingAnchor.constraint(equalTo: main.leadingAnchor), rule.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            body.topAnchor.constraint(equalTo: rule.bottomAnchor), body.leadingAnchor.constraint(equalTo: main.leadingAnchor), body.trailingAnchor.constraint(equalTo: main.trailingAnchor), body.bottomAnchor.constraint(equalTo: main.bottomAnchor)])
        for page in pages { WorkspaceLayout.pin(page, to: body) }
        select(.editor)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    @objc private func navigate(_ sender: NSButton) {
        if let page = WorkspacePage(rawValue: sender.tag) { select(page) }
    }
    func select(_ page: WorkspacePage) {
        selected = page
        heading.stringValue = page.title
        glyph.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)
        for (index, view) in pages.enumerated() {
            view.isHidden = index != page.rawValue
            buttons[index].state = view.isHidden ? .off : .on
            buttons[index].needsDisplay = true
        }
        onSelect?(page)
    }
}
