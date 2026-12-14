import AppKit

enum ClipboardListEnds {
    case stop, wrap

    func index(_ index: Int, count: Int) -> Int {
        switch self {
        case .stop: return min(max(0, index), count - 1)
        case .wrap: return (index % count + count) % count
        }
    }
}

final class ClipboardCanvas: NSView {
    var tiles: [ClipboardTile] = []
    var columns = 1
    var pinsOnly = false { didSet { if oldValue != pinsOnly { tiles.forEach { $0.pinControls?.refresh() }; endPinDrag() } } }
    var onTogglePin: (ClipboardEntry) -> Void = { _ in }
    var onToggleUrgency: (ClipboardEntry) -> Void = { _ in }
    var onMoveUrgent: (UUID, UUID, Bool) -> Void = { _, _, _ in }
    let pinDrag = ClipboardPinDrag()
    private(set) var selectedID: UUID?
    private(set) var liftedID: UUID?
    var armed: () -> UUID? = { nil }
    var armedID: UUID? { armed() }
    var marking: () -> ClipboardMarking = { .off }
    let keymap: ClipboardKeymap
    let home: ClipboardKeyboardHome
    var answer: (ClipboardBrowserAction, ClipboardEntry?) -> Bool = { _, _ in false }
    var onSelect: ((ClipboardEntry) -> Void)?
    var onNavigate: (() -> Void)?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { home == .tiles }
    var selected: ClipboardTile? { tiles.first { $0.entry.id == selectedID } ?? tiles.first }
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    private var pointerAtRest: NSPoint?
    private(set) var hover = ClipboardHover.none
    private var hoverTracking: NSTrackingArea?
    var hoverChooses: Bool { pointer() != pointerAtRest }
    private func keyboardTookSelection() { pointerAtRest = pointer() }

    init(keymap: ClipboardKeymap, home: ClipboardKeyboardHome) {
        self.keymap = keymap
        self.home = home
        super.init(frame: .zero)
        registerForDraggedTypes([ClipboardPinDrag.type])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { scrollObserver.map(NotificationCenter.default.removeObserver) }

    func attachVisible() {
        let shown = enclosingScrollView?.documentVisibleRect ?? visibleRect
        let near = shown.isEmpty ? shown : shown.insetBy(dx: 0, dy: -max(shown.height, 300))
        let wanted = tiles.filter { !$0.frame.isEmpty && $0.frame.intersects(near) }
        let keep = Set(wanted.map(ObjectIdentifier.init))
        for case let tile as ClipboardTile in subviews where !keep.contains(ObjectIdentifier(tile)) { tile.removeFromSuperview() }
        for tile in wanted where tile.superview !== self { addSubview(tile, positioned: .below, relativeTo: nil) }
        pointerMoved()
    }
    func isAttached(_ tile: ClipboardTile) -> Bool { tile.superview === self }
    private var scrollObserver: NSObjectProtocol?
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        scrollObserver.map(NotificationCenter.default.removeObserver)
        scrollObserver = nil
        guard let clip = superview as? NSClipView else { return }
        clip.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: nil) { [weak self] _ in
            self?.attachVisible()
        }
    }

    func choose(_ id: UUID, reveal: Bool = true) {
        guard tiles.contains(where: { $0.entry.id == id }) else { return }
        ClipboardTileTooltip.shared.hide()
        selectedID = id
        tiles.forEach { $0.refreshSelection() }
        if reveal, let selected { scrollToVisible(selected.frame.insetBy(dx: -3, dy: -3)) }
        if let selected { onSelect?(selected.entry) }
    }
    func refreshArming() { tiles.forEach { $0.refreshSelection() } }
    func refreshMarking(animated: Bool) { tiles.forEach { $0.refreshMarking(animated: animated) } }
    func reconcile(liftedID: UUID?) {
        self.liftedID = liftedID
        keyboardTookSelection()
        selectedID = selectedID.flatMap { id in tiles.contains { $0.entry.id == id } ? id : nil } ?? tiles.first?.entry.id
        tiles.forEach { $0.refreshSelection() }
    }
    override func becomeFirstResponder() -> Bool {
        if let selected { choose(selected.entry.id) }
        return true
    }
    override func resignFirstResponder() -> Bool {
        return true
    }
    @discardableResult
    func step(_ action: ClipboardBrowserAction, ends: ClipboardListEnds = .stop) -> Bool {
        guard let delta = action.step(columns: columns), let selected, let index = tiles.firstIndex(of: selected) else { return false }
        let target = selected.style == .color && ends == .stop
            ? ClipboardColorGrid.neighbor(of: index, action: action, columns: columns, count: tiles.count)
            : ends.index(index + delta, count: tiles.count)
        chooseByKey(tiles[target].entry.id)
        return true
    }
    func chooseByKey(_ id: UUID) {
        onNavigate?()
        keyboardTookSelection()
        choose(id)
    }
    override func keyDown(with event: NSEvent) {
        guard let action = keymap.action(for: event) else { super.keyDown(with: event); return }
        if event.isARepeat, action.waitsForNextPress { return }
        let acted = action.step(columns: columns) != nil ? step(action) : answer(action, selected?.entry)
        if !acted { super.keyDown(with: event) }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverTracking.map(removeTrackingArea)
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .mouseMoved], owner: self)
        addTrackingArea(area)
        hoverTracking = area
    }
    override func mouseEntered(with event: NSEvent) { pointerMoved() }
    override func mouseMoved(with event: NSEvent) { pointerMoved() }
    override func mouseExited(with event: NSEvent) { pointerMoved() }

    func pointerMoved() {
        guard let window, window.occlusionState.contains(.visible) else { return }
        setHover(hover.moved(to: spot(at: convert(window.convertPoint(fromScreen: pointer()), from: nil))))
    }
    private func spot(at point: NSPoint) -> ClipboardHover.Spot {
        let shown = enclosingScrollView?.documentVisibleRect ?? visibleRect
        guard shown.contains(point), let tile = subviews.lazy.compactMap({ $0 as? ClipboardTile }).first(where: { $0.frame.contains(point) })
        else { return .outside }
        guard let controls = tile.pinControls else { return .row(tile.entry.id) }
        let local = controls.convert(point, from: self)
        if controls.pin.frame.contains(local) { return .pin(tile.entry.id) }
        return controls.pin.frame.union(controls.fire.frame).contains(local) ? .pinBranch(tile.entry.id) : .row(tile.entry.id)
    }
    func setHover(_ new: ClipboardHover) {
        guard new != hover else { return }
        let old = hover
        hover = new
        if case .pin = new { ClipboardTileTooltip.shared.hide() }
        let touched = Set([old.row, new.row].compactMap { $0 })
        tiles.filter { touched.contains($0.entry.id) }.forEach { $0.pinControls?.refresh() }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { pinDrag.update(sender, in: self) }
    override func draggingExited(_ sender: NSDraggingInfo?) { pinDrag.clearMarker() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { pinDrag.drop(sender, in: self) }
    func endPinDrag() { pinDrag.reset() }
}
