import AppKit

final class ClipboardPublishControl: ClipboardButton {
    var onPress: (() -> Void)?
    var onVisibilityChange: (() -> Void)?
    private var isBright = false
    private(set) var progress: Double?
    var postValueChange: (ClipboardPublishControl) -> Void = { NSAccessibility.post(element: $0, notification: .valueChanged) }
    private var announcedPercent: Int?
    static let key = ClipboardKeyLabel(shown: "⇧⌘P", spoken: "Shift-Command-P")

    init() {
        super.init(frame: .zero)
        font = .systemFont(ofSize: ClipboardDesign.Text.label, weight: .medium)
        keyEquivalent = "p"
        keyEquivalentModifierMask = [.command, .shift]
        target = self
        action = #selector(pressed)
        shortcutKey = Self.key
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    static func name(of title: String) -> String {
        title.hasSuffix(" " + key.shown) ? String(title.dropLast(key.shown.count + 1)) : title
    }

    func apply(_ presentation: PublishPresentation) {
        let changed = isHidden == presentation.isVisible
        let shown = Self.name(of: presentation.title)
        let resized = changed || name != shown || isEnabled != presentation.isEnabled
        name = shown
        toolTip = presentation.help
        setAccessibilityHelp(presentation.help)
        setAccessibilityValue(presentation.percent.map { "\($0) percent" })
        if presentation.percent != announcedPercent {
            announcedPercent = presentation.percent
            if presentation.percent != nil { postValueChange(self) }
        }
        isEnabled = presentation.isEnabled
        isHidden = !presentation.isVisible
        isBright = presentation.emphasis == .bright
        progress = presentation.percent == nil ? nil : min(max(presentation.progress ?? 0, 0), 1)
        needsDisplay = true
        if resized { superview?.needsLayout = true }
        if changed { onVisibilityChange?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isBright else { return super.draw(dirtyRect) }
        let red: CGFloat = isHighlighted && isEnabled ? 0.70 : (isHovered && isEnabled ? 0.94 : 0.84)
        func pink(_ alpha: CGFloat) -> NSColor { NSColor(srgbRed: red, green: 0.05, blue: 0.40, alpha: alpha) }
        let radius = ClipboardDesign.Radius.control
        let shape = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        if let progress {
            pink(0.55).setFill()
            shape.fill()
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            pink(1).setFill()
            NSRect(x: 0, y: 0, width: bounds.width * progress, height: bounds.height).fill(using: .sourceOver)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            pink(isEnabled ? 1 : 0.55).setFill()
            shape.fill()
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: ClipboardDesign.Text.label), .foregroundColor: NSColor.white]
        let size = (name as NSString).size(withAttributes: attributes)
        (name as NSString).draw(at: NSPoint(x: round((bounds.width - size.width) / 2), y: round((bounds.height - size.height) / 2)), withAttributes: attributes)
    }

    @discardableResult func handleKey(_ event: NSEvent) -> Bool {
        guard !isHidden, ClipboardChord(key: .letter("p", position: 35),
                                      modifiers: .exactly([.command, .shift])).matches(event) else { return false }
        if isEnabled && !event.isARepeat { performClick(nil) }
        return true
    }

    @objc private func pressed() { onPress?() }
}
