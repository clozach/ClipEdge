import AppKit

enum ClipboardOpeningTab {
    case all
    case keepUnlessHiding(newCopies: [ClipboardEntry])
}

enum ClipboardFilterChange {
    case tab, query, pins
}

final class ClipboardBrowserList {
    let keymap: ClipboardKeymap
    let home: ClipboardKeyboardHome
    let tabs: ClipboardTabBar
    let search: ClipboardSearchField
    let countLine: ClipboardCountLine
    let canvas: ClipboardCanvas
    var entries: [ClipboardEntry] = []
    var storageReport: () -> ClipboardStorageReport? = { nil }
    var perform: (ClipboardBrowserAction, ClipboardEntry?) -> Bool = { _, _ in false }
    var onFilterChange: (ClipboardFilterChange) -> Void = { _ in }
    var onInteraction: (() -> Void)?
    var onHover: ((ClipboardEntry) -> Void)?
    var previewAsker: ClipboardPreviewAsker? { didSet { tiles.values.forEach { $0.refreshEntryPresentation() } } }
    private(set) var marking = ClipboardMarking.off
    let pinsButton = ClipboardButton()
    let selectButton: ClipboardSelectButton
    var onMarkingChange: (() -> Void)?
    var performOnMarks: (ClipboardBrowserAction, [ClipboardEntry]) -> Bool = { _, _ in false }
    var thumbnailScale: CGFloat = 1 {
        didSet {
            guard thumbnailScale != oldValue else { return }
            tiles.values.forEach { $0.thumbnailScale = thumbnailScale }
            canvas.enclosingScrollView?.superview?.needsLayout = true
        }
    }
    func rowFrames(width: CGFloat, gap: CGFloat) -> [NSRect] {
        var y: CGFloat = 0
        return canvas.tiles.map { tile in
            defer { y += tile.rowHeight + gap }
            return NSRect(x: 0, y: y, width: width, height: tile.rowHeight)
        }
    }
    private struct TileKey: Hashable { let id: UUID; let style: ClipboardTileStyle }
    private var tiles: [TileKey: ClipboardTile] = [:]
    private var appliedTab = ClipboardBrowserTab.all

    var tab: ClipboardBrowserTab { tabs.tab }
    var visibleEntries: [ClipboardEntry] {
        let matches = tab.visible(entries, query: search.stringValue)
        return canvas.pinsOnly ? ClipboardPin.sorted(matches) : matches
    }
    private var shown: [UUID] { canvas.tiles.map(\.entry.id) }
    var markedEntries: [ClipboardEntry] { marking.markedEntries(canvas.tiles.map(\.entry)) }
    var everyShownMarked: Bool { !canvas.tiles.isEmpty && markedEntries.count == canvas.tiles.count }

    init(keymap: ClipboardKeymap, home: ClipboardKeyboardHome, tooltips: ClipboardTabTooltips, indexing: ClipboardIndexingPlacement) {
        self.keymap = keymap
        self.home = home
        tabs = ClipboardTabBar(keymap: keymap, home: home, tooltips: tooltips)
        search = ClipboardSearchField(keymap: keymap, home: home)
        countLine = ClipboardCountLine(placement: indexing)
        selectButton = ClipboardSelectButton(keymap: keymap, home: home)
        canvas = ClipboardCanvas(keymap: keymap, home: home)
        pinsButton.setButtonType(.pushOnPushOff)
        pinsButton.keyedTitle = keymap.keyed("Pins only", .pinsOnly)
        pinsButton.toolTip = keymap.help("Show pinned items only", .pinsOnly)
        pinsButton.refusesFirstResponder = home == .search
        pinsButton.target = self
        pinsButton.action = #selector(togglePinsOnly)
        pinsButton.sizeToFit()
        tabs.onChange = { [weak self] in self?.filterChanged(.tab) }
        search.onChange = { [weak self] in self?.filterChanged(.query) }
        canvas.onNavigate = { [weak self] in self?.onInteraction?() }
        canvas.answer = { [weak self] action, entry in self?.answer(action, on: entry) ?? false }
        canvas.marking = { [weak self] in self?.marking ?? .off }
        selectButton.onPress = { [weak self] in _ = self?.answer(.selecting, on: nil) }
    }

    @discardableResult
    func showTiles(style: ClipboardTileStyle, liftedID: UUID?) -> [ClipboardTile] {
        let previous = canvas.tiles
        let retained = Set(entries.map(\.id))
        tiles = tiles.filter { retained.contains($0.key.id) }
        canvas.tiles = visibleEntries.map { entry in
            let key = TileKey(id: entry.id, style: style)
            let tile = tiles[key] ?? makeTile(entry, style: style)
            tiles[key] = tile
            tile.refreshEntryPresentation()
            tile.refreshMarking(animated: false)
            return tile
        }
        let shownTiles = Set(canvas.tiles.map(ObjectIdentifier.init))
        previous.filter { !shownTiles.contains(ObjectIdentifier($0)) }.forEach { $0.removeFromSuperview() }
        canvas.reconcile(liftedID: liftedID)
        canvas.attachVisible()
        countLine.show(canvas.tiles.count, of: entries, query: search.stringValue)
        if canvas.pinsOnly, canvas.tiles.isEmpty, search.stringValue.isEmpty {
            countLine.empty.stringValue = "No pinned items in " + tab.title
            countLine.empty.setAccessibilityLabel(countLine.empty.stringValue)
        }
        let report = storageReport()
        countLine.storage.report = report
        countLine.count.report = report
        mark(marking.pruned(to: shown))
        return previous
    }

    func answer(_ action: ClipboardBrowserAction, on entry: ClipboardEntry?) -> Bool {
        if marking.isOn, let answered = answerMarking(action, on: entry) { return answered }
        if perform(action, entry) { return true }
        switch action {
        case .pinsOnly: togglePinsOnly(); return true
        case .togglePin:
            if let entry { canvas.onTogglePin(entry) }
            return true
        case .toggleUrgency:
            if canvas.pinsOnly, let entry, entry.isPinned { canvas.onToggleUrgency(entry) }
            return true
        case .find: focusSearch(selectingAll: true); return true
        case .tab(let tab): choose(tab); return true
        case .selecting: mark(marking.switched); return true
        case .markAll: mark(marking.togglingAll(shown: shown)); return true
        case .extendNewer: extend(.newer); return true
        case .extendOlder: extend(.older); return true
        default: return false
        }
    }

    private func answerMarking(_ action: ClipboardBrowserAction, on entry: ClipboardEntry?) -> Bool? {
        switch action {
        case .primary:
            if let entry { mark(marking.toggling(entry.id, shown: shown)) }
            return true
        case .sendTo, .ask: return true
        case .pickUp, .plainPaste, .open, .delete:
            let marked = markedEntries
            guard !marked.isEmpty else { NSSound.beep(); return true }
            return performOnMarks(action, marked)
        default: return nil
        }
    }

    @discardableResult
    func endMarking() -> Bool {
        guard marking.isOn else { return false }
        mark(.off)
        return true
    }

    private func extend(_ step: ClipboardMarking.Step) {
        guard let chosen = canvas.selected?.entry.id else { return }
        let extended = marking.extending(from: chosen, step, shown: shown)
        mark(extended.marking)
        canvas.chooseByKey(extended.chosen)
    }

    private func mark(_ new: ClipboardMarking, animated: Bool = true) {
        guard new != marking else { return }
        let switched = new.isOn != marking.isOn
        marking = new
        selectButton.reflect(new)
        canvas.refreshMarking(animated: animated && switched)
        onMarkingChange?()
    }

    func handleKey(_ event: NSEvent, in window: NSWindow, heard: (ClipboardBrowserAction?) -> Void = { _ in }) -> Bool {
        let typing = window.firstResponder is NSTextView
        var reach: Set<ClipboardKeyReach> = typing ? [.anywhere] : [.anywhere, .outsideText]
        if !typing || search.stringValue.isEmpty { reach.insert(.withoutSearchText) }
        let action = keymap.action(for: event, reaching: reach)
        heard(action)
        guard let action else { return false }
        if event.isARepeat, action.waitsForNextPress { return true }
        return answer(action, on: canvas.selected?.entry)
    }

    @objc private func togglePinsOnly() {
        canvas.pinsOnly.toggle()
        pinsButton.state = canvas.pinsOnly ? .on : .off
        search.clear(undo: search.window?.undoManager)
        filterChanged(.pins)
        if let selected = canvas.selected { canvas.choose(selected.entry.id) }
    }

    func choose(_ tab: ClipboardBrowserTab) {
        guard tab != self.tab else { return }
        tabs.tab = tab
        filterChanged(.tab)
        canvas.selected.map { canvas.choose($0.entry.id) }
    }

    func focusSearch(selectingAll: Bool) {
        search.focus(selectingAll: selectingAll)
        onInteraction?()
    }

    func focusHome(in window: NSWindow) {
        switch home {
        case .tiles: window.makeFirstResponder(canvas)
        case .search: search.focus(selectingAll: false)
        }
    }

    func startFresh(_ opening: ClipboardOpeningTab, undo: UndoManager?) {
        switch opening {
        case .all:
            tabs.tab = .all
            canvas.pinsOnly = false
            pinsButton.state = .off
        case .keepUnlessHiding(let newCopies):
            if newCopies.contains(where: { !tab.includes($0) }) { tabs.tab = .all }
            if canvas.pinsOnly, newCopies.contains(where: { !$0.isPinned }) {
                canvas.pinsOnly = false
                pinsButton.state = .off
            }
        }
        search.clear(undo: undo)
        mark(.off, animated: false)
        filterChanged(.query)
        chooseNewest()
    }

    func clearSearch(undo: UndoManager?) -> Bool {
        guard !search.stringValue.isEmpty else { return false }
        startFresh(.keepUnlessHiding(newCopies: []), undo: undo)
        return true
    }

    private func filterChanged(_ change: ClipboardFilterChange) {
        if change == .tab, tab != appliedTab, !search.stringValue.isEmpty {
            search.clear(undo: search.window?.undoManager)
        }
        appliedTab = tab
        onFilterChange(change)
        if change == .query, home == .search { chooseNewest() }
    }

    private func chooseNewest() {
        if let newest = canvas.tiles.first { canvas.choose(newest.entry.id) }
    }

    private func makeTile(_ entry: ClipboardEntry, style: ClipboardTileStyle) -> ClipboardTile {
        let tile = ClipboardTile(entry: entry, style: style, keymap: keymap)
        tile.thumbnailScale = thumbnailScale
        tile.asker = { [weak self] in self?.previewAsker }
        tile.wantsLayer = true
        tile.onPick = { [weak self] in
            guard let self else { return }
            if self.home == .tiles { self.canvas.window?.makeFirstResponder(self.canvas) }
            self.canvas.choose(entry.id, reveal: false)
            _ = self.canvas.answer(.primary, entry)
        }
        tile.onMarkClick = { [weak self] click in
            guard let self else { return }
            if self.home == .tiles { self.canvas.window?.makeFirstResponder(self.canvas) }
            self.canvas.choose(entry.id, reveal: false)
            switch click {
            case .toggle: self.mark(self.marking.toggling(entry.id, shown: self.shown))
            case .range: self.mark(self.marking.markingRange(to: entry.id, shown: self.shown))
            }
        }
        tile.onHover = { [weak self] in
            guard let self, self.canvas.hoverChooses else { return }
            self.canvas.choose(entry.id, reveal: false)
            self.onHover?(entry)
        }
        tile.onDelete = { [weak self] in _ = self?.canvas.answer(.delete, entry) }
        tile.onOpen = { [weak self] in _ = self?.canvas.answer(.open, entry) }
        return tile
    }
}
