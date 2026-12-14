import AppKit

enum ClipboardKeyboardHome {
    case tiles, search
}

enum ClipboardTabTooltips {
    case keys, none
}

final class ClipboardTabBar: NSSegmentedControl, ClipboardTipSource {
    var onChange: (() -> Void)?
    let titles: [ClipboardKeyedTitle]
    static let padding: CGFloat = 7
    private(set) var hoveredSegment: Int?
    private var hoverArea: NSTrackingArea?
    var tab: ClipboardBrowserTab {
        get { ClipboardBrowserTab(rawValue: selectedSegment) ?? .all }
        set { selectedSegment = newValue.rawValue }
    }

    init(keymap: ClipboardKeymap, home: ClipboardKeyboardHome, tooltips: ClipboardTabTooltips) {
        titles = ClipboardBrowserTab.allCases.map { keymap.keyed($0.title, .tab($0)) }
        super.init(frame: .zero)
        controlSize = .large
        segmentCount = titles.count
        trackingMode = .selectOne
        for tab in ClipboardBrowserTab.allCases {
            setLabel(titles[tab.rawValue].name, forSegment: tab.rawValue)
            if tooltips == .keys { setToolTip(keymap.help(tab.title, .tab(tab)), forSegment: tab.rawValue) }
        }
        fill(width: 0)
        tab = .all
        setAccessibilityLabel("Clipboard view")
        refusesFirstResponder = home == .search
        target = self
        action = #selector(chose)
        sizeToFit()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    @objc private func chose() { onChange?() }

    // Spec: design-system.md § Tabs; checks: tests/BrowserTests.swift testTabLabels.
    private lazy var segmentElements = titles.indices.map { ClipboardTabSegmentElement(bar: self, segment: $0) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .radioGroup }
    override func accessibilityChildren() -> [Any]? { segmentElements }
    override var accessibilityFocusedUIElement: Any? { segmentElements[max(0, min(selectedSegment, segmentElements.count - 1))] }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        guard let window else { return self }
        let local = convert(window.convertPoint(fromScreen: point), from: nil)
        return segment(at: local).map { segmentElements[$0] } ?? self
    }
    func press(segment: Int) -> Bool {
        guard titles.indices.contains(segment), isEnabled, isEnabled(forSegment: segment) else { return false }
        selectedSegment = segment
        return sendAction(action, to: target)
    }

    var naturalWidth: CGFloat { naturalWidths.reduce(0, +) + chrome }
    func naturalWidth(of segment: Int) -> CGFloat { naturalWidths[segment] }
    private var naturalWidths: [CGFloat] {
        let font = self.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        return titles.map { ceil(($0.name as NSString).size(withAttributes: [.font: font]).width) + 2 * Self.padding }
    }
    var chrome: CGFloat {
        let segments = (0..<segmentCount).map { width(forSegment: $0) }.reduce(0, +)
        return max(0, ceil(fittingSize.width - segments))
    }

    func fill(width: CGFloat) {
        let natural = naturalWidths
        for (segment, own) in natural.enumerated() { setWidth(own, forSegment: segment) }
        let room = width - natural.reduce(0, +) - chrome
        let share = max(0, floor(room / CGFloat(max(1, natural.count))))
        for (segment, own) in natural.enumerated() { setWidth(own + share, forSegment: segment) }
    }

    func segmentRect(_ segment: Int) -> NSRect {
        let widths = (0..<segmentCount).map { width(forSegment: $0) }
        let total = widths.reduce(0, +)
        guard widths.indices.contains(segment), total > 0 else { return .zero }
        let scale = bounds.width / total
        let x = widths[..<segment].reduce(0, +) * scale
        return NSRect(x: x, y: bounds.minY, width: widths[segment] * scale, height: bounds.height)
    }
    func segment(at point: NSPoint) -> Int? {
        (0..<segmentCount).first { segmentRect($0).contains(point) }
    }

    var shortcutTips: [ClipboardTipAnchor] {
        titles.enumerated().compactMap { index, title in title.key.map { ClipboardTipAnchor(rect: segmentRect(index), key: $0) } }
    }
    var tipsShareRow: Bool { true }
    var hoverTips: [ClipboardTipAnchor] {
        guard let hoveredSegment, titles.indices.contains(hoveredSegment), let key = titles[hoveredSegment].key else { return [] }
        return [ClipboardTipAnchor(rect: segmentRect(hoveredSegment), key: key)]
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverArea.map(removeTrackingArea)
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseEntered(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hover(at: nil) }
    func hover(at point: NSPoint?) {
        let segment = point.flatMap(segment(at:))
        guard segment != hoveredSegment else { return }
        hoveredSegment = segment
        if segment == nil { ClipboardShortcutTips.shared.unhover(self) } else { ClipboardShortcutTips.shared.hover(self) }
    }
}

final class ClipboardTabSegmentElement: NSAccessibilityElement {
    private weak var bar: ClipboardTabBar?
    let segment: Int
    init(bar: ClipboardTabBar, segment: Int) {
        self.bar = bar
        self.segment = segment
        super.init()
        setAccessibilityRole(.radioButton)
        setAccessibilityParent(bar)
    }
    override func accessibilityLabel() -> String? { bar?.titles[segment].spoken }
    override func accessibilityValue() -> Any? { NSNumber(value: isAccessibilitySelected() ? 1 : 0) }
    override func isAccessibilitySelected() -> Bool { bar?.selectedSegment == segment }
    override func isAccessibilityFocused() -> Bool { isAccessibilitySelected() && bar?.window?.firstResponder === bar }
    override func isAccessibilityEnabled() -> Bool { bar.map { $0.isEnabled && $0.isEnabled(forSegment: segment) } ?? false }
    override func accessibilityFrame() -> NSRect {
        guard let bar, bar.window != nil else { return .zero }
        return NSAccessibility.screenRect(fromView: bar, rect: bar.segmentRect(segment))
    }
    override func accessibilityPerformPress() -> Bool { bar?.press(segment: segment) ?? false }
}

final class ClipboardSearchField: NSSearchField, NSSearchFieldDelegate, ClipboardTipSource {
    var onChange: (() -> Void)?
    private var reported = ""
    private(set) var findKey: ClipboardKeyLabel?
    private var hoverArea: NSTrackingArea?
    private(set) var placeholderHint = ClipboardHint([])
    private var fullPlaceholder = NSAttributedString(string: "")
    private var compactPlaceholder = NSAttributedString(string: "")

    init(keymap: ClipboardKeymap, home: ClipboardKeyboardHome) {
        super.init(frame: .zero)
        findKey = keymap.key(.find)
        let hintFont = font ?? .systemFont(ofSize: NSFont.systemFontSize)
        placeholderHint = "Search clipboard and image text"
        fullPlaceholder = placeholderHint.attributed(font: hintFont, color: .placeholderTextColor)
        compactPlaceholder = ClipboardHint("Search").attributed(font: hintFont, color: .placeholderTextColor)
        placeholderAttributedString = fullPlaceholder
        toolTip = findKey.map { "Search clipboard and image text (\($0.spoken))" } ?? "Search clipboard and image text"
        setAccessibilityLabel(ClipboardKeyedTitle(name: "Search clipboard and image text", key: findKey).spoken)
        sendsSearchStringImmediately = true
        if home == .search { focusRingType = .none }
        delegate = self
        target = self
        action = #selector(changed)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func fitPlaceholder() {
        guard let cell = cell as? NSSearchFieldCell else { return }
        let tip = findKey.map { ClipboardTipDrawing.size($0.shown).width + 2 * ClipboardDesign.Gap.tip } ?? 0
        let room = cell.searchTextRect(forBounds: bounds).width - tip
        let hint = fullPlaceholder.size().width <= room ? fullPlaceholder : compactPlaceholder
        if placeholderAttributedString != hint { placeholderAttributedString = hint }
    }
    var shortcutTips: [ClipboardTipAnchor] {
        findKey.map { [ClipboardTipAnchor(rect: bounds, key: $0, inside: (cell as? NSSearchFieldCell)?.searchTextRect(forBounds: bounds))] } ?? []
    }
    var hoverTips: [ClipboardTipAnchor] { shortcutTips }
    var tipKind: ClipboardTipKind { .field }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverArea.map(removeTrackingArea)
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if event.trackingArea === hoverArea { ClipboardShortcutTips.shared.hover(self) }
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if event.trackingArea === hoverArea { ClipboardShortcutTips.shared.unhover(self) }
    }
    func controlTextDidChange(_ obj: Notification) { report() }
    @objc private func changed() { report() }
    private func report() {
        guard stringValue != reported else { return }
        reported = stringValue
        onChange?()
    }

    func focus(selectingAll: Bool) {
        window?.makeFirstResponder(self)
        let length = stringValue.utf16.count
        currentEditor()?.selectedRange = selectingAll ? NSRange(location: 0, length: length) : NSRange(location: length, length: 0)
    }

    func clear(undo: UndoManager?) {
        if let editor = currentEditor() as? NSTextView {
            editor.unmarkText()
            editor.string = ""
            editor.setSelectedRange(NSRange(location: 0, length: 0))
        }
        stringValue = ""
        reported = ""
        undo?.removeAllActions()
    }
}

final class ClipboardSelectButton: ClipboardButton {
    private let keymap: ClipboardKeymap
    var onPress: (() -> Void)?
    private(set) var preferredWidth: CGFloat = 0

    init(keymap: ClipboardKeymap, home: ClipboardKeyboardHome) {
        self.keymap = keymap
        super.init(frame: .zero)
        refusesFirstResponder = home == .search
        target = self
        action = #selector(pressed)
        preferredWidth = width(fitting: [Self.name(false), Self.name(true)])
        reflect(.off)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private static func name(_ on: Bool) -> String { on ? "Done" : "Select" }

    func reflect(_ marking: ClipboardMarking) {
        keyedTitle = keymap.keyed(Self.name(marking.isOn), .selecting)
        toolTip = keymap.help(marking.isOn ? "Done selecting" : "Select several items", .selecting)
    }
    @objc private func pressed() { onPress?() }
}

enum ClipboardIndexingPlacement {
    case ownLabel, appendedToCount
}

final class ClipboardCountLine {
    let count = ClipboardCountLabel(labelWithString: "")
    let note = NSTextField(labelWithString: "")
    let queryNote = NSTextField(labelWithString: "")
    let empty = NSTextField(wrappingLabelWithString: "Copy something to begin")
    let storage = ClipboardStorageWarning()
    var storageWidth: CGFloat { storage.isHidden ? 0 : ClipboardStorageWarning.side + 4 }
    let placement: ClipboardIndexingPlacement
    var resting: (text: ClipboardHint, help: String?) = (ClipboardHint([]), nil)
    var restingCompact: ClipboardHint?
    var noteText: String { noteHint.plain }
    private var noteHint = ClipboardHint([])
    private var showsResting = false

    init(placement: ClipboardIndexingPlacement) {
        self.placement = placement
        count.font = .systemFont(ofSize: 11)
        count.textColor = .secondaryLabelColor
        count.usesSingleLineMode = false
        count.cell?.wraps = true
        count.lineBreakMode = .byWordWrapping
        count.maximumNumberOfLines = 2
        note.font = .systemFont(ofSize: 11, weight: .medium)
        note.textColor = .secondaryLabelColor
        note.usesSingleLineMode = false
        note.cell?.wraps = true
        note.lineBreakMode = .byWordWrapping
        note.maximumNumberOfLines = 0
        queryNote.isHidden = true
        queryNote.font = .systemFont(ofSize: 11, weight: .semibold)
        queryNote.textColor = .controlAccentColor
        queryNote.lineBreakMode = .byTruncatingTail
        empty.alignment = .center
        empty.textColor = .secondaryLabelColor
        empty.isSelectable = false
    }

    private func showNote(_ hint: ClipboardHint) {
        noteHint = hint
        note.attributedStringValue = hint.attributed(font: note.font!, color: .secondaryLabelColor)
        note.setAccessibilityLabel(hint.spoken)
    }

    func fitNote(width: CGFloat) {
        guard showsResting, let compact = restingCompact else { return }
        let fits = resting.text.attributed(font: note.font!, color: .secondaryLabelColor).size().width <= width - 4
        let hint = fits ? resting.text : compact
        if hint != noteHint { showNote(hint) }
    }

    func show(_ shown: Int, of entries: [ClipboardEntry], query: String = "") {
        let indexing = ClipboardIndexingNote(entries)
        let items = "\(shown) of \(entries.count) items"
        let words = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let filtered = !words.isEmpty
        let short = words.count > 28 ? String(words.prefix(27)) + "…" : words
        let search = "Search: “\(short)”"
        let full = "Search: “\(words)”"
        switch placement {
        case .ownLabel:
            count.stringValue = items
            showsResting = indexing == nil
            showNote(indexing.map { ClipboardHint($0.text) } ?? resting.text)
            note.toolTip = indexing?.help ?? resting.help
            note.isHidden = filtered
            queryNote.isHidden = !filtered
            queryNote.stringValue = search
            queryNote.setAccessibilityLabel(full)
            queryNote.toolTip = full
        case .appendedToCount:
            let counts = [items] + (indexing.map { [$0.text] } ?? [])
            count.stringValue = ((filtered ? [search] : []) + counts).joined(separator: " · ")
            count.textColor = filtered ? .controlAccentColor : .secondaryLabelColor
            count.toolTip = filtered ? ([full] + counts).joined(separator: " · ") : indexing?.help
        }
        count.setAccessibilityLabel(filtered ? "\(full), \(items)" : count.stringValue)
        empty.stringValue = filtered ? "No matches for “\(short)”" : entries.isEmpty ? "Copy something to begin" : "No matching items"
        empty.setAccessibilityLabel(filtered ? "No matches for “\(words)”" : empty.stringValue)
        empty.isHidden = shown > 0
    }
}

enum ClipboardDeletion {
    case one
    case marked(count: Int)
    case all(count: Int)

    var question: String {
        switch self {
        case .one: return "Delete permanently?"
        case .marked(let count): return count == 1 ? "Delete 1 item permanently?" : "Delete \(count) items permanently?"
        case .all(let count): return count == 1 ? "Delete the one clipboard item?" : "Delete all \(count) clipboard items?"
        }
    }
    var consequence: String {
        switch self {
        case .one: return "🚨 This removes the item from ClipEdge, its saved history and preview copies. If it is on the clipboard, that is cleared too. Original files stay where they are. This cannot be undone."
        case .marked(let count) where count == 1: return "🚨 This removes the selected item from ClipEdge, its saved history and preview copies. If it is on the clipboard, that is cleared too. Original files stay where they are. This cannot be undone."
        case .marked: return "🚨 This removes the selected items from ClipEdge, their saved history and preview copies, and nothing else. If one of them is on the clipboard, that is cleared too. Original files stay where they are. This cannot be undone."
        case .all: return "🚨 This removes every item in ClipEdge's history, not only the ones shown, with its saved copies and preview files. It cannot be undone. Original files stay where they are. If the clipboard holds an item from the history, it is cleared too."
        }
    }
    func keys(confirm: ClipboardKeyLabel) -> ClipboardHint {
        ClipboardHint([.key(confirm), .words(" again deletes")])
    }
}

enum ClipboardIndexingNote: Equatable {
    case reading, failed(String)
    init?(_ entries: [ClipboardEntry]) {
        if entries.contains(where: { if case .pending = $0.searchIndex { return true }; return false }) { self = .reading; return }
        guard let message = entries.compactMap({ entry -> String? in
            if case .failed(let message) = entry.searchIndex { return message }; return nil
        }).first else { return nil }
        self = .failed(message)
    }
    var text: String { self == .reading ? "Reading image text…" : "Some image text is unavailable" }
    var help: String? { if case .failed(let message) = self { return message }; return nil }
}
