import AppKit
import QuartzCore

enum ClipboardTileStyle { case row, image, compact, color }

final class ClipboardTile: NSControl {
    let entry: ClipboardEntry
    let style: ClipboardTileStyle
    let keymap: ClipboardKeymap
    var imageOnly: Bool { style == .image }
    private var inHistory: Bool { (superview as? ClipboardCanvas)?.home == .search || style == .compact }
    var onPick: (() -> Void)?
    var onMarkClick: ((ClipboardMarkClick) -> Void)?
    var onHover: (() -> Void)?
    var onDelete: (() -> Void)?
    var onOpen: (() -> Void)?
    var asker: () -> ClipboardPreviewAsker? = { nil }
    var isChosen: Bool { (superview as? ClipboardCanvas)?.selectedID == entry.id }
    var isAttached: Bool { (superview as? ClipboardCanvas)?.liftedID == entry.id }
    var isArmed: Bool { (superview as? ClipboardCanvas)?.armedID == entry.id }
    var marking: ClipboardMarking { (superview as? ClipboardCanvas)?.marking() ?? .off }
    var isMarked: Bool { marking.isMarked(entry.id) }
    private(set) var showsCircle = false
    @objc dynamic var markReveal: CGFloat = 0 { didSet { needsDisplay = true } }
    var markGutter: CGFloat { style == .compact ? 26 : 28 }
    var thumbnailScale: CGFloat = 1 { didSet { if thumbnailScale != oldValue { needsDisplay = true } } }
    static func slotBase(_ style: ClipboardTileStyle) -> CGFloat { style == .compact ? 32 : 46 }
    static func leadingSide(_ style: ClipboardTileStyle, scale: CGFloat, slot: ClipboardLeadingSlot) -> CGFloat {
        let base = slotBase(style)
        return slot.side(thumbnail: base * scale, base: base).rounded()
    }
    static func rowHeight(_ style: ClipboardTileStyle, scale: CGFloat, slot: ClipboardLeadingSlot) -> CGFloat {
        let side = leadingSide(style, scale: scale, slot: slot)
        return style == .compact ? max(60, side + 12) : max(101, side + 28)
    }
    var leadingSlot: ClipboardLeadingSlot { entry.picture?.isThumbnail == true ? .thumbnail : .icon }
    var rowHeight: CGFloat { Self.rowHeight(style, scale: thumbnailScale, slot: leadingSlot) }
    var leadingSide: CGFloat { Self.leadingSide(style, scale: thumbnailScale, slot: leadingSlot) }
    static var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static func markSlide(onScreen: Bool, reduceMotion: Bool) -> TimeInterval? { onScreen && !reduceMotion ? 0.2 : nil }
    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
        key == "markReveal" ? CABasicAnimation() : super.defaultAnimation(forKey: key)
    }
    var tooltipSummary: String {
        switch entry.kind {
        case .figma(let copy): return copy.summary
        case .appData(let data): return data.summary
        case .image: return entry.appData == nil ? entry.title : "\(entry.title)\n\(ClipboardAppData.explanation)"
        case .text, .link, .html, .file, .other: return entry.readableText ?? entry.title
        }
    }
    var tooltipDetails: String {
        let leading: [String] = {
            if case .figma(let copy) = entry.kind { return [copy.link.absoluteString] }
            return entry.appData.map { [$0.formatList] } ?? []
        }()
        let typed = ClipboardTypedPreview.choice(for: entry).map { [$0.fact] } ?? []
        return (leading + entry.metadata.lines + typed + [entry.fullDateTimeStamp]).joined(separator: "\n")
    }
    var tooltipText: String { "\(tooltipSummary)\n\(tooltipDetails)" }
    private var tracking: NSTrackingArea?
    private var buttons: (delete: NSButton, open: NSButton)?
    private(set) var pinControls: ClipboardTilePinControls?
    var pinPressOrigin: NSPoint?
    weak var dragCanvas: ClipboardCanvas?

    init(entry: ClipboardEntry, style: ClipboardTileStyle, keymap: ClipboardKeymap) {
        self.entry = entry
        self.style = style
        self.keymap = keymap
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool { onPick?(); return true }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { pinAccessibilityActions() }

    func refreshEntryPresentation() { pinControls?.refresh(); needsDisplay = true }
    override func accessibilityLabel() -> String? {
        if isArmed { return armedLabel }
        if isAttached { return "Click here to cancel pickup of \(entry.title)" }
        let name = style == .color ? entry.swatchColor.map { "Color " + ClipboardColor.hexLabel($0) } ?? entry.title : entry.title
        let status = entry.isUrgent ? ", urgent pin" : entry.isPinned ? ", pinned" : ""
        return "\(name)\(status), copied \(entry.fullDateTimeStamp)"
    }
    override func accessibilityHelp() -> String? {
        inHistory ? nil : ClipboardTileTooltip.legendText(keymap, asker: asker(), spoken: true)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        guard superview != nil else { return }
        if buttons == nil {
            buttons = (makeButton(image: ClipboardIcons.delete, help: keymap.help("Delete permanently…", .delete), key: keymap.key(.delete),
                                  spoken: keymap.spoken(.delete).map { "Delete permanently, \($0)" } ?? "Delete permanently", action: #selector(deleteItem)),
                       makeButton(image: ClipboardIcons.openInPreview, help: keymap.help("Open in Preview", .open), key: keymap.key(.open),
                                  spoken: keymap.spoken(.open).map { "Open in Preview, \($0)" } ?? "Open in Preview", action: #selector(openItem)))
            needsLayout = true
        }
        if pinControls == nil {
            let controls = ClipboardTilePinControls(tile: self)
            addSubview(controls)
            pinControls = controls
        }
        pinControls?.refresh()
        refreshMarking(animated: false)
    }

    private func makeButton(image: NSImage, help: String, key: ClipboardKeyLabel?, spoken: String, action: Selector) -> NSButton {
        let button = ClipboardButton("", image: image, shortcut: key, target: self, action: action)
        if style == .color, let color = entry.swatchColor {
            button.contentTintColor = NSColor(name: nil) { appearance in
                ClipboardColor.labelGray(on: color, over: ClipboardTile.swatchBackground(for: appearance))
            }
        }
        button.toolTip = help
        button.spokenLabel = spoken
        button.refusesFirstResponder = true
        addSubview(button)
        return button
    }
    override func layout() {
        super.layout()
        let control = ClipboardDesign.Height.control, gap = ClipboardDesign.Gap.related
        buttons?.delete.frame = NSRect(x: bounds.width - gap - control, y: gap, width: control, height: control)
        buttons?.open.frame = NSRect(x: bounds.width - gap - control, y: gap + control + gap, width: control, height: control)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        tracking = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self)
        addTrackingArea(tracking!)
    }
    override func mouseEntered(with event: NSEvent) {
        (superview as? ClipboardCanvas)?.pointerMoved()
        onHover?()
        if !inHistory, !marking.isOn { ClipboardTileTooltip.shared.schedule(for: self) }
    }
    func setPinHover(_ overTile: Bool) {
        guard let canvas = superview as? ClipboardCanvas else { return }
        canvas.setHover(canvas.hover.forcingRow(entry.id, overTile))
    }
    override func mouseExited(with event: NSEvent) { (superview as? ClipboardCanvas)?.pointerMoved(); ClipboardTileTooltip.shared.hide(for: self) }
    override func mouseDown(with event: NSEvent) {
        ClipboardTileTooltip.shared.hide()
        if beginUrgentPress(event) { return }
        if let click = ClipboardMarkClick(event.modifierFlags), let onMarkClick { onMarkClick(click) } else { onPick?() }
    }
    override func mouseDragged(with event: NSEvent) { dragUrgentPin(event) }
    override func mouseUp(with event: NSEvent) {
        if endUrgentPress(), bounds.contains(convert(event.locationInWindow, from: nil)) { onPick?() }
    }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { ClipboardTileTooltip.shared.hide(for: self) }
        super.viewWillMove(toWindow: newWindow)
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: inHistory ? .pointingHand : .openHand) }
    @objc private func deleteItem() { ClipboardTileTooltip.shared.hide(); onDelete?() }
    @objc private func openItem() { ClipboardTileTooltip.shared.hide(); onOpen?() }
    private var armedKeys: ClipboardHint? { keymap.key(.delete).map(ClipboardDeletion.one.keys(confirm:)) }
    private var armedLabel: String {
        (["\(entry.title).", ClipboardDeletion.one.question] + [armedKeys?.spoken].compactMap { $0 }).joined(separator: " ")
    }
    func refreshSelection() {
        updateActions()
        pinControls?.refresh()
        setAccessibilitySelected(isChosen)
        setAccessibilityValue(marking.isOn ? (isMarked ? "selected" : "not selected") : nil)
        toolTip = superview == nil ? nil : inHistory ? tooltipText : (marking.isOn && style != .image ? entry.title : nil)
        needsDisplay = true
    }
    func refreshMarking(animated: Bool) {
        let shows = marking.isOn
        if shows != showsCircle {
            showsCircle = shows
            let target: CGFloat = shows ? 1 : 0
            if animated, let duration = Self.markSlide(onScreen: window?.isVisible == true, reduceMotion: Self.reduceMotion()) {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = duration
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    animator().markReveal = target
                }
            } else { markReveal = target }
        }
        refreshSelection()
    }
    private func updateActions() {
        let hidden = !isChosen || isAttached || inHistory || marking.isOn
        buttons?.delete.isHidden = hidden
        buttons?.open.isHidden = hidden
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        defer { drawCircle() }
        let path = imageOnly ? NSBezierPath(rect: rect) : NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
        if style != .color {
            NSColor.controlBackgroundColor.setFill()
            path.fill()
            if isChosen {
                NSColor.controlAccentColor.withAlphaComponent(0.10).setFill()
                path.fill()
            }
            if showsCircle, isMarked {
                NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
                path.fill()
            }
            if isAttached {
                let y = style == .image ? bounds.height - 29 : max(24, bounds.midY - 9)
                drawText("Click here to cancel", in: NSRect(x: 20 + slide, y: y, width: bounds.width - 40 - slide, height: 22), size: 13, color: .secondaryLabelColor)
                NSColor.separatorColor.setStroke()
                path.setLineDash([4, 4], count: 2, phase: 0)
                path.stroke()
                return
            }
        }
        switch style {
        case .color:
            drawColorSwatch(in: rect)
            return
        case .image:
            if let image = entry.thumbnail { drawImage(image, in: rect) }
            let stampRect = NSRect(x: rect.minX, y: rect.maxY - 36, width: rect.width, height: 36)
            NSColor.controlBackgroundColor.setFill()
            NSBezierPath(rect: stampRect).fill()
            drawText(entry.dateTimeStamp, in: NSRect(x: stampRect.minX + 4, y: stampRect.minY + 4, width: stampRect.width - 8, height: 14), size: 10, color: .labelColor)
            drawText(entry.edgeText, in: NSRect(x: stampRect.minX + 4, y: stampRect.minY + 19, width: stampRect.width - 8, height: 14), size: 10, color: .secondaryLabelColor)
        case .row:
            let side = leadingSide, textX = side + 22
            let iconRect = NSRect(x: 11 + slide, y: 14, width: side, height: side)
            let image = entry.thumbnail ?? ClipboardIcons.drawn(entry.kind.iconName)
            if let color = entry.swatchColor { color.setFill(); NSBezierPath(ovalIn: iconRect).fill() }
            else if let image { drawImage(image, in: iconRect) }
            drawText(entry.title, in: NSRect(x: textX + slide, y: 24, width: bounds.width - textX - 38, height: 34), size: 13, color: .labelColor)
            drawText(entry.edgeText, in: NSRect(x: textX + slide, y: 60, width: bounds.width - textX - 38, height: 16), size: 10, color: .secondaryLabelColor, truncation: .byTruncatingMiddle)
            drawText(entry.dateTimeStamp, in: NSRect(x: textX + slide, y: 79, width: bounds.width - textX - 10 - slide, height: 16), size: 10, color: .secondaryLabelColor)
        case .compact:
            let side = leadingSide, textX = side + 18
            let textY = max(24, ((bounds.height - 33) / 2).rounded())
            let textRect = NSRect(x: textX + slide, y: textY, width: bounds.width - textX - 10 - slide, height: 17)
            let edgeRect = NSRect(x: textX + slide, y: textY + 19, width: bounds.width - textX - 10 - slide, height: 14)
            if isArmed {
                drawText(ClipboardDeletion.one.question, in: textRect, size: 13, color: .systemRed)
                armedKeys?.attributed(font: .systemFont(ofSize: 10), color: .systemRed).draw(with: edgeRect.insetBy(dx: 0, dy: -2), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                NSColor.systemRed.setStroke()
                path.lineWidth = 1
                path.stroke()
                return
            }
            let iconRect = NSRect(x: 9 + slide, y: ((bounds.height - side) / 2).rounded() + 1, width: side, height: side)
            if let color = entry.swatchColor { color.setFill(); NSBezierPath(ovalIn: iconRect).fill() }
            else if let image = entry.thumbnail ?? ClipboardIcons.drawn(entry.kind.iconName) {
                drawImage(image, in: iconRect)
            }
            drawText(entry.title, in: textRect, size: 13, color: .labelColor)
            drawText(entry.edgeText, in: edgeRect, size: 10, color: .secondaryLabelColor, truncation: .byTruncatingMiddle)
        }
        if isChosen {
            NSColor.controlAccentColor.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }
    private var slide: CGFloat { style == .image || style == .color ? 0 : (markReveal * markGutter).rounded() }
    var tipTextAreas: [NSRect] {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        func words(_ text: String, _ size: CGFloat, in box: NSRect) -> NSRect {
            let width = ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width)
            return NSRect(x: box.minX, y: box.minY, width: min(box.width, width), height: box.height)
        }
        if isAttached, style != .color {
            return [NSRect(x: 20 + slide, y: style == .image ? bounds.height - 29 : max(24, bounds.midY - 9), width: bounds.width - 40 - slide, height: 22)]
        }
        switch style {
        case .color: return [NSRect(x: rect.minX + 8, y: rect.minY + 8, width: max(0, rect.width - 16), height: rect.height - 16)]
        case .image: return [NSRect(x: rect.minX, y: rect.maxY - 36, width: rect.width, height: 36)]
        case .row:
            let textX = leadingSide + 22 + slide, width = bounds.width - textX - 38
            return [words(entry.title, 13, in: NSRect(x: textX, y: 24, width: width, height: 34)),
                    words(entry.edgeText, 10, in: NSRect(x: textX, y: 60, width: width, height: 16)),
                    words(entry.dateTimeStamp, 10, in: NSRect(x: textX, y: 79, width: bounds.width - textX - 10, height: 16))]
        case .compact:
            let textX = leadingSide + 18 + slide, textY = max(24, ((bounds.height - 33) / 2).rounded()), width = bounds.width - textX - 10
            return [words(isArmed ? ClipboardDeletion.one.question : entry.title, 13, in: NSRect(x: textX, y: textY, width: width, height: 17)),
                    NSRect(x: textX, y: textY + 19, width: width, height: 14)]
        }
    }
    var circleFrame: NSRect {
        let size: CGFloat = 18
        switch style {
        case .image, .color: return NSRect(x: 6, y: 6, width: size, height: size)
        case .row: return NSRect(x: 11, y: (bounds.midY - size / 2).rounded(), width: size, height: size)
        case .compact: return NSRect(x: 9, y: (bounds.midY - size / 2).rounded(), width: size, height: size)
        }
    }
    private func drawCircle() {
        guard markReveal > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setAlpha(markReveal)
        let ring = NSBezierPath(ovalIn: circleFrame.insetBy(dx: 0.75, dy: 0.75))
        if isMarked {
            NSColor.controlAccentColor.setFill()
            NSBezierPath(ovalIn: circleFrame).fill()
            let box = circleFrame, check = NSBezierPath()
            check.move(to: NSPoint(x: box.minX + 5, y: box.minY + 9.5))
            check.line(to: NSPoint(x: box.minX + 8, y: box.minY + 12.5))
            check.line(to: NSPoint(x: box.minX + 13.5, y: box.minY + 6))
            check.lineWidth = 1.8
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            NSColor.white.setStroke()
            check.stroke()
        } else {
            NSColor.controlBackgroundColor.setFill()
            ring.fill()
            ring.lineWidth = 1.5
            NSColor.secondaryLabelColor.setStroke()
            ring.stroke()
        }
        context.restoreGState()
    }
    private func drawImage(_ image: NSImage, in box: NSRect) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(box.width / image.size.width, box.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let destination = NSRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height)
        image.draw(in: destination, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    private func drawText(_ text: String, in rect: NSRect, size: CGFloat, color: NSColor,
                          truncation: NSLineBreakMode = .byTruncatingTail) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = truncation
        (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                              attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: paragraph])
    }
}

extension ClipboardTile: ClipboardTipObstacleSource {
    var tipObstacles: [ClipboardTipObstacle] {
        let words = tipTextAreas.map { ClipboardTipObstacle(rect: $0, owner: self, kind: .text) }
        guard isChosen else { return words }
        let ring: CGFloat = 3
        let edges = [NSRect(x: 0, y: 0, width: bounds.width, height: ring), NSRect(x: 0, y: bounds.height - ring, width: bounds.width, height: ring),
                     NSRect(x: 0, y: 0, width: ring, height: bounds.height), NSRect(x: bounds.width - ring, y: 0, width: ring, height: bounds.height)]
        return words + edges.map { ClipboardTipObstacle(rect: $0, owner: self, kind: .outline) }
    }
}
