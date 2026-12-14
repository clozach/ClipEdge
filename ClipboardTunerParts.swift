import AppKit

final class ClipboardTunerEntry: NSTextField {
    var onKeyboardMove: (() -> Void)?
    var ring: (() -> (rect: NSRect, radius: CGFloat)?)?
    let typing = UndoManager()
    private var pressThatEntered: NSEvent?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted, let press = NSApp?.currentEvent, press.type == .leftMouseDown { pressThatEntered = press }
        if accepted { onKeyboardMove?() }
        return accepted
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        onKeyboardMove?()
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        pressThatEntered = nil
        onKeyboardMove?()
    }

    override func mouseDown(with event: NSEvent) {
        let entering = currentEditor() == nil || pressThatEntered === event
        pressThatEntered = nil
        super.mouseDown(with: event)
        if entering { currentEditor()?.selectAll(nil) }
        onKeyboardMove?()
    }

    @objc(undoManagerForTextView:) func typingUndoManager(for view: NSTextView) -> UndoManager? { typing }

    func forgetTyping() {
        (currentEditor() as? NSTextView)?.breakUndoCoalescing()
        typing.removeAllActions()
    }

    override func drawFocusRingMask() {
        guard let ring = ring?() else { return super.drawFocusRingMask() }
        NSBezierPath(roundedRect: ring.rect, xRadius: ring.radius, yRadius: ring.radius).fill()
    }

    override var focusRingMaskBounds: NSRect { ring?()?.rect ?? super.focusRingMaskBounds }
}

final class ClipboardTunerHandle: ClipboardSurfaceView {
    var onScrub: ((ClipboardTunerScrub) -> Void)?
    private var dragOrigin: CGFloat?
    private var isHovered = false
    private var hoverArea: NSTrackingArea?
    var isDragging: Bool { dragOrigin != nil }
    var isEnabled = true {
        didSet { if !isEnabled { endHover() }; window?.invalidateCursorRects(for: self) }
    }

    init(symbol: String, glyph: String) {
        super.init(frame: .zero)
        let mark: NSView
        if let image = ClipboardIcons.symbol(symbol, pointSize: 13) {
            let view = NSImageView(image: image)
            view.contentTintColor = .controlAccentColor
            mark = view
        } else {
            let label = NSTextField(labelWithString: glyph)
            label.textColor = .controlAccentColor
            mark = label
        }
        mark.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mark)
        NSLayoutConstraint.activate([mark.centerXAnchor.constraint(equalTo: centerXAnchor), mark.centerYAnchor.constraint(equalTo: centerYAnchor)])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Use init(symbol:glyph:)") }

    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .resizeLeftRight) } }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = isEnabled; tint() }
    override func mouseExited(with event: NSEvent) { isHovered = false; tint() }
    func endHover() { isHovered = false; tint(); updateTrackingAreas() }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        dragOrigin = event.locationInWindow.x
        tint()
        onScrub?(.began)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragOrigin else { return }
        onScrub?(.moved(event.locationInWindow.x - dragOrigin))
    }

    override func mouseUp(with event: NSEvent) {
        guard let dragOrigin else { return }
        self.dragOrigin = nil
        tint()
        onScrub?(.ended(event.locationInWindow.x - dragOrigin))
    }

    private func tint() {
        surface = isHovered || isDragging ? ClipboardSurface(fill: .init(color: .controlAccentColor, opacity: 0.18)) : ClipboardSurface()
    }
}

final class ClipboardTunerMagnet: ClipboardSurfaceView, ClipboardTipSource {
    static let height: CGFloat = 16
    let button: NSButton
    let width: CGFloat
    let key: ClipboardKeyLabel
    private var isHovered = false
    private var hoverArea: NSTrackingArea?
    var shortcutTips: [ClipboardTipAnchor] { [ClipboardTipAnchor(rect: bounds, key: key)] }
    var hoverTips: [ClipboardTipAnchor] { shortcutTips }

    init(glyph: String, key: ClipboardKeyLabel, help: String) {
        self.key = key
        button = NSButton(title: glyph, target: nil, action: nil)
        button.isBordered = false
        button.font = .systemFont(ofSize: 11, weight: .medium)
        width = max(Self.height + 6, ceil(button.intrinsicContentSize.width) + 10)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        button.translatesAutoresizingMaskIntoConstraints = false
        button.refusesFirstResponder = true
        button.toolTip = help
        button.setAccessibilityLabel(help)
        addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(equalToConstant: width),
            heightAnchor.constraint(equalToConstant: Self.height)
        ])
        isHidden = true
        paint()
    }

    required init?(coder: NSCoder) { fatalError("Use init(glyph:key:help:)") }

    override var acceptsFirstResponder: Bool { false }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; paint(); ClipboardShortcutTips.shared.hover(self) }
    override func mouseExited(with event: NSEvent) { isHovered = false; paint(); ClipboardShortcutTips.shared.unhover(self) }
    func endHover() { isHovered = false; paint(); updateTrackingAreas(); ClipboardShortcutTips.shared.unhover(self) }
    override func viewDidHide() { super.viewDidHide(); isHovered = false; paint(); ClipboardShortcutTips.shared.unhover(self) }

    private func paint() {
        surface = isHovered
            ? ClipboardSurface(fill: .init(color: .controlAccentColor, opacity: 0.18), rim: .controlAccentColor, radius: Self.height / 2)
            : .card(radius: Self.height / 2)
    }
}

final class ClipboardTunerHoverRegion: NSView {
    private weak var owner: NSResponder?
    private var area: NSTrackingArea?

    init(owner: NSResponder) {
        self.owner = owner
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
        updateTrackingAreas()
    }

    required init?(coder: NSCoder) { fatalError("Use init(owner:)") }

    var pointerOwner: AnyObject? { area?.owner as AnyObject? }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        area = owner.map { NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: $0) }
        area.map(addTrackingArea)
    }
}

final class ClipboardTunerMagnetLayer: NSView {
    let tuners: [ClipboardTuner]

    @discardableResult static func lay(_ tuners: [ClipboardTuner], over host: NSView) -> ClipboardTunerMagnetLayer {
        precondition(tuners.allSatisfy { $0.isDescendant(of: host) }, "a magnet layer lies over the view that holds its tuners")
        let layer = ClipboardTunerMagnetLayer(tuners: tuners, frame: host.bounds)
        host.addSubview(layer)
        NSLayoutConstraint.activate(tuners.flatMap(layer.place))
        return layer
    }

    private init(tuners: [ClipboardTuner], frame: NSRect) {
        self.tuners = tuners
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Use lay(_:over:)") }

    private func place(_ tuner: ClipboardTuner) -> [NSLayoutConstraint] {
        let (undo, redo, region) = (tuner.undoMagnet, tuner.redoMagnet, tuner.hoverRegion)
        [region, redo, undo].forEach(addSubview)
        let snug = [region.widthAnchor.constraint(equalToConstant: 0), region.heightAnchor.constraint(equalToConstant: 0)]
        snug.forEach { $0.priority = .defaultLow }
        return snug + [
            undo.trailingAnchor.constraint(equalTo: tuner.field.trailingAnchor),
            undo.bottomAnchor.constraint(equalTo: tuner.field.topAnchor, constant: -ClipboardTuner.magnetGap),
            redo.trailingAnchor.constraint(equalTo: undo.leadingAnchor, constant: -ClipboardTuner.magnetSpacing),
            redo.bottomAnchor.constraint(equalTo: undo.bottomAnchor),
            region.leadingAnchor.constraint(lessThanOrEqualTo: tuner.leadingAnchor),
            region.leadingAnchor.constraint(lessThanOrEqualTo: redo.leadingAnchor),
            region.trailingAnchor.constraint(greaterThanOrEqualTo: tuner.trailingAnchor),
            region.trailingAnchor.constraint(greaterThanOrEqualTo: undo.trailingAnchor),
            region.topAnchor.constraint(lessThanOrEqualTo: tuner.topAnchor),
            region.topAnchor.constraint(lessThanOrEqualTo: undo.topAnchor),
            region.topAnchor.constraint(lessThanOrEqualTo: redo.topAnchor),
            region.bottomAnchor.constraint(greaterThanOrEqualTo: tuner.bottomAnchor)
        ]
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}
