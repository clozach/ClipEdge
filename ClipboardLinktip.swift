import AppKit

// Spec: design-system.md § Words; the glossary's Linktip; checks: tests/SettingsWindowTests.swift.
final class ClipboardInfoButton: NSView {
    let topic: String
    let text: String
    private(set) var isOpen = false
    private var pointerInside = false
    private var tipHovered = false
    private var hoverArea: NSTrackingArea?
    private var generation = 0
    static var after: (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    private static weak var shown: ClipboardInfoButton?

    init(topic: String, text: String) {
        self.topic = topic
        self.text = text
        super.init(frame: NSRect(x: 0, y: 0, width: ClipboardDesign.Settings.info, height: ClipboardDesign.Settings.info))
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("About \(topic)")
        setAccessibilityHelp(text)
        toolTip = nil
    }
    required init?(coder: NSCoder) { fatalError("Use init(topic:text:)") }

    override var intrinsicContentSize: NSSize { NSSize(width: ClipboardDesign.Settings.info, height: ClipboardDesign.Settings.info) }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }
    var hasKeyboard: Bool { window?.firstResponder === self }

    override func draw(_ dirtyRect: NSRect) {
        let lit = isOpen || pointerInside || hasKeyboard
        guard let symbol = ClipboardIcons.symbol("info.circle", pointSize: 12) else { return }
        let size = symbol.size
        let rect = NSRect(x: round(bounds.midX - size.width / 2), y: round(bounds.midY - size.height / 2), width: size.width, height: size.height)
        ClipboardButton.tinted(symbol, lit ? .labelColor : .secondaryLabelColor).draw(in: rect)
    }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: bounds).fill() }
    override var focusRingMaskBounds: NSRect { bounds }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverArea.map(removeTrackingArea)
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseEntered(with event: NSEvent) { pointer(inside: true) }
    override func mouseExited(with event: NSEvent) { pointer(inside: false) }
    func pointer(inside: Bool) {
        pointerInside = inside
        needsDisplay = true
        if inside { later(ClipboardDesign.Linktip.opens) { $0.open() } } else { leaveSoon() }
    }
    func tip(hovered: Bool) {
        tipHovered = hovered
        if !hovered { leaveSoon() } else { generation += 1 }
    }
    private func leaveSoon() {
        later(ClipboardDesign.Linktip.grace) { button in
            if !button.pointerInside, !button.tipHovered, !button.hasKeyboard { button.close() }
        }
    }
    private func later(_ delay: TimeInterval, _ work: @escaping (ClipboardInfoButton) -> Void) {
        generation += 1
        let mark = generation
        Self.after(delay) { [weak self] in
            guard let self, self.generation == mark else { return }
            work(self)
        }
    }

    override func becomeFirstResponder() -> Bool { generation += 1; open(); return true }
    override func resignFirstResponder() -> Bool {
        if !pointerInside, !tipHovered { close() }
        needsDisplay = true
        return true
    }
    override func mouseDown(with event: NSEvent) { isOpen ? close() : open() }
    override func keyDown(with event: NSEvent) {
        guard event.chordModifiers.isEmpty, [36, 76, 49].contains(event.keyCode) else { return super.keyDown(with: event) }
        if !event.isARepeat { isOpen ? close() : open() }
    }
    override func accessibilityPerformPress() -> Bool { isOpen ? close() : open(); return true }

    func open() {
        guard window != nil, !isHiddenOrHasHiddenAncestor else { return }
        if let other = Self.shown, other !== self { other.close() }
        isOpen = true
        Self.shown = self
        ClipboardLinktipLayer.show(for: self)
        needsDisplay = true
    }
    func close() {
        guard isOpen else { return }
        isOpen = false
        tipHovered = false
        if Self.shown === self { Self.shown = nil }
        window.flatMap(ClipboardLinktipLayer.layer(in:))?.removeFromSuperview()
        needsDisplay = true
    }
    @discardableResult static func closeOpen(in window: NSWindow?) -> Bool {
        guard let shown, shown.window === window, shown.isOpen else { return false }
        shown.close()
        return true
    }
    static var open: ClipboardInfoButton? { shown?.isOpen == true ? shown : nil }
}

final class ClipboardLinktipLayer: NSView {
    let bubble = ClipboardSurfaceView(frame: .zero)
    let label = NSTextField(wrappingLabelWithString: "")
    private weak var owner: ClipboardInfoButton?
    private var area: NSTrackingArea?

    static func layer(in window: NSWindow) -> ClipboardLinktipLayer? {
        window.contentView?.subviews.compactMap { $0 as? ClipboardLinktipLayer }.first
    }

    static func show(for owner: ClipboardInfoButton) {
        guard let content = owner.window?.contentView else { return }
        let layer = layer(in: owner.window!) ?? ClipboardLinktipLayer(frame: content.bounds)
        if content.subviews.last !== layer { content.addSubview(layer, positioned: .above, relativeTo: nil) }
        layer.frame = content.bounds
        layer.present(owner)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        bubble.surface = ClipboardSurface(fill: .init(color: .windowBackgroundColor), rim: .separatorColor, radius: ClipboardDesign.Radius.control)
        bubble.layer?.shadowOpacity = 0.18
        bubble.layer?.shadowRadius = 6
        bubble.layer?.shadowOffset = CGSize(width: 0, height: -2)
        label.font = .systemFont(ofSize: ClipboardDesign.Text.caption)
        label.textColor = .labelColor
        label.setAccessibilityElement(false)
        bubble.addSubview(label)
        addSubview(bubble)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("Use show(for:)") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func accessibilityChildren() -> [Any]? { [] }

    private func present(_ owner: ClipboardInfoButton) {
        self.owner = owner
        label.stringValue = owner.text
        let pad = ClipboardDesign.Linktip.padding, widest = ClipboardDesign.Linktip.width - 2 * pad
        let fitted = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: widest, height: .greatestFiniteMagnitude))
        let text = NSSize(width: ceil(min(widest, fitted.width)), height: ceil(fitted.height))
        let size = NSSize(width: text.width + 2 * pad, height: text.height + 2 * pad)
        let anchor = convert(owner.bounds, from: owner), gap = ClipboardDesign.Gap.caption, edge = ClipboardDesign.Gap.related
        var origin = NSPoint(x: anchor.minX, y: anchor.minY - gap - size.height)
        if origin.y < edge { origin.y = anchor.maxY + gap }
        origin.x = min(max(edge, origin.x), max(edge, bounds.width - edge - size.width))
        bubble.frame = NSRect(origin: NSPoint(x: round(origin.x), y: round(origin.y)), size: size)
        label.frame = NSRect(x: pad, y: pad, width: text.width, height: text.height)
        area.map(bubble.removeTrackingArea)
        let tracking = NSTrackingArea(rect: bubble.bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        bubble.addTrackingArea(tracking)
        area = tracking
    }

    override func mouseEntered(with event: NSEvent) { owner?.tip(hovered: true) }
    override func mouseExited(with event: NSEvent) { owner?.tip(hovered: false) }
}
