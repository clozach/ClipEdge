import AppKit

final class ClipboardHistoryView: ClipboardSurfaceView {
    let list: ClipboardBrowserList
    var keymap: ClipboardKeymap { list.keymap }
    var search: ClipboardSearchField { list.search }
    var tabs: ClipboardTabBar { list.tabs }
    var canvas: ClipboardCanvas { list.canvas }
    private var countLine: ClipboardCountLine { list.countLine }
    var selectButton: ClipboardSelectButton { list.selectButton }
    let publishControl = ClipboardPublishControl()
    let card: ClipboardHistoryCard
    let raw: ClipboardRawDataView
    let flip: ClipboardFlipView
    let flipMagnet: ClipboardFlipButton
    let sendTo = ClipboardSendToView()
    let selectionPanel: ClipboardSelectionPanel
    let footer = ClipboardHistoryFooter()
    let dragArea = ClipboardHistoryDragArea()
    let resizeFrame = ClipboardHistoryResizeFrame()
    private let scroll = NSScrollView()
    private let divider = NSBox()
    private var companion: NSView?
    private(set) var pointerOverCard = false
    private var cardTracking: NSTrackingArea?
    var currentTab: ClipboardBrowserTab { list.tab }
    var countText: String { countLine.count.stringValue }
    var emptyText: String? { countLine.empty.isHidden ? nil : countLine.empty.stringValue }
    var showsColorGridAlone: Bool { currentTab == .colors && companion == nil && flip.side == .front }
    var showsCard: Bool { companion == nil && !showsColorGridAlone }
    var showsRawData: Bool { showsCard && flip.side == .back }
    private(set) var listWidth = ClipboardHistoryLayout.listColumn
    override var isFlipped: Bool { true }

    override convenience init(frame frameRect: NSRect) { self.init(frame: frameRect, keymap: .window) }
    init(frame frameRect: NSRect, keymap: ClipboardKeymap) {
        list = ClipboardBrowserList(keymap: keymap, home: .search, tooltips: .none, indexing: .appendedToCount)
        card = ClipboardHistoryCard(frame: .zero, keymap: keymap)
        raw = ClipboardRawDataView(keymap: keymap)
        flip = ClipboardFlipView(front: card, back: raw)
        flipMagnet = ClipboardFlipButton(keymap: keymap)
        selectionPanel = ClipboardSelectionPanel(keymap: keymap)
        super.init(frame: frameRect)
        surface = .card(radius: ClipboardDesign.Radius.palette, clips: true)
        scroll.documentView = canvas
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        canvas.setAccessibilityLabel("Clipboard history")
        sendTo.isHidden = true
        selectionPanel.isHidden = true
        flipMagnet.isHidden = true
        flip.onTurn = { [weak self] side in self?.cardTurning(to: side) }
        raw.returnKeyboard = { [weak self] in
            guard let self, let window = self.window else { return }
            self.list.focusHome(in: window)
        }
        divider.boxType = .separator
        dragArea.toolTip = "Drag to move Clipboard History"
        addSubview(dragArea)
        [search, tabs, list.pinsButton, publishControl, countLine.count, countLine.storage, selectButton, scroll, divider, flip, sendTo, selectionPanel, footer,
         countLine.empty, flipMagnet, resizeFrame].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(entries: [ClipboardEntry]) {
        list.entries = entries
        list.showTiles(style: currentTab == .colors ? .color : .compact, liftedID: nil)
        updateDetailVisibility()
        needsLayout = true
        layoutSubtreeIfNeeded()
        showEntry(canvas.selected?.entry)
    }

    func showEntry(_ entry: ClipboardEntry?) {
        if card.entryID != entry?.id { releasePDFSearch() }
        card.show(entry)
        if flip.side == .back { raw.keepShowing(entry) }
    }

    func startOnFront() {
        flip.show(.front)
        raw.show(nil)
        hoverCard(false)
    }

    func turnCard(to side: ClipboardFlipView.Side, animated: Bool = true) {
        flip.turn(to: side, animated: animated && currentTab != .colors)
        updateDetailVisibility()
    }

    func returnKeyboardFromRaw() { raw.giveBackKeyboard() }

    private func releasePDFSearch() {
        if card.reader?.editing == true { search.focus(selectingAll: false) }
    }

    private func cardTurning(to side: ClipboardFlipView.Side) {
        if side == .back { releasePDFSearch() }
        if side == .back { raw.keepShowing(canvas.selected?.entry) }
        refreshFlipMagnet(turningTo: side)
    }

    func hoverCard(_ over: Bool) {
        pointerOverCard = over
        refreshFlipMagnet()
    }
    override func mouseEntered(with event: NSEvent) {
        guard event.trackingArea === cardTracking else { return super.mouseEntered(with: event) }
        hoverCard(true)
    }
    override func mouseExited(with event: NSEvent) {
        guard event.trackingArea === cardTracking else { return super.mouseExited(with: event) }
        hoverCard(false)
    }

    private func refreshFlipMagnet(turningTo target: ClipboardFlipView.Side? = nil) {
        let side = target ?? flip.side
        flipMagnet.reflect(side)
        flipMagnet.isHidden = !showsCard || !(pointerOverCard || side == .back)
        needsLayout = true
    }

    func showSendTo(_ targets: [ClipboardSendTarget]) {
        sendTo.show(targets)
        show(sendTo)
    }
    func showCard() { show(flip) }
    func showSelection(_ state: ClipboardSelectionPanel.State) {
        selectionPanel.show(state)
        show(selectionPanel)
        needsLayout = true
    }
    private func show(_ side: NSView) {
        companion = side === flip ? nil : side
        updateDetailVisibility()
    }

    private func updateDetailVisibility() {
        for view in [sendTo, selectionPanel] as [NSView] { view.isHidden = view !== companion }
        if !showsCard { releasePDFSearch() }
        flip.isHidden = !showsCard
        divider.isHidden = showsColorGridAlone
        refreshFlipMagnet()
    }

    private var tabsWidth: CGFloat { tabs.intrinsicContentSize.width.rounded() }
    var minimumSize: NSSize { ClipboardHistoryLayout.minimumSize(tabs: tabsWidth, publish: ClipboardPublishControl.widestWidth) }

    override func layout() {
        super.layout()
        let w = bounds.width
        let footerHeight = footer.preferredHeight(for: w)
        let bodyHeight = bounds.height - footerHeight
        tabs.sizeToFit()
        tabs.frame.size.width = tabsWidth
        listWidth = ClipboardHistoryLayout.listColumn(width: w, tabs: tabsWidth, publish: ClipboardPublishControl.widestWidth)
        let selectionShown = canvas.selected.map { scroll.documentVisibleRect.intersects($0.frame) } ?? false
        let previousScrollSize = scroll.frame.size
        let headerTop = ClipboardDesign.Gap.tipRoom
        search.frame = NSRect(x: 14, y: headerTop, width: listWidth - 20, height: 28)
        search.fitPlaceholder()
        let select = selectButton.preferredWidth
        let control = ClipboardDesign.Height.control, related = ClipboardDesign.Gap.related
        selectButton.frame = NSRect(x: search.frame.maxX - select, y: search.frame.maxY + 1, width: select, height: control)
        let pinsWidth = ceil(list.pinsButton.intrinsicContentSize.width)
        list.pinsButton.frame = NSRect(x: selectButton.frame.minX - related - pinsWidth, y: selectButton.frame.minY, width: pinsWidth, height: control)
        let countX = 18 + countLine.storageWidth
        let countWidth = max(0, list.pinsButton.frame.minX - related - countX)
        let countHeight = max(16, ceil(countLine.count.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: countWidth, height: 1_000)).height ?? 16))
        countLine.count.frame = NSRect(x: countX, y: search.frame.maxY + (countHeight > 16 ? 0 : 4), width: countWidth, height: countHeight)
        countLine.storage.frame = NSRect(x: 18, y: countLine.count.frame.minY - 1, width: ClipboardStorageWarning.side, height: ClipboardStorageWarning.side)
        tabs.frame.origin = NSPoint(x: listWidth + ClipboardHistoryLayout.tabsInset, y: headerTop + 1)
        publishControl.sizeToFit()
        publishControl.frame = NSRect(x: w - publishControl.frame.width - ClipboardHistoryLayout.publishInset, y: headerTop,
                                      width: publishControl.frame.width, height: 22)
        let top = max(ClipboardHistoryLayout.header, countLine.count.frame.maxY)
        dragArea.frame = NSRect(x: 0, y: 0, width: w, height: top)
        let resultsWidth = showsColorGridAlone ? w - 16 : listWidth - 8
        scroll.frame = NSRect(x: 8, y: top, width: resultsWidth, height: bodyHeight - top - ClipboardHistoryLayout.listToFooter)
        divider.frame = NSRect(x: listWidth + 7, y: top - 14, width: 1, height: bodyHeight - top + 14)
        let side = NSRect(x: listWidth + 16, y: top - 8, width: w - listWidth - 24, height: bodyHeight - top + 4)
        flip.frame = side
        let content = side.insetBy(dx: 14, dy: 14)
        let magnetWidth = ceil(flipMagnet.intrinsicContentSize.width), magnetHeight = ClipboardDesign.Height.control
        flipMagnet.frame = NSRect(x: content.maxX - magnetWidth, y: content.minY - 9 - magnetHeight, width: magnetWidth, height: magnetHeight)
        trackCard(showsCard ? side.union(flipMagnet.frame) : .zero)
        sendTo.frame = side
        let actions = side.insetBy(dx: 4, dy: 8)
        selectionPanel.frame = NSRect(x: actions.minX, y: actions.minY, width: actions.width,
                                      height: min(actions.height, selectionPanel.fittingHeight(width: actions.width)))
        footer.frame = NSRect(x: 0, y: bodyHeight, width: w, height: footerHeight)
        countLine.empty.frame = NSRect(x: 8, y: top + 40, width: resultsWidth, height: 20)
        let width = scroll.contentSize.width
        let previousColumns = canvas.columns
        if currentTab == .colors {
            let grid = ClipboardColorGrid(width: width)
            canvas.columns = grid.columns
            canvas.frame.size = NSSize(width: width, height: max(scroll.contentSize.height, grid.height(for: canvas.tiles.count)))
            for (index, tile) in canvas.tiles.enumerated() { tile.frame = grid.frame(at: index) }
        } else {
            canvas.columns = 1
            let frames = list.rowFrames(width: width, gap: 2)
            canvas.frame.size = NSSize(width: width, height: max(scroll.contentSize.height, frames.last.map { $0.maxY + 2 } ?? 0))
            for (tile, frame) in zip(canvas.tiles, frames) { tile.frame = frame }
        }
        canvas.attachVisible()
        let resized = selectionShown && scroll.frame.size != previousScrollSize
        if canvas.columns != previousColumns || resized, let selected = canvas.selected { canvas.scrollToVisible(selected.frame) }
        resizeFrame.frame = bounds
    }

    private func trackCard(_ rect: NSRect) {
        guard cardTracking?.rect != rect else { return }
        cardTracking.map(removeTrackingArea)
        cardTracking = nil
        guard !rect.isEmpty else { pointerOverCard = false; return }
        let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        cardTracking = area
    }
}
