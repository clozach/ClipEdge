import AppKit

final class ClipboardRawDataView: ClipboardSurfaceView, ClipboardFlipFace {
    typealias Keys = (Int) -> ClipboardKeyLabel?
    static let optionDigits: Keys = { number in
        (1...9).contains(number) ? ClipboardKeyLabel(shown: "⌥\(number)", spoken: "Option-\(number)") : nil
    }
    static let contentFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    static let batch = 24

    enum Direction { case up, down }

    var onCopy: ((ClipboardRawData.Flavor) -> Void)?
    private(set) var raw: ClipboardRawData?
    private(set) var entryID: UUID?
    private(set) var copiedNumber: Int?

    var copier: (ClipboardRawCopy) -> Bool
    var returnKeyboard: () -> Void = {}
    var onKeyboardChange: (() -> Void)?
    private let keys: Keys
    private let scroll = NSScrollView()
    private let column = Column()
    private let heading = NSTextField(labelWithString: "Raw data")
    private let about = NSTextField(wrappingLabelWithString: "Every flavor this copy holds, as copied. Nothing is rendered: HTML and RTF show as their source.")
    private let guide = NSTextField(wrappingLabelWithString: "")
    private var guideHint: ClipboardHint?
    private let overview = ClipboardRawDataView.textView()
    private var shownOverview: ClipboardRawData.Overview?
    private var parts: [Part] = []
    private var blocks: [Block] { parts.compactMap { if case .flavor(let block) = $0 { return block }; return nil } }
    private var unbuilt: ArraySlice<Planned> = []
    private var unbuiltFlavors = 0
    private let more = NSTextField(wrappingLabelWithString: "")
    private var laidOutWidth: CGFloat = -1
    private var laidOutParts = 0
    private var columnBottom: CGFloat = 0
    private var scrollObserver: NSObjectProtocol?
    private static let inset: CGFloat = 14
    private static let gap: CGFloat = 14
    private static let textInset = NSSize(width: 8, height: 6)
    override var isFlipped: Bool { true }

    init(frame frameRect: NSRect = .zero, keys: @escaping Keys = ClipboardRawDataView.optionDigits, pasteboard: NSPasteboard = .general,
         guide guideHint: ClipboardHint? = nil) {
        self.keys = keys
        copier = { $0.write(to: pasteboard) }
        super.init(frame: frameRect)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        for label in [about, guide, more] {
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
        }
        self.guideHint = guideHint
        guide.attributedStringValue = guideHint?.attributed(font: guide.font ?? .systemFont(ofSize: 11), color: .secondaryLabelColor) ?? NSAttributedString()
        guide.isHidden = guideHint == nil
        more.isHidden = true
        overview.setAccessibilityLabel("Overview")
        overview.onKeyboardChange = { [weak self] in self?.keyboardChanged() }
        overview.textContainerInset = NSSize(width: 0, height: 2)
        scroll.documentView = column
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        [heading, about, guide, overview, more].forEach(column.addSubview)
        addSubview(scroll)
        scroll.contentView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView,
                                                                queue: nil) { [weak self] _ in self?.buildMoreIfNear() }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Raw data")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { scrollObserver.map(NotificationCenter.default.removeObserver) }

    convenience init(keymap: ClipboardKeymap) {
        self.init(frame: .zero, keys: { number in
            keymap.label(.copyFlavor(number)).map { ClipboardKeyLabel(shown: $0, spoken: keymap.spoken(.copyFlavor(number)) ?? $0) }
        }, guide: Self.guide(keymap))
    }

    static func guide(_ keymap: ClipboardKeymap) -> ClipboardHint? {
        let pages = keymap.key(.pageUp).flatMap { up in keymap.key(.pageDown).map { ClipboardHint.key(up) + " " + .key($0) + " scroll" } }
        let parts = [keymap.key(.selectRawText).map { ClipboardHint.key($0) + " selects text, again for the next" }, pages].compactMap { $0 }
        return parts.count < 2 ? nil : ClipboardHint.joined(parts, separator: "  ·  ")
    }

    func show(_ entry: ClipboardEntry?) {
        giveBackKeyboard()
        entryID = entry?.id
        copiedNumber = nil
        parts.forEach { $0.views.forEach { $0.removeFromSuperview() } }
        parts = []
        raw = entry.map(ClipboardRawData.init(entry:))
        shownOverview = raw?.overview
        unbuilt = []
        unbuiltFlavors = 0
        if let raw {
            overview.textStorage?.setAttributedString(Self.overviewText(raw.overview))
            var plan: [Planned] = []
            for item in raw.items {
                if raw.items.count > 1 { plan.append(.itemHeading(item.number, of: raw.items.count)) }
                plan += item.flavors.map(Planned.flavor)
            }
            unbuilt = plan[...]
            unbuiltFlavors = raw.overview.flavorCount
            buildBatch()
            setAccessibilityLabel("Raw data: \(raw.overview.title)")
        } else {
            overview.string = ""
            more.isHidden = true
            setAccessibilityLabel("Raw data")
        }
        laidOutWidth = -1
        needsLayout = true
        column.scroll(.zero)
    }

    func keepShowing(_ entry: ClipboardEntry?) {
        guard let entry, entry.id == entryID, raw != nil else {
            if entry != nil || entryID != nil || raw != nil { show(entry) }
            return
        }
        let now = ClipboardRawData.overview(of: entry)
        guard now != shownOverview else { return }
        shownOverview = now
        overview.textStorage?.setAttributedString(Self.overviewText(now))
        laidOutWidth = -1
        needsLayout = true
    }

    private func buildBatch() {
        var added: [Part] = [], built = 0
        while built < Self.batch, let next = unbuilt.first {
            unbuilt = unbuilt.dropFirst()
            switch next {
            case .itemHeading(let number, let count):
                let label = NSTextField(wrappingLabelWithString: "Item \(number) of \(count)")
                label.font = .systemFont(ofSize: 12, weight: .semibold)
                added.append(.itemHeading(label))
            case .flavor(let flavor):
                added.append(.flavor(makeBlock(flavor)))
                built += 1
            }
        }
        unbuiltFlavors -= built
        parts += added
        added.flatMap(\.views).forEach(column.addSubview)
        more.stringValue = Self.moreText(unbuiltFlavors)
        more.isHidden = unbuiltFlavors == 0
        needsLayout = true
    }
    static func moreText(_ count: Int) -> String {
        "… \(count.formatted()) more flavor\(count == 1 ? "" : "s") below, shown as you scroll."
    }

    private func buildMoreIfNear() {
        guard unbuiltFlavors > 0 else { return }
        let visible = scroll.documentVisibleRect
        guard visible.maxY >= column.frame.height - visible.height else { return }
        buildBatch()
    }

    private func makeBlock(_ flavor: ClipboardRawData.Flavor) -> Block {
        let block = Block(flavor: flavor)
        block.header.attributedStringValue = Self.headerText(flavor)
        block.header.isSelectable = true
        block.button.target = self
        block.button.action = #selector(copyPressed(_:))
        block.button.tag = flavor.number
        block.button.refusesFirstResponder = true
        let key = keys(flavor.number)
        let what: String
        switch flavor.content {
        case .empty: what = "Nothing to copy: this flavor holds no bytes"
        case .text: what = "Copy all of this text, as plain text"
        case .bytes: what = "Copy these bytes as \(flavor.type.rawValue)"
        }
        let reach = key.map { " (\($0.spoken))" } ?? (flavor.number > 9 ? ". Only the first nine flavors have keys." : "")
        block.button.toolTip = what + reach
        block.button.spokenLabel = "\(what), flavor \(flavor.number), \(flavor.type.rawValue)\(reach)"
        block.button.isEnabled = flavor.content != .empty
        block.box.surface = ClipboardSurface(fill: .init(color: .textBackgroundColor), rim: .separatorColor, radius: 6, clips: true)
        block.box.isHidden = flavor.content == .empty
        block.text.setAccessibilityLabel("\(flavor.type.rawValue) content")
        block.text.onKeyboardChange = { [weak self] in self?.keyboardChanged() }
        block.box.addSubview(block.text)
        block.notes.font = .systemFont(ofSize: 11)
        block.notes.textColor = .secondaryLabelColor
        block.notes.stringValue = flavor.notes.joined(separator: "\n")
        block.notes.isHidden = flavor.notes.isEmpty
        if case .text(let text) = flavor.content { block.setContent(text.shown) }
        updateTitle(block)
        return block
    }

    private func updateTitle(_ block: Block) {
        let name = copiedNumber == block.flavor.number ? "Copied" : "Copy"
        block.button.keyedTitle = ClipboardKeyedTitle(name: name, key: keys(block.flavor.number))
    }

    @discardableResult
    func copyFlavor(number: Int) -> Bool {
        guard let flavor = blocks.first(where: { $0.flavor.number == number })?.flavor ?? raw?.flavors.first(where: { $0.number == number }),
              let copy = flavor.copy, copier(copy) else { return false }
        copiedNumber = number
        blocks.forEach(updateTitle)
        laidOutWidth = -1
        needsLayout = true
        let element: NSView = blocks.first { $0.flavor.number == number }?.button ?? self
        NSAccessibility.post(element: element, notification: .announcementRequested,
                             userInfo: [.announcement: "Copied flavor \(number), \(flavor.type.rawValue)",
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
        onCopy?(flavor)
        return true
    }
    @objc private func copyPressed(_ sender: NSButton) { copyFlavor(number: sender.tag) }

    var selectedText: String? {
        guard let text = keyboardText else { return nil }
        let string = text.string as NSString
        let parts = text.selectedRanges.map(\.rangeValue).filter { $0.length > 0 && NSMaxRange($0) <= string.length }
        return parts.isEmpty ? nil : parts.map { string.substring(with: $0) }.joined(separator: "\n")
    }
    func handleEditingKey(_ event: NSEvent) -> Bool {
        guard let text = keyboardText, let command = ClipboardFieldEditing.command(for: event) else { return false }
        switch command {
        case .copy:
            guard let selected = selectedText else { return false }
            _ = copier(.text(selected))
            return true
        case .selectAll:
            text.selectAll(nil)
            return true
        case .cut, .paste, .undo, .redo:
            return false
        }
    }
    var holdsKeyboard: Bool { keyboardText != nil }
    private var keyboardText: NSTextView? {
        guard let text = window?.firstResponder as? NSTextView, text.isDescendant(of: self) else { return nil }
        return text
    }
    func giveBackKeyboard() {
        if holdsKeyboard { returnKeyboard() }
    }
    static func isTextNavigation(_ event: NSEvent) -> Bool { [115, 119, 123, 124, 125, 126].contains(event.keyCode) }

    @discardableResult
    func selectNextText() -> Bool {
        guard raw != nil, let window else { return false }
        layoutSubtreeIfNeeded()
        let stops: [NSTextView] = [overview] + blocks.filter { !$0.box.isHidden }.map(\.text)
        let current = keyboardText.flatMap { text in stops.firstIndex { $0 === text } }
        let next = stops[current.map { ($0 + 1) % stops.count } ?? 0]
        guard window.makeFirstResponder(next) else { return false }
        next.setSelectedRange(NSRange(location: 0, length: 0))
        let region = blocks.first { $0.text === next }.map { $0.header.frame.union($0.box.frame) } ?? heading.frame.union(overview.frame)
        column.scrollToVisible(NSRect(x: region.minX, y: region.minY, width: region.width, height: min(region.height, scroll.contentSize.height)))
        return true
    }

    @discardableResult
    func page(_ direction: Direction) -> Bool {
        guard raw != nil else { return false }
        layoutSubtreeIfNeeded()
        let clip = scroll.contentView
        let height = clip.bounds.height
        let step = max(height - 24, height / 2)
        let limit = max(0, column.frame.height - height)
        let y = min(max(0, clip.bounds.minY + (direction == .down ? step : -step)), limit)
        clip.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(clip)
        return true
    }

    private func keyboardChanged() {
        DispatchQueue.main.async { [weak self] in self?.onKeyboardChange?() }
    }

    func faceWillTurnAway() { giveBackKeyboard() }
    func faceDidTurnAway() { show(nil) }

    struct ShownBlock: Equatable {
        let number: Int
        let header: String
        let button: String
        let help: String
        let isEnabled: Bool
        let content: String?
        let notes: String?
        var key: String? = nil
        var withKey: String { key.map { "\(button) \($0)" } ?? button }
    }
    var shownBlocks: [ShownBlock] {
        blocks.map { block in
            ShownBlock(number: block.flavor.number, header: block.header.stringValue, button: block.button.name,
                       help: block.button.toolTip ?? "", isEnabled: block.button.isEnabled,
                       content: block.box.isHidden ? nil : block.text.string, notes: block.notes.isHidden ? nil : block.notes.stringValue,
                       key: block.button.shortcutKey?.shown)
        }
    }
    var itemHeadings: [String] { parts.compactMap { if case .itemHeading(let label) = $0 { return label.stringValue }; return nil } }
    var overviewText: String { overview.string }
    var overviewView: NSTextView { overview }
    var guideText: String? { guide.isHidden ? nil : guideHint?.plain }
    var moreNote: String? { more.isHidden ? nil : more.stringValue }
    func contentView(of number: Int) -> NSTextView? { blocks.first { $0.flavor.number == number }?.text }
    var caretRect: NSRect? {
        guard let text = keyboardText as? ClipboardReadingTextView, text.selectedRange().length == 0 else { return nil }
        return text.caretRect
    }
    func button(of number: Int) -> ClipboardButton? { blocks.first { $0.flavor.number == number }?.button }
    var documentFrame: NSRect { column.frame }
    var visibleWidth: CGFloat { scroll.contentSize.width }
    var scrollOffset: CGFloat { scroll.contentView.bounds.minY }
    var scrollFrame: NSRect { scroll.frame }

    override func layout() {
        super.layout()
        scroll.frame = NSRect(x: 0, y: Self.inset, width: bounds.width, height: max(0, bounds.height - Self.inset))
        for _ in 0..<2 {
            let width = scroll.contentSize.width
            if width != laidOutWidth { layoutColumn(width: width, from: 0) }
            else if laidOutParts < parts.count { layoutColumn(width: width, from: laidOutParts) }
            else { break }
        }
        while unbuiltFlavors > 0, scroll.contentSize.height > 0, columnBottom < scroll.contentSize.height * 2 {
            buildBatch()
            layoutColumn(width: laidOutWidth, from: laidOutParts)
        }
    }

    private func layoutColumn(width: CGFloat, from start: Int) {
        let inset = Self.inset
        let inner = max(0, width - inset * 2)
        var y: CGFloat
        if start == 0 {
            y = 0
            for label in [heading, about, guide] where !label.isHidden {
                let height = Self.height(of: label, width: inner)
                label.frame = NSRect(x: inset, y: y, width: inner, height: height)
                y += height + 4
            }
            overview.frame = NSRect(x: inset, y: y, width: inner, height: Self.height(of: overview, width: inner))
            y = overview.frame.maxY + Self.gap
        } else {
            y = columnBottom
        }
        for part in parts[start...] {
            switch part {
            case .itemHeading(let label):
                let height = Self.height(of: label, width: inner)
                label.frame = NSRect(x: inset, y: y, width: inner, height: height)
                y += height + 6
            case .flavor(let block):
                y = layout(block, x: inset, y: y, width: inner) + Self.gap
            }
        }
        columnBottom = y
        laidOutParts = parts.count
        laidOutWidth = width
        if !more.isHidden {
            let height = Self.height(of: more, width: inner)
            more.frame = NSRect(x: inset, y: y, width: inner, height: height)
            y += height + Self.gap
        }
        column.frame = NSRect(x: 0, y: 0, width: width, height: max(y - Self.gap + inset, scroll.contentSize.height))
    }

    private func layout(_ block: Block, x: CGFloat, y top: CGFloat, width: CGFloat) -> CGFloat {
        let button = NSSize(width: block.button.width(fitting: ["Copy", "Copied"]), height: ClipboardDesign.Height.control)
        let headerWidth = max(0, width - button.width - ClipboardDesign.Gap.related)
        let headerHeight = Self.height(of: block.header, width: headerWidth)
        let row = max(button.height, headerHeight)
        block.button.frame = NSRect(x: x + width - button.width, y: top, width: button.width, height: button.height)
        block.header.frame = NSRect(x: x, y: top + max(0, (button.height - headerHeight) / 2), width: headerWidth, height: headerHeight)
        var y = top + row + 4
        if !block.box.isHidden {
            if case .bytes(let bytes) = block.flavor.content {
                let perRow = Self.bytesPerRow(fitting: width - Self.textInset.width * 2)
                if perRow != block.bytesPerRow {
                    block.bytesPerRow = perRow
                    block.setContent(bytes.dump(bytesPerRow: perRow))
                }
            }
            let height = Self.height(of: block.text, width: width)
            block.box.frame = NSRect(x: x, y: y, width: width, height: height)
            block.text.frame = block.box.bounds
            y = block.box.frame.maxY + 4
        }
        if !block.notes.isHidden {
            let height = Self.height(of: block.notes, width: width)
            block.notes.frame = NSRect(x: x, y: y, width: width, height: height)
            y += height + 4
        }
        return y - 4
    }

    static func bytesPerRow(fitting width: CGFloat) -> Int {
        let advance = ("0" as NSString).size(withAttributes: [.font: contentFont]).width
        return [16, 8, 4].first { CGFloat(ClipboardRawData.hexLineLength(bytesPerRow: $0)) * advance <= width - 1 } ?? 4
    }

    private static func height(of label: NSTextField, width: CGFloat) -> CGFloat {
        ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 100_000)).height ?? 0)
    }
    private static func height(of text: NSTextView, width: CGFloat) -> CGFloat {
        text.setFrameSize(NSSize(width: width, height: max(1, text.frame.height)))
        guard let layout = text.layoutManager, let container = text.textContainer else { return 0 }
        layout.ensureLayout(for: container)
        return ceil(layout.usedRect(for: container).height + text.textContainerInset.height * 2)
    }

    private static func textView() -> ClipboardReadingTextView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        let text = ClipboardReadingTextView(frame: .zero, textContainer: container)
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.importsGraphics = false
        text.allowsImageEditing = false
        text.isAutomaticLinkDetectionEnabled = false
        text.isAutomaticDataDetectionEnabled = false
        text.usesFontPanel = false
        text.drawsBackground = false
        text.isVerticallyResizable = false
        text.isHorizontallyResizable = false
        text.textContainerInset = textInset
        text.font = contentFont
        text.textColor = .labelColor
        return text
    }

    private static func headerText(_ flavor: ClipboardRawData.Flavor) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let header = NSMutableAttributedString(string: flavor.type.rawValue, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph])
        header.append(NSAttributedString(string: "  " + flavor.details.joined(separator: " · "), attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]))
        return header
    }

    private static func overviewText(_ overview: ClipboardRawData.Overview) -> NSAttributedString {
        let labelFont = NSFont.systemFont(ofSize: 11)
        let rows = overview.rows
        let labelWidth = ceil(rows.map { ($0.label as NSString).size(withAttributes: [.font: labelFont]).width }.max() ?? 0) + 12
        func paragraph(_ wrapping: NSLineBreakMode) -> NSParagraphStyle {
            let paragraph = NSMutableParagraphStyle()
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: labelWidth)]
            paragraph.headIndent = labelWidth
            paragraph.lineBreakMode = wrapping
            paragraph.paragraphSpacing = 2
            return paragraph
        }
        let words = paragraph(.byWordWrapping), code = paragraph(.byCharWrapping)
        let text = NSMutableAttributedString()
        for (index, row) in rows.enumerated() {
            let style = row.isCode ? code : words
            text.append(NSAttributedString(string: row.label + "\t", attributes: [
                .font: labelFont, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style]))
            text.append(NSAttributedString(string: row.value + (index < rows.count - 1 ? "\n" : ""), attributes: [
                .font: row.isCode ? contentFont : NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: style]))
        }
        return text
    }

    private final class Column: NSView {
        override var isFlipped: Bool { true }
    }

    private enum Planned {
        case itemHeading(Int, of: Int)
        case flavor(ClipboardRawData.Flavor)
    }

    private enum Part {
        case itemHeading(NSTextField)
        case flavor(Block)
        var views: [NSView] {
            switch self {
            case .itemHeading(let label): return [label]
            case .flavor(let block): return [block.header, block.button, block.box, block.notes]
            }
        }
    }

    private final class Block {
        let flavor: ClipboardRawData.Flavor
        let header = NSTextField(wrappingLabelWithString: "")
        let button = ClipboardButton("Copy")
        let box = ClipboardSurfaceView()
        let text = ClipboardRawDataView.textView()
        let notes = NSTextField(wrappingLabelWithString: "")
        var bytesPerRow = 0
        init(flavor: ClipboardRawData.Flavor) { self.flavor = flavor }

        func setContent(_ string: String) {
            text.textStorage?.setAttributedString(NSAttributedString(string: string, attributes: [
                .font: ClipboardRawDataView.contentFont, .foregroundColor: NSColor.labelColor]))
        }
    }
}
