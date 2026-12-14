import AppKit

// Spec: design-system.md § Buttons; checks: tests/DesignTests.swift, tests/SingleLabelTests.swift.
class ClipboardButton: NSButton, ClipboardTipSource {
    enum Variant: Equatable { case plain, primary, destructive }
    static let imageGap: CGFloat = 4

    var variant = Variant.plain { didSet { needsDisplay = true } }
    var shortcutKey: ClipboardKeyLabel? {
        didSet {
            guard shortcutKey != oldValue else { return }
            refreshLabel()
            ClipboardShortcutTips.shared.sourceChanged(self)
        }
    }
    var spokenLabel: String? { didSet { refreshLabel() } }
    var name = "" { didSet { if name != oldValue { contentChanged() } } }
    var picture: NSImage? { didSet { if picture !== oldValue { contentChanged() } } }
    var keyedTitle: ClipboardKeyedTitle {
        get { ClipboardKeyedTitle(name: name, key: shortcutKey) }
        set { name = newValue.name; shortcutKey = newValue.key }
    }
    private(set) var isHovered = false
    private var hoverArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setButtonType(.momentaryPushIn)
        isBordered = false
        super.title = ""
        super.image = nil
        name = ""
        font = .systemFont(ofSize: ClipboardDesign.Text.label)
        imagePosition = .imageLeading
        refreshLabel()
    }
    convenience init(_ name: String, image: NSImage? = nil, shortcut: ClipboardKeyLabel? = nil, variant: Variant = .plain,
                     target: AnyObject? = nil, action: Selector? = nil) {
        self.init(frame: .zero)
        self.name = name
        picture = image
        shortcutKey = shortcut
        self.variant = variant
        self.target = target
        self.action = action
        contentChanged()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var title: String {
        get { super.title }
        set { name = newValue; super.title = "" }
    }
    override var attributedTitle: NSAttributedString {
        get { super.attributedTitle }
        set { name = newValue.string; super.title = "" }
    }
    override var image: NSImage? {
        get { super.image }
        set { picture = newValue; super.image = nil }
    }
    override var font: NSFont? { didSet { contentChanged() } }
    override var state: NSControl.StateValue { didSet { needsDisplay = true } }
    override var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
            ClipboardShortcutTips.shared.sourceChanged(self)
        }
    }
    override var isHidden: Bool { didSet { if isHidden { hover(false) } } }
    private func contentChanged() {
        invalidateIntrinsicContentSize()
        refreshLabel()
        needsDisplay = true
    }
    private func refreshLabel() {
        let shown = name.isEmpty ? picture?.accessibilityDescription ?? "" : name
        setAccessibilityLabel(spokenLabel ?? ClipboardKeyedTitle(name: shown, key: shortcutKey).spoken)
    }

    var contentWidth: CGFloat {
        let words = name.isEmpty ? 0 : ceil((name as NSString).size(withAttributes: [.font: shownFont]).width)
        let pictureWidth = picture.map { ceil($0.size.width) } ?? 0
        return words + pictureWidth + (words > 0 && pictureWidth > 0 ? Self.imageGap : 0)
    }
    override var intrinsicContentSize: NSSize {
        let control = ClipboardDesign.Height.control
        if name.isEmpty, let picture { return NSSize(width: max(control, ceil(picture.size.width)), height: control) }
        return NSSize(width: contentWidth + 2 * ClipboardDesign.Padding.button, height: control)
    }
    override func sizeToFit() { setFrameSize(intrinsicContentSize) }
    func width(fitting names: [String]) -> CGFloat {
        let pictureWidth = picture.map { ceil($0.size.width) } ?? 0
        let words = names.map { name in ceil((name as NSString).size(withAttributes: [.font: shownFont]).width) }.max() ?? 0
        return words + pictureWidth + (words > 0 && pictureWidth > 0 ? Self.imageGap : 0) + 2 * ClipboardDesign.Padding.button
    }
    private var shownFont: NSFont { font ?? .systemFont(ofSize: ClipboardDesign.Text.label) }

    var isFilled: Bool { variant == .primary || state == .on }
    var groundColor: NSColor {
        guard isFilled else {
            let extra = !isEnabled ? 0 : isHighlighted ? ClipboardDesign.Fill.press : isHovered ? ClipboardDesign.Fill.hover : 0
            return ClipboardDesign.Fill.label(ClipboardDesign.Fill.button, adding: extra)
        }
        let accent = NSColor.controlAccentColor
        guard isEnabled else { return accent.withAlphaComponent(0.4) }
        if isHighlighted { return accent.blended(withFraction: 0.2, of: .black) ?? accent }
        return isHovered ? accent.blended(withFraction: 0.12, of: .white) ?? accent : accent
    }
    var wordColor: NSColor {
        if isFilled { return isEnabled ? .white : NSColor.white.withAlphaComponent(0.75) }
        if let contentTintColor { return isEnabled ? contentTintColor : contentTintColor.withAlphaComponent(0.4) }
        switch variant {
        case .destructive: return isEnabled ? .systemRed : NSColor.systemRed.withAlphaComponent(0.4)
        case .plain, .primary: return isEnabled ? .labelColor : .tertiaryLabelColor
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = ClipboardDesign.Radius.control
        groundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        drawContent(color: wordColor)
    }
    private func drawContent(color: NSColor) {
        let attributes: [NSAttributedString.Key: Any] = [.font: shownFont, .foregroundColor: color]
        var x = round(bounds.midX - contentWidth / 2)
        if let picture {
            let size = picture.size
            let rect = NSRect(x: x, y: round(bounds.midY - size.height / 2), width: size.width, height: size.height)
            Self.tinted(picture, color).draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += ceil(size.width) + Self.imageGap
        }
        guard !name.isEmpty else { return }
        let words = (name as NSString).size(withAttributes: attributes)
        (name as NSString).draw(at: NSPoint(x: x, y: round(bounds.midY - words.height / 2)), withAttributes: attributes)
    }
    static func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
        guard image.isTemplate else { return image }
        return NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    override func drawFocusRingMask() {
        let radius = ClipboardDesign.Radius.control
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
    override var focusRingMaskBounds: NSRect { bounds }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverArea.map(removeTrackingArea)
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { hover(false) }
        super.viewWillMove(toWindow: newWindow)
    }
    func hover(_ over: Bool) {
        guard isHovered != over else { return }
        isHovered = over
        needsDisplay = true
        if over { ClipboardShortcutTips.shared.hover(self) } else { ClipboardShortcutTips.shared.unhover(self) }
    }
    override func resetCursorRects() {
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled, event.chordModifiers.isEmpty, [36, 76, 49].contains(event.keyCode) else { return super.keyDown(with: event) }
        if !event.isARepeat { performClick(nil) }
    }

    var shortcutTips: [ClipboardTipAnchor] {
        guard isEnabled, let shortcutKey else { return [] }
        return [ClipboardTipAnchor(rect: bounds, key: shortcutKey)]
    }
    var hoverTips: [ClipboardTipAnchor] { shortcutTips }
}
