import AppKit

final class ClipboardHistoryFooter: NSView {
    struct Item {
        let keyed: ClipboardKeyedTitle
        let help: String
        let action: () -> Void
        init(title: ClipboardKeyedTitle, help: String, action: @escaping () -> Void) { keyed = title; self.help = help; self.action = action }
        var title: String { keyed.plain }
    }
    var items: [Item] = [] { didSet { rebuild() } }
    var hint = ClipboardHint([]) {
        didSet {
            hintLabel.attributedStringValue = hint.attributed(font: hintLabel.font!, color: .secondaryLabelColor, alignment: .right)
            hintLabel.setAccessibilityLabel(hint.spoken)
            needsLayout = true; superview?.needsLayout = true
        }
    }
    var hintText: String { hint.plain }
    var hintFrame: NSRect { hintLabel.frame }
    static let rowHeight: CGFloat = 38
    static let hintRowHeight: CGFloat = 20
    static let buttonRowStep: CGFloat = ClipboardDesign.Height.control + ClipboardDesign.Gap.related
    private var buttons: [ClipboardButton] = []
    private let hintLabel = NSTextField(labelWithString: "")
    let versionLabel = ClipboardVersionCorner.make(identifier: "palette.version")
    private let rule = NSBox()
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        rule.boxType = .separator
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.alignment = .right
        [rule, hintLabel, versionLabel].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func rebuild() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = items.enumerated().map { index, item in
            let button = ClipboardButton(item.keyed.name, shortcut: item.keyed.key, target: self, action: #selector(pressed(_:)))
            button.tag = index
            button.refusesFirstResponder = true
            button.toolTip = item.help
            button.spokenLabel = item.help
            addSubview(button)
            return button
        }
        needsLayout = true
        superview?.needsLayout = true
    }
    @objc private func pressed(_ sender: NSButton) {
        guard items.indices.contains(sender.tag) else { return }
        items[sender.tag].action()
    }
    private func buttonFrames(width: CGFloat) -> [NSRect] {
        let margin = ClipboardDesign.groupInset, height = ClipboardDesign.Height.control
        var frames: [NSRect] = [], x = margin, y = (Self.rowHeight - height) / 2
        for button in buttons {
            let wanted = button.intrinsicContentSize.width
            if x > margin, x + wanted > width - margin { x = margin; y += Self.buttonRowStep }
            frames.append(NSRect(x: x, y: y, width: wanted, height: height))
            x += wanted + ClipboardDesign.Gap.related
        }
        return frames
    }
    var shownButtonFrames: [NSRect] { buttons.map(\.frame) }
    private func plan(width: CGFloat) -> (frames: [NSRect], buttonsHeight: CGFloat, hintBeside: Bool) {
        let frames = buttonFrames(width: width)
        let rows = Set(frames.map(\.minY)).count
        let words = ceil(hint.attributed(font: hintLabel.font!, color: .secondaryLabelColor).size().width)
        let afterButtons = frames.last.map { $0.maxX + ClipboardDesign.Gap.separate } ?? ClipboardDesign.groupInset
        return (frames, Self.rowHeight + CGFloat(max(0, rows - 1)) * Self.buttonRowStep, afterButtons + words + ClipboardDesign.groupInset <= width)
    }
    func preferredHeight(for width: CGFloat) -> CGFloat {
        let plan = plan(width: width)
        return plan.buttonsHeight + (plan.hintBeside ? 0 : Self.hintRowHeight)
    }
    override func layout() {
        super.layout()
        rule.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
        let plan = plan(width: bounds.width)
        zip(buttons, plan.frames).forEach { $0.frame = $1 }
        let margin = ClipboardDesign.groupInset
        if plan.hintBeside {
            let last = plan.frames.last ?? NSRect(x: 0, y: (Self.rowHeight - ClipboardDesign.Height.control) / 2, width: 0, height: ClipboardDesign.Height.control)
            let x = plan.frames.isEmpty ? margin : last.maxX + ClipboardDesign.Gap.separate
            hintLabel.frame = NSRect(x: x, y: round(last.midY - 9), width: max(0, bounds.width - x - margin), height: 18)
        }
        let inset = ClipboardVersionCorner.rightInset(clearingCornerOfScreenRadius: ClipboardDesign.Radius.palette, in: self)
        versionLabel.frame = ClipboardVersionCorner.frame(of: versionLabel, inFlipped: bounds, rightInset: inset, footAbove: 0)
        if !plan.hintBeside {
            let end = versionLabel.superview === self ? versionLabel.frame.minX - ClipboardDesign.Gap.related : bounds.width - margin
            hintLabel.frame = NSRect(x: margin, y: plan.buttonsHeight, width: max(0, end - margin), height: 18)
        }
    }
}
