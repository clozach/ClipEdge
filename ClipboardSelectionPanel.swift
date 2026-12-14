import AppKit

final class ClipboardSelectionPanel: ClipboardSurfaceView {
    struct State: Equatable {
        var count = 1
        var titles: [String] = []
        var everyShownMarked = false
        var askingToDelete = false
        var unavailable: [ClipboardBrowserAction: String] = [:]
    }
    var onAction: ((ClipboardBrowserAction) -> Void)?
    private(set) var state = State()
    let keymap: ClipboardKeymap
    static let catalog: [ClipboardBrowserAction] = [.pickUp, .plainPaste, .open, .delete, .markAll]
    let actions: [ClipboardBrowserAction]
    private let heading = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let keys = NSTextField(wrappingLabelWithString: "")
    private var keysHint = ClipboardHint([])
    private let list = NSScrollView()
    private let listText = NSTextView()
    private let buttons: [ClipboardBrowserAction: ClipboardButton]
    private static let listCap: CGFloat = 132
    override var isFlipped: Bool { true }

    var headingText: String { heading.stringValue }
    var detailText: String? { detail.isHidden ? nil : detail.stringValue }
    var keysText: String? { keys.isHidden ? nil : keysHint.plain }
    var listedTitles: String { listText.string }
    var listFrame: NSRect { list.frame }
    var listContentHeight: CGFloat { listHeight(width: list.frame.width) }
    var shownButtons: [(action: ClipboardBrowserAction, title: String, key: String?, enabled: Bool, help: String)] {
        actions.compactMap { action in buttons[action].map { (action, $0.name, $0.shortcutKey?.shown, $0.isEnabled, $0.toolTip ?? "") } }
    }
    func button(_ action: ClipboardBrowserAction) -> NSButton? { buttons[action] }

    init(keymap: ClipboardKeymap) {
        self.keymap = keymap
        actions = Self.catalog.filter { keymap.label($0) != nil }
        var made: [ClipboardBrowserAction: ClipboardButton] = [:]
        for action in actions {
            let button = ClipboardButton("", variant: action == .delete ? .destructive : .plain, action: #selector(pressed(_:)))
            button.refusesFirstResponder = true
            made[action] = button
        }
        buttons = made
        super.init(frame: .zero)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        detail.font = .systemFont(ofSize: 12)
        keys.font = .systemFont(ofSize: 12, weight: .medium)
        keys.textColor = .systemRed
        [heading, detail, keys].forEach { $0.isSelectable = false; addSubview($0) }
        listText.isEditable = false
        listText.isSelectable = false
        listText.isRichText = false
        listText.drawsBackground = false
        listText.textContainerInset = .zero
        listText.textContainer?.lineFragmentPadding = 0
        listText.textContainer?.widthTracksTextView = true
        listText.isVerticallyResizable = true
        listText.isHorizontallyResizable = false
        listText.font = .systemFont(ofSize: 12)
        listText.textColor = .secondaryLabelColor
        listText.setAccessibilityLabel("Selected items")
        list.documentView = listText
        list.hasVerticalScroller = true
        list.autohidesScrollers = true
        list.drawsBackground = false
        addSubview(list)
        for action in actions { buttons[action]?.target = self; buttons[action].map(addSubview) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        show(State())
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func pressed(_ sender: NSButton) {
        guard let action = actions.first(where: { buttons[$0] === sender }) else { return }
        onAction?(action)
    }

    private func name(_ action: ClipboardBrowserAction) -> String {
        switch action {
        case .pickUp: return "Copy as text"
        case .plainPaste: return "Paste as text"
        case .open: return "Open in Preview"
        case .delete: return "Delete \(state.count)…"
        default: return state.everyShownMarked ? "Select none" : "Select all"
        }
    }
    private func help(_ action: ClipboardBrowserAction, _ key: String) -> String {
        switch action {
        case .pickUp: return "Put the selected items' text on the clipboard as one copy, one item per line (\(key))"
        case .plainPaste: return "Paste the selected items' text where you were, one item per line (\(key))"
        case .open: return "Open each selected item in the Preview app (\(key))"
        case .delete: return "Delete the selected items permanently; it asks first (\(key))"
        default: return state.everyShownMarked ? "Unselect every item (\(key))" : "Select every item shown (\(key))"
        }
    }

    func show(_ new: State) {
        state = new
        let deletion = ClipboardDeletion.marked(count: new.count)
        if new.askingToDelete {
            surface = ClipboardSurface(fill: .init(color: .systemRed, opacity: 0.06), rim: .systemRed, radius: 10)
            heading.stringValue = deletion.question
            heading.textColor = .systemRed
            detail.stringValue = deletion.consequence
            keysHint = keymap.key(.delete).map(deletion.keys(confirm:)) ?? ClipboardHint([])
            keys.attributedStringValue = keysHint.attributed(font: keys.font ?? .systemFont(ofSize: 11), color: keys.textColor ?? .secondaryLabelColor)
        } else {
            surface = .card(radius: 10)
            heading.stringValue = "\(new.count) selected"
            heading.textColor = .labelColor
        }
        detail.isHidden = !new.askingToDelete
        keys.isHidden = !new.askingToDelete || keysHint.isEmpty
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.headIndent = 10
        paragraph.paragraphSpacing = 3
        listText.textStorage?.setAttributedString(NSAttributedString(string: new.titles.map { "• \($0)" }.joined(separator: "\n"), attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]))
        list.isHidden = new.titles.isEmpty
        for action in actions {
            guard let button = buttons[action] else { continue }
            let reason = new.unavailable[action]
            button.keyedTitle = keymap.keyed(name(action), action)
            button.isEnabled = reason == nil
            button.toolTip = reason ?? help(action, keymap.label(action) ?? "")
            let spoken = keymap.spoken(action).map { ", \($0)" } ?? ""
            button.setAccessibilityLabel(reason.map { "\(name(action))\(spoken). Unavailable: \($0)" } ?? "\(name(action))\(spoken)")
        }
        setAccessibilityLabel(new.askingToDelete ? ([deletion.question, deletion.consequence] + [keysHint.isEmpty ? nil : keysHint.spoken].compactMap { $0 }).joined(separator: " ") : heading.stringValue)
        needsLayout = true
    }

    private static let inset = ClipboardDesign.groupInset
    private static let rowHeight = ClipboardDesign.Height.control
    private static let gap = ClipboardDesign.Gap.related
    private static let rowGap = ClipboardDesign.Gap.related

    private func rows(width: CGFloat) -> [[(button: NSButton, width: CGFloat)]] {
        var rows: [[(button: NSButton, width: CGFloat)]] = [[]]
        var x = Self.inset
        for action in actions {
            guard let button = buttons[action] else { continue }
            let wanted = ceil(button.intrinsicContentSize.width)
            if x + wanted > width - Self.inset, !rows[rows.count - 1].isEmpty { rows.append([]); x = Self.inset }
            rows[rows.count - 1].append((button, wanted))
            x += wanted + Self.gap
        }
        return rows
    }
    private func labels() -> [NSTextField] { [heading, detail, keys].filter { !$0.isHidden } }
    private func height(_ label: NSTextField, inner: CGFloat) -> CGFloat {
        ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: inner, height: 10_000)).height ?? 18)
    }

    private func listHeight(width: CGFloat) -> CGFloat {
        guard !list.isHidden, let words = listText.textStorage, words.length > 0 else { return 0 }
        return ceil(words.boundingRect(with: NSSize(width: max(1, width), height: .greatestFiniteMagnitude),
                                       options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
    }
    private func listRoom(inner: CGFloat) -> CGFloat {
        list.isHidden ? 0 : min(Self.listCap, listHeight(width: inner)) + 8
    }

    func fittingHeight(width: CGFloat) -> CGFloat {
        let inner = width - Self.inset * 2
        let words = labels().reduce(CGFloat(12)) { $0 + height($1, inner: inner) + 8 }
        let count = CGFloat(rows(width: width).count)
        return words + listRoom(inner: inner) + 4 + count * Self.rowHeight + max(0, count - 1) * Self.rowGap + Self.inset
    }

    override func layout() {
        super.layout()
        let inner = bounds.width - Self.inset * 2
        var y: CGFloat = 12
        for label in labels() {
            label.frame = NSRect(x: Self.inset, y: y, width: inner, height: height(label, inner: inner))
            y = label.frame.maxY + 8
        }
        if !list.isHidden {
            let room = listRoom(inner: inner) - 8
            list.frame = NSRect(x: Self.inset, y: y, width: inner, height: room)
            listText.frame = NSRect(x: 0, y: 0, width: list.contentSize.width, height: max(room, listHeight(width: list.contentSize.width)))
            y = list.frame.maxY + 8
        }
        y += 4
        for row in rows(width: bounds.width) {
            var x = Self.inset
            for (button, width) in row {
                button.frame = NSRect(x: x, y: y, width: width, height: Self.rowHeight)
                x = button.frame.maxX + Self.gap
            }
            y += Self.rowHeight + Self.rowGap
        }
    }
}

final class ClipboardSelectionPopover {
    let view: ClipboardSelectionPanel
    private let host: ClipboardDrawerSidePanel
    static let width: CGFloat = 280
    var isVisible: Bool { host.isVisible }
    var textScale: () -> CGFloat { get { host.textScale } set { host.textScale = newValue } }
    var frame: NSRect { host.frame }
    var window: NSWindow { host.window }

    init(keymap: ClipboardKeymap, panel suppliedPanel: NSPanel? = nil) {
        view = ClipboardSelectionPanel(keymap: keymap)
        host = ClipboardDrawerSidePanel(title: "ClipEdge Selection", content: view, keyboard: .leaves, panel: suppliedPanel)
    }

    func show(_ state: ClipboardSelectionPanel.State, place: (NSSize) -> NSRect) {
        view.show(state)
        self.place(place)
    }

    func place(_ place: (NSSize) -> NSRect) {
        host.show(at: place(host.scaled(NSSize(width: Self.width, height: view.fittingHeight(width: Self.width)))), keyboardOn: nil)
    }

    func close() { host.close() }
}
