import AppKit

// Spec: design-system.md § Settings; checks: tests/RevealTests.swift, tests/SettingsWindowTests.swift.
final class ClipboardPictographTile: NSView {
    let picture: ClipboardPictographView
    let label: NSTextField
    let name: String
    var isChosen = false { didSet { refresh() } }
    var isEnabled = true { didSet { if !isEnabled { hover(false) }; refresh(); window?.invalidateCursorRects(for: self) } }
    var onPress: (() -> Void)?
    private var hoverArea: NSTrackingArea?
    static let height = ClipboardDesign.pictograph.height + ClipboardDesign.Gap.caption + ClipboardDesign.Settings.rowLabel

    init(story: ClipboardPictographStory, name: String, spoken: String, role: NSAccessibility.Role) {
        picture = ClipboardPictographView(story: story)
        label = NSTextField(labelWithString: name)
        self.name = name
        super.init(frame: NSRect(x: 0, y: 0, width: 72, height: Self.height))
        label.font = .systemFont(ofSize: ClipboardDesign.Text.label)
        label.alignment = .center
        label.setAccessibilityElement(false)
        [picture, label].forEach(addSubview)
        place()
        setAccessibilityElement(true)
        setAccessibilityRole(role)
        setAccessibilityLabel(name)
        setAccessibilityHelp(spoken)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("Use init(story:name:spoken:role:)") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    private func place() {
        let size = ClipboardDesign.pictograph
        label.frame = NSRect(x: 0, y: 0, width: bounds.width, height: ClipboardDesign.Settings.rowLabel)
        picture.frame = NSRect(x: round((bounds.width - size.width) / 2), y: label.frame.maxY + ClipboardDesign.Gap.caption, width: size.width, height: size.height)
    }

    private func refresh() {
        picture.isChosen = isChosen
        label.textColor = isChosen ? .labelColor : .secondaryLabelColor
        alphaValue = isEnabled ? 1 : 0.4
        setAccessibilityEnabled(isEnabled)
        if accessibilityRole() != .button { setAccessibilityValue(isChosen ? 1 : 0) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverArea.map(removeTrackingArea)
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }
    func hover(_ over: Bool) {
        guard picture.isHovered != (over && isEnabled) else { return }
        picture.isHovered = over && isEnabled
        if picture.isHovered { picture.play() }
    }
    override func mouseDown(with event: NSEvent) { if isEnabled { onPress?() } }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onPress?()
        return true
    }
}

final class ClipboardPictographChoices: NSView {
    enum Mode { case single, multiple, action }
    struct Choice { let story: ClipboardPictographStory; let name: String; let spoken: String }
    let mode: Mode
    let tiles: [ClipboardPictographTile]
    private(set) var active = 0 { didSet { if active != oldValue { noteFocusRingMaskChanged() } } }
    var onPress: ((Int) -> Void)?

    init(_ mode: Mode, title: String, choices: [Choice]) {
        self.mode = mode
        let role: NSAccessibility.Role = mode == .single ? .radioButton : mode == .multiple ? .checkBox : .button
        tiles = choices.map { ClipboardPictographTile(story: $0.story, name: $0.name, spoken: $0.spoken, role: role) }
        super.init(frame: NSRect(x: 0, y: 0, width: 216, height: ClipboardPictographTile.height))
        translatesAutoresizingMaskIntoConstraints = false
        for (index, tile) in tiles.enumerated() {
            tile.onPress = { [weak self] in self?.press(index) }
            addSubview(tile)
        }
        place()
        setAccessibilityElement(mode != .action)
        setAccessibilityRole(mode == .single ? .radioGroup : .group)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError("Use init(_:title:choices:)") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: mode == .action ? 72 : NSView.noIntrinsicMetric, height: ClipboardPictographTile.height)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    private func place() {
        let column = bounds.width / CGFloat(max(1, tiles.count))
        for (index, tile) in tiles.enumerated() {
            tile.frame = NSRect(x: round(CGFloat(index) * column), y: 0, width: round(column), height: bounds.height)
        }
    }

    func choose(_ chosen: Set<Int>) {
        for (index, tile) in tiles.enumerated() { tile.isChosen = chosen.contains(index) }
        if mode == .single, let first = chosen.first { active = first }
    }
    func enable(_ enabled: (Int) -> Bool) {
        for (index, tile) in tiles.enumerated() { tile.isEnabled = enabled(index) }
        if window?.firstResponder === self, !tiles.contains(where: \.isEnabled) { window?.makeFirstResponder(nil) }
    }

    private func press(_ index: Int) {
        guard tiles.indices.contains(index), tiles[index].isEnabled else { return }
        active = index
        onPress?(index)
    }

    override var acceptsFirstResponder: Bool { tiles.contains(where: \.isEnabled) }
    override var canBecomeKeyView: Bool { acceptsFirstResponder && !isHiddenOrHasHiddenAncestor }
    override func becomeFirstResponder() -> Bool {
        guard acceptsFirstResponder else { return false }
        if !tiles.indices.contains(active) || !tiles[active].isEnabled {
            active = tiles.firstIndex { $0.isChosen && $0.isEnabled } ?? tiles.firstIndex(where: \.isEnabled) ?? 0
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard event.chordModifiers.isEmpty else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 123, 124:
            let step = event.keyCode == 123 ? -1 : 1
            var next = active + step
            while tiles.indices.contains(next), !tiles[next].isEnabled { next += step }
            guard tiles.indices.contains(next) else { return }
            active = next
            if mode == .single { onPress?(next) }
        case 49, 36, 76:
            if !event.isARepeat { press(active) }
        default: super.keyDown(with: event)
        }
    }

    var focusRect: NSRect {
        guard tiles.indices.contains(active) else { return .zero }
        let tile = tiles[active]
        return convert(tile.picture.frame, from: tile)
    }
    override func drawFocusRingMask() {
        let radius = ClipboardDesign.Radius.control
        NSBezierPath(roundedRect: focusRect, xRadius: radius, yRadius: radius).fill()
    }
    override var focusRingMaskBounds: NSRect { focusRect }
}
