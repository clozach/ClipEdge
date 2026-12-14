import AppKit

final class ClipboardTilePinControls: NSView {
    private weak var tile: ClipboardTile?
    let pin = ClipboardPushpinButton()
    let fire = ClipboardPushpinButton()
    private var canvas: ClipboardCanvas? { tile?.superview as? ClipboardCanvas }

    init(tile: ClipboardTile) {
        self.tile = tile
        super.init(frame: tile.bounds)
        autoresizingMask = [.width, .height]
        pin.tile = tile
        pin.glyph = "📌"
        fire.glyph = "🔥"
        pin.shortcut = tile.keymap.key(.togglePin)
        fire.shortcut = tile.keymap.key(.toggleUrgency)
        for button in [pin, fire] {
            button.isBordered = false
            button.refusesFirstResponder = true
            button.target = self
            addSubview(button)
        }
        pin.action = #selector(togglePin)
        fire.action = #selector(toggleUrgency)
        setAccessibilityElement(false)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { true }

    func setPinHover(_ over: Bool) {
        guard let tile, let canvas else { return }
        canvas.setHover(canvas.hover.forcingPin(tile.entry.id, over))
    }

    func refresh() {
        guard let tile, let canvas else { isHidden = true; return }
        let pinned = tile.entry.isPinned
        let overTile = canvas.hover.row == tile.entry.id, overPin = canvas.hover == .pin(tile.entry.id)
        isHidden = !(overTile || (canvas.pinsOnly && pinned))
        pin.stuck = canvas.pinsOnly && pinned && !overPin
        pin.active = pinned
        fire.isHidden = !canvas.pinsOnly || !pinned || !overPin
        fire.active = tile.entry.isUrgent
        let pinName = pinned ? "Unpin" : "Pin"
        let urgencyName = fire.active ? "Remove urgency" : "Mark urgent"
        pin.toolTip = tile.keymap.help(pinName, .togglePin)
        fire.toolTip = tile.keymap.help(urgencyName, .toggleUrgency)
        pin.setAccessibilityLabel(pinName + " " + tile.entry.title)
        fire.setAccessibilityLabel(urgencyName)
        pin.setAccessibilityValue(pinned)
        fire.setAccessibilityValue(fire.active)
        pin.chosen = canvas.selected === tile
        fire.chosen = pin.chosen
        if overPin, !isHidden { ClipboardShortcutTips.shared.hover(pin) } else { ClipboardShortcutTips.shared.unhover(pin) }
    }

    override func layout() {
        super.layout()
        pin.frame = NSRect(x: floor(bounds.midX - 13), y: 1, width: 26, height: 22)
        let width = fire.preferredWidth
        if pin.frame.minX >= width + 11 {
            fire.frame = NSRect(x: pin.frame.minX - 9 - width, y: pin.frame.minY, width: width, height: 22)
        } else {
            fire.frame = NSRect(x: max(1, min(bounds.midX - width / 2, bounds.width - 34 - width)),
                                y: pin.frame.maxY + 9, width: width, height: 22)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
    @objc private func togglePin() {
        guard let tile, let canvas else { return }
        ClipboardTileTooltip.shared.hide()
        canvas.onTogglePin(tile.entry)
    }
    @objc private func toggleUrgency() {
        guard let tile, let canvas, canvas.pinsOnly, tile.entry.isPinned else { return }
        ClipboardTileTooltip.shared.hide()
        canvas.onToggleUrgency(tile.entry)
    }
}

final class ClipboardPushpinButton: NSButton, ClipboardTipSource {
    weak var tile: ClipboardTile?
    var glyph = ""
    var shortcut: ClipboardKeyLabel?
    var chosen = false
    var stuck = false { didSet { if oldValue != stuck { needsDisplay = true } } }
    var active = false { didSet { if oldValue != active { needsDisplay = true } } }
    private var trackingPin = false
    private let labelFont = NSFont.systemFont(ofSize: 17)
    var preferredWidth: CGFloat { ceil((glyph as NSString).size(withAttributes: [.font: labelFont]).width) + 10 }
    var shortcutTips: [ClipboardTipAnchor] { chosen ? hoverTips : [] }
    var hoverTips: [ClipboardTipAnchor] { shortcut.map { [ClipboardTipAnchor(rect: bounds, key: $0)] } ?? [] }
    var tipKind: ClipboardTipKind { .tile }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        title = ""
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        if !stuck {
            let radius = ClipboardDesign.Radius.concentric(outer: ClipboardDesign.Radius.control, inset: 1.5)
            let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: radius, yRadius: radius)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 1.5
            shadow.shadowOffset = NSSize(width: 0, height: -0.5)
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
            shadow.set()
            (active || isHighlighted ? NSColor.controlAccentColor : .controlBackgroundColor).setFill()
            box.fill()
            NSGraphicsContext.restoreGraphicsState()
            (active ? NSColor.controlAccentColor : .secondaryLabelColor).setStroke()
            box.stroke()
        }
        ClipboardKeyedTitle(name: glyph, key: nil).draw(centeredIn: bounds, font: labelFont, color: .labelColor)
    }
    override func mouseDown(with event: NSEvent) {
        trackingPin = tile?.beginUrgentPress(event) == true
        if trackingPin { highlight(true) } else { super.mouseDown(with: event) }
    }
    override func mouseDragged(with event: NSEvent) {
        if trackingPin { tile?.dragUrgentPin(event) } else { super.mouseDragged(with: event) }
    }
    override func mouseUp(with event: NSEvent) {
        guard trackingPin else { super.mouseUp(with: event); return }
        trackingPin = false
        highlight(false)
        if tile?.endUrgentPress() == true, bounds.contains(convert(event.locationInWindow, from: nil)) {
            _ = sendAction(action, to: target)
        }
    }
}

extension ClipboardTile {
    func pinAccessibilityActions() -> [NSAccessibilityCustomAction] {
        guard let canvas = superview as? ClipboardCanvas else { return [] }
        var actions = [NSAccessibilityCustomAction(name: entry.isPinned ? "Unpin" : "Pin") { [weak self, weak canvas] in
            guard let self, let canvas else { return false }
            canvas.onTogglePin(self.entry)
            return true
        }]
        guard canvas.pinsOnly, entry.isPinned else { return actions }
        actions.append(NSAccessibilityCustomAction(name: entry.isUrgent ? "Remove urgency" : "Mark urgent") { [weak self, weak canvas] in
            guard let self, let canvas, canvas.pinsOnly, self.entry.isPinned else { return false }
            canvas.onToggleUrgency(self.entry)
            return true
        })
        guard entry.isUrgent else { return actions }
        for (name, offset) in [("Move urgent pin earlier", -1), ("Move urgent pin later", 1)] {
            guard urgentNeighbor(offset, in: canvas) != nil else { continue }
            actions.append(NSAccessibilityCustomAction(name: name) { [weak self, weak canvas] in
                guard let self, let canvas, let target = self.urgentNeighbor(offset, in: canvas) else { return false }
                canvas.onMoveUrgent(self.entry.id, target.id, offset > 0)
                return true
            })
        }
        return actions
    }
    private func urgentNeighbor(_ offset: Int, in canvas: ClipboardCanvas) -> ClipboardEntry? {
        guard canvas.pinsOnly, entry.isUrgent else { return nil }
        let visible = canvas.tiles.filter { $0.entry.isUrgent }
        guard let index = visible.firstIndex(where: { $0 === self }), visible.indices.contains(index + offset) else { return nil }
        return visible[index + offset].entry
    }
}
