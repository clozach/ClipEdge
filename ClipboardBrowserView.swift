import AppKit
import QuartzCore

final class ClipboardBrowserView: NSView {
    let list: ClipboardBrowserList
    var keymap: ClipboardKeymap { list.keymap }
    var tabs: ClipboardTabBar { list.tabs }
    var search: ClipboardSearchField { list.search }
    var canvas: ClipboardCanvas { list.canvas }
    private var countLine: ClipboardCountLine { list.countLine }
    var selectButton: ClipboardSelectButton { list.selectButton }
    let zoom = NSSlider(value: 2, minValue: 1, maxValue: 3, target: nil, action: nil)
    private let scroll = NSScrollView()
    var quickLookHint = "⌃⌥Space" { didSet { rebuild() } }
    private let zoomLabels = ["3 across", "2", "1"].map { NSTextField(labelWithString: $0) }
    let versionLabel = ClipboardVersionCorner.make(identifier: "drawer.version")
    private var attachedID: UUID?
    private var layoutTargets: [ObjectIdentifier: NSRect] = [:]
    private var pendingPromotion: UUID?
    var onInteraction: (() -> Void)? { get { list.onInteraction } set { list.onInteraction = newValue } }
    var perform: (ClipboardBrowserAction, ClipboardEntry?) -> Bool { get { list.perform } set { list.perform = newValue } }
    var onHover: ((ClipboardEntry) -> Void)? { get { list.onHover } set { list.onHover = newValue } }
    var onVisibleEntriesChange: (() -> Void)?
    weak var keyLoopExit: NSView? { didSet { refreshKeyLoop() } }
    var currentTab: ClipboardBrowserTab { list.tab }
    var imagesOnly: Bool { currentTab == .images }
    private var tileStyle: ClipboardTileStyle {
        switch currentTab {
        case .all, .text: return .row
        case .images: return .image
        case .colors: return .color
        }
    }
    var columns: Int {
        if currentTab == .colors { return ClipboardColorGrid(width: scroll.contentSize.width).columns }
        return imagesOnly ? 4 - Int(zoom.doubleValue.rounded()) : 1
    }
    var visibleEntries: [ClipboardEntry] { list.visibleEntries }
    override var isFlipped: Bool { true }

    override convenience init(frame frameRect: NSRect) { self.init(frame: frameRect, keymap: .drawer) }
    init(frame frameRect: NSRect, keymap: ClipboardKeymap) {
        list = ClipboardBrowserList(keymap: keymap, home: .tiles, tooltips: .keys, indexing: .ownLabel)
        super.init(frame: frameRect)
        list.onFilterChange = { [weak self] _ in self?.filterChanged() }
        zoom.numberOfTickMarks = 3
        zoom.allowsTickMarkValuesOnly = true
        zoom.isContinuous = true
        zoom.target = self; zoom.action = #selector(zoomChanged)
        zoom.setAccessibilityLabel("Image size: 3, 2, or 1 across")
        zoomLabels.forEach { $0.font = .systemFont(ofSize: 10); $0.textColor = .secondaryLabelColor; addSubview($0) }
        zoomLabels[1].alignment = .center
        zoomLabels[2].alignment = .right
        scroll.documentView = canvas
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        [tabs, selectButton, list.pinsButton, search, zoom, scroll, countLine.count, countLine.storage, countLine.empty, countLine.note, countLine.queryNote, versionLabel].forEach(addSubview)
        search.nextKeyView = canvas
        canvas.nextKeyView = tabs
        refreshKeyLoop()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { NotificationCenter.default.removeObserver(self) }

    func update(entries: [ClipboardEntry], attachedID: UUID?) {
        list.entries = entries
        self.attachedID = attachedID
        rebuild(animatePromotion: true)
    }
    private func filterChanged() { rebuild(); scroll.contentView.scroll(to: .zero) }
    func focusSearch() { list.focusSearch(selectingAll: true) }
    func choose(_ tab: ClipboardBrowserTab) { list.choose(tab) }
    @objc private func zoomChanged() { layoutTiles(); canvas.selected.map { canvas.choose($0.entry.id) } }
    @objc private func scrolled() { ClipboardTileTooltip.shared.hide(); window?.invalidateCursorRects(for: canvas) }

    private func rebuild(animatePromotion: Bool = false) {
        let previousTiles = canvas.tiles
        let visible = visibleEntries
        pendingPromotion = animatePromotion && previousTiles.first?.style == tileStyle
            ? Self.promotedEntry(from: previousTiles.map { $0.entry.id }, to: visible.map(\.id)) : nil
        let next = ClipboardHint.key(ClipboardKeyLabel(shown: quickLookHint, spoken: quickLookHint))
        let space = keymap.key(.quickLook).map { ClipboardHint.key($0) }
        countLine.resting = ("Quick Look  " + (space.map { $0 + " · " } ?? "") + next,
                             "\(keymap.help("Quick Look hovered item", .quickLook))\nNext clipboard item ← \(quickLookHint)")
        countLine.restingCompact = "Quick Look  " + (space ?? next)
        list.showTiles(style: tileStyle, liftedID: attachedID)
        let displayed = Set(canvas.tiles.map(ObjectIdentifier.init))
        layoutTargets = layoutTargets.filter { displayed.contains($0.key) }
        if let id = pendingPromotion, let promoted = canvas.tiles.first(where: { $0.entry.id == id }) {
            canvas.addSubview(promoted, positioned: .above, relativeTo: nil)
        }
        zoom.isHidden = !imagesOnly
        zoomLabels.forEach { $0.isHidden = !imagesOnly }
        refreshKeyLoop()
        needsLayout = true
        layoutSubtreeIfNeeded()
        if let id = canvas.selectedID { canvas.choose(id, reveal: false) }
        if previousTiles.map({ $0.entry.id }) != visible.map(\.id) { onVisibleEntriesChange?() }
    }
    private func refreshKeyLoop() {
        tabs.nextKeyView = imagesOnly ? zoom : selectButton
        zoom.nextKeyView = selectButton
        selectButton.nextKeyView = list.pinsButton
        list.pinsButton.nextKeyView = keyLoopExit ?? search
    }
    static func promotedEntry(from previous: [UUID], to current: [UUID]) -> UUID? {
        guard previous.count == current.count, let first = current.first,
              previous.first != first, previous.contains(first),
              previous.filter({ $0 != first }) == Array(current.dropFirst()) else { return nil }
        return first
    }
    override func layout() {
        super.layout()
        let w = bounds.width
        let select = selectButton.preferredWidth
        let tabsHeight = tabs.intrinsicContentSize.height
        let besideTabs = tabs.naturalWidth + 8 + select <= w - 32
        let tabsWidth = max(0, besideTabs ? w - 32 - select - 8 : w - 32)
        tabs.fill(width: tabsWidth)
        let margin = ClipboardDesign.Gap.separate, related = ClipboardDesign.Gap.related, control = ClipboardDesign.Height.control
        tabs.frame = NSRect(x: margin, y: ClipboardDesign.Gap.tipRoom, width: max(tabsWidth, tabs.fittingSize.width), height: tabsHeight)
        let pinsWidth = ceil(list.pinsButton.intrinsicContentSize.width)
        search.frame = NSRect(x: margin, y: tabs.frame.maxY + ClipboardDesign.Gap.separate, width: max(0, w - margin - pinsWidth - related - margin), height: 26)
        list.pinsButton.frame = NSRect(x: w - margin - pinsWidth, y: round(search.frame.midY - control / 2), width: pinsWidth, height: control)
        search.fitPlaceholder()
        let countY = search.frame.maxY + related
        selectButton.frame = besideTabs ? NSRect(x: w - margin - select, y: round(tabs.frame.midY - control / 2), width: select, height: control)
            : NSRect(x: w - margin - select, y: countY + 9 - round(control / 2), width: select, height: control)
        let countRight = besideTabs ? w - margin : selectButton.frame.minX - related
        let countWidth = max(94, ceil(countLine.count.fittingSize.width))
        countLine.count.frame = NSRect(x: countRight - countWidth, y: countY, width: countWidth, height: 18)
        countLine.storage.frame = NSRect(x: countLine.count.frame.minX - countLine.storageWidth, y: countY, width: ClipboardStorageWarning.side, height: ClipboardStorageWarning.side)
        let noteWidth = max(0, countLine.count.frame.minX - countLine.storageWidth - 4 - 16)
        countLine.fitNote(width: noteWidth)
        let noteHeight = max(18, ceil(countLine.note.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: noteWidth, height: 1_000)).height ?? 18))
        countLine.note.frame = NSRect(x: 16, y: countY, width: noteWidth, height: noteHeight)
        countLine.queryNote.frame = countLine.note.frame
        let below = countY + 10 + noteHeight
        zoom.frame = NSRect(x: 23, y: below, width: w - 46, height: 21)
        zoomLabels[0].frame = NSRect(x: 23, y: below + 23, width: 80, height: 18)
        zoomLabels[1].frame = NSRect(x: w / 2 - 40, y: below + 23, width: 80, height: 18)
        zoomLabels[2].frame = NSRect(x: w - 103, y: below + 23, width: 80, height: 18)
        let top: CGFloat = imagesOnly ? below + 50 : below
        scroll.frame = NSRect(x: 12, y: top, width: w - 24, height: max(0, bounds.height - top - Self.bottomStrip))
        placeVersion()
        countLine.empty.frame = NSRect(x: 24, y: top + 50, width: w - 48, height: 50)
        layoutTiles()
    }
    static let bottomStrip: CGFloat = 12
    private func placeVersion() {
        let inset = ClipboardVersionCorner.rightInset(clearingCornerOfScreenRadius: ClipboardDesign.Radius.drawer, in: self)
        let height = ceil(versionLabel.fittingSize.height)
        versionLabel.frame = ClipboardVersionCorner.frame(of: versionLabel, inFlipped: bounds, rightInset: inset,
                                                          footAbove: max(0, round((Self.bottomStrip - height) / 2)))
    }
    private func layoutTiles() {
        let width = scroll.contentSize.width
        if currentTab == .colors {
            let grid = ClipboardColorGrid(width: width)
            arrangeTiles(columns: grid.columns, height: grid.height(for: canvas.tiles.count), frameAt: grid.frame(at:))
            return
        }
        let gap: CGFloat = 8
        guard imagesOnly else {
            let frames = list.rowFrames(width: width, gap: gap)
            arrangeTiles(columns: 1, height: frames.last.map { $0.maxY + gap } ?? 0) { frames[$0] }
            return
        }
        let columns = self.columns
        let side = floor((width - gap * CGFloat(columns - 1)) / CGFloat(columns))
        let rows = Int(ceil(Double(canvas.tiles.count) / Double(columns)))
        arrangeTiles(columns: columns, height: CGFloat(rows) * (side + gap)) { index in
            NSRect(x: CGFloat(index % columns) * (side + gap), y: CGFloat(index / columns) * (side + gap), width: side, height: side)
        }
    }
    private func arrangeTiles(columns: Int, height: CGFloat, frameAt: (Int) -> NSRect) {
        canvas.columns = columns
        canvas.frame.size = NSSize(width: scroll.contentSize.width, height: max(scroll.contentSize.height, height))
        let animate = pendingPromotion != nil && window?.isVisible == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        pendingPromotion = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animate ? 0.3 : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for (index, tile) in canvas.tiles.enumerated() {
                let frame = frameAt(index)
                let key = ObjectIdentifier(tile)
                guard layoutTargets[key] != frame else { continue }
                if animate, layoutTargets[key] != nil { tile.animator().frame = frame }
                else { tile.layer?.removeAllAnimations(); tile.frame = frame }
                layoutTargets[key] = frame
            }
        }
        canvas.attachVisible()
    }
    func screenFrame(for id: UUID) -> NSRect? {
        guard let window, let tile = canvas.tiles.first(where: { $0.entry.id == id }) else { return nil }
        return window.convertToScreen(tile.convert(tile.bounds, to: nil))
    }
    func reveal(_ id: UUID) { canvas.choose(id) }
}
