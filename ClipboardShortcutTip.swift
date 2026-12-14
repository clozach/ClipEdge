import AppKit

// Spec: design-system.md § Shortcut tips; checks: tests/ShortcutTipTests.swift, tests/TipCoverageTests.swift.
struct ClipboardTipAnchor: Equatable {
    let rect: NSRect
    let key: ClipboardKeyLabel
    var inside: NSRect? = nil
}

protocol ClipboardTipSource: NSView {
    var shortcutTips: [ClipboardTipAnchor] { get }
    var hoverTips: [ClipboardTipAnchor] { get }
    var tipsShareRow: Bool { get }
    var tipKind: ClipboardTipKind { get }
}
extension ClipboardTipSource {
    var tipsShareRow: Bool { false }
    var tipKind: ClipboardTipKind { tipsShareRow ? .tabs : .button }
}

protocol ClipboardTipRoom: NSView {
    var tipRoom: NSRect { get }
}

enum ClipboardTipPlacement: Equatable, CustomStringConvertible {
    case slot(MagnetSlot)
    case inside

    static let above = slot(.topRight), below = slot(.bottomRight), trailing = slot(.rightMiddle), leading = slot(.leftMiddle)

    var description: String {
        switch self {
        case .slot(let id): return id.rawValue
        case .inside: return "inside"
        }
    }

    static func candidates(size: NSSize, control: NSRect, inside: NSRect?, gap: CGFloat,
                           kind: ClipboardTipKind = .field, frame: MagnetFrame? = nil) -> [(frame: NSRect, placement: Self)] {
        ClipboardTipFrames.candidates(size: size, control: control, inside: inside, gap: gap, frame: frame ?? kind.builtIn, insideFollows: kind.insideFollows)
    }

    static func rowCandidates(sizes: [NSSize], controls: [NSRect], gap: CGFloat, frame: MagnetFrame = ClipboardTipKind.tabs.builtIn) -> [(frames: [NSRect], placement: Self)] {
        ClipboardTipFrames.rowCandidates(sizes: sizes, controls: controls, gap: gap, frame: frame)
    }
}

enum ClipboardTipDrawing {
    static let font = NSFont.monospacedDigitSystemFont(ofSize: ClipboardDesign.Text.caption, weight: .medium)
    private static let orFont = NSFont.systemFont(ofSize: ClipboardDesign.Text.caption)
    private static let alternative = " or "

    private static func pieces(_ key: String) -> [String] { key.components(separatedBy: alternative) }
    private static func capWidth(_ piece: String) -> CGFloat {
        let text = ceil((piece as NSString).size(withAttributes: [.font: font]).width)
        return max(ClipboardDesign.Height.tip, text + 2 * ClipboardDesign.Padding.tip)
    }
    private static var orWidth: CGFloat { ceil((alternative as NSString).size(withAttributes: [.font: orFont]).width) }

    static func size(_ key: String) -> NSSize {
        let caps = pieces(key)
        let width = caps.reduce(0) { $0 + capWidth($1) } + orWidth * CGFloat(caps.count - 1)
        return NSSize(width: width, height: ClipboardDesign.Height.tip)
    }

    static func draw(_ key: String, in rect: NSRect) {
        let radius = ClipboardDesign.Radius.tip
        NSColor.windowBackgroundColor.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        var x = rect.minX
        for (index, piece) in pieces(key).enumerated() {
            if index > 0 {
                let attributes: [NSAttributedString.Key: Any] = [.font: orFont, .foregroundColor: NSColor.secondaryLabelColor]
                let or = (alternative as NSString).size(withAttributes: attributes)
                (alternative as NSString).draw(at: NSPoint(x: x, y: round(rect.midY - or.height / 2)), withAttributes: attributes)
                x += orWidth
            }
            let cap = NSRect(x: x, y: rect.minY, width: capWidth(piece), height: rect.height)
            ClipboardKeyCap.fill.setFill()
            NSBezierPath(roundedRect: cap, xRadius: radius, yRadius: radius).fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
            let text = (piece as NSString).size(withAttributes: attributes)
            (piece as NSString).draw(at: NSPoint(x: round(cap.midX - text.width / 2), y: round(cap.midY - text.height / 2)), withAttributes: attributes)
            x = cap.maxX
        }
    }
}

final class ClipboardTipView: NSView {
    let key: ClipboardKeyLabel
    let placement: ClipboardTipPlacement

    init(key: ClipboardKeyLabel, frame: NSRect, scale: CGFloat, placement: ClipboardTipPlacement) {
        self.key = key
        self.placement = placement
        super.init(frame: frame)
        setBoundsSize(NSSize(width: frame.width / scale, height: frame.height / scale))
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) { ClipboardTipDrawing.draw(key.shown, in: bounds) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class ClipboardTipLayer: NSView {
    private(set) var tips: [ClipboardTipView] = []

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }

    var room: NSRect { (superview as? ClipboardTipRoom).map { convert($0.tipRoom, from: $0) } ?? bounds }

    func show(_ placed: [ClipboardTipSolver.Placed]) {
        tips.forEach { $0.removeFromSuperview() }
        tips = placed.map { ClipboardTipView(key: $0.key, frame: $0.frame, scale: $0.scale, placement: $0.placement) }
        tips.forEach(addSubview)
    }
}
