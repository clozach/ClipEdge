import AppKit

enum ClipboardTunerScrub {
    case began
    case moved(CGFloat)
    case ended(CGFloat)
}

final class ClipboardTuner: NSControl, NSTextFieldDelegate {
    static let fieldHeight: CGFloat = 22
    static let handleWidth: CGFloat = 22
    static let labelGap: CGFloat = 2
    static let magnetGap: CGFloat = 9
    static let labelClearance: CGFloat = 8
    static let magnetSpacing: CGFloat = 4
    static let arrowCoalescing: TimeInterval = 1

    let spec: ClipboardTunerSpec
    private(set) var history: ClipboardTunerHistory
    var value: Double { scrubbing?.live ?? history.current }
    var isScrubbing: Bool { scrubbing != nil }
    var onChange: ((Double) -> Void)?
    var group: [ClipboardTuner] { (undoMagnet.superview as? ClipboardTunerMagnetLayer)?.tuners ?? [self] }
    let titleLabel: NSTextField
    let field = ClipboardSurfaceView(frame: .zero)
    let handle: ClipboardTunerHandle
    let divider = ClipboardSurfaceView(frame: .zero)
    let entry = ClipboardTunerEntry(frame: .zero)
    let undoMagnet: ClipboardTunerMagnet
    let redoMagnet: ClipboardTunerMagnet
    private(set) lazy var hoverRegion = ClipboardTunerHoverRegion(owner: self)
    var undoButton: NSButton { undoMagnet.button }
    var redoButton: NSButton { redoMagnet.button }
    var keyView: NSView { entry }
    var magnetsRevealed: Bool { !undoMagnet.isHidden || !redoMagnet.isHidden }
    private let clock: () -> TimeInterval
    private let dragHelp: String
    private let typeHelp = "Click or Tab in to type a number; ↑ and ↓ nudge it, ⇧ for ten at a time. Return keeps it."
    private var lastArrowPress: TimeInterval?
    private var scrubbing: (start: Double, live: Double)?
    private var isHovered = false
    private var keyObservers: [NSObjectProtocol] = []

    init(spec: ClipboardTunerSpec, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.spec = spec
        self.clock = clock
        history = ClipboardTunerHistory(current: spec.defaultValue)
        titleLabel = NSTextField(wrappingLabelWithString: spec.label)
        handle = ClipboardTunerHandle(symbol: spec.symbol, glyph: spec.glyph)
        let name = spec.label.lowercased()
        undoMagnet = ClipboardTunerMagnet(glyph: "↺", key: ClipboardKeyLabel(shown: "⌘Z", spoken: "Command–Z"), help: "Undo the last change to \(name), Command–Z")
        redoMagnet = ClipboardTunerMagnet(glyph: "↻", key: ClipboardKeyLabel(shown: "⇧⌘Z", spoken: "Shift–Command–Z"), help: "Redo the change to \(name) you undid, Shift–Command–Z")
        dragHelp = "Drag left or right to change \(name) (\(spec.text(spec.minimum))–\(spec.text(spec.maximum)))"
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: ClipboardDesign.Text.label)
        titleLabel.textColor = .labelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        field.translatesAutoresizingMaskIntoConstraints = false
        paintField()
        handle.translatesAutoresizingMaskIntoConstraints = false
        handle.toolTip = dragHelp
        handle.onScrub = { [weak self] in self?.scrub($0) }
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.surface = ClipboardSurface(fill: .init(color: .separatorColor))
        entry.translatesAutoresizingMaskIntoConstraints = false
        entry.isBordered = false
        entry.drawsBackground = false
        entry.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        entry.delegate = self
        entry.cell?.usesSingleLineMode = true
        entry.cell?.wraps = false
        entry.cell?.isScrollable = true
        entry.setAccessibilityLabel(spec.accessibilityLabel)
        entry.toolTip = typeHelp
        entry.onKeyboardMove = { [weak self] in self?.keyboardMoved() }
        entry.ring = { [weak self] in
            guard let self else { return nil }
            return (self.field.convert(self.field.bounds, to: self.entry), self.field.surface.radius)
        }
        undoButton.target = self
        undoButton.action = #selector(undo)
        redoButton.target = self
        redoButton.action = #selector(redo)
        addSubview(titleLabel)
        addSubview(field)
        [handle, divider, entry].forEach(field.addSubview)
        let slots = undoMagnet.width + Self.magnetSpacing + redoMagnet.width
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -(slots + Self.labelClearance)),
            field.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: Self.labelGap),
            field.leadingAnchor.constraint(equalTo: leadingAnchor),
            field.trailingAnchor.constraint(equalTo: trailingAnchor),
            field.bottomAnchor.constraint(equalTo: bottomAnchor),
            field.heightAnchor.constraint(equalToConstant: Self.fieldHeight),
            handle.leadingAnchor.constraint(equalTo: field.leadingAnchor),
            handle.topAnchor.constraint(equalTo: field.topAnchor),
            handle.bottomAnchor.constraint(equalTo: field.bottomAnchor),
            handle.widthAnchor.constraint(equalToConstant: Self.handleWidth),
            divider.leadingAnchor.constraint(equalTo: handle.trailingAnchor),
            divider.topAnchor.constraint(equalTo: field.topAnchor),
            divider.bottomAnchor.constraint(equalTo: field.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            entry.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 6),
            entry.trailingAnchor.constraint(equalTo: field.trailingAnchor, constant: -6),
            entry.centerYAnchor.constraint(equalTo: field.centerYAnchor)
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(spec.label)
        render()
    }

    required init?(coder: NSCoder) { fatalError("Use init(spec:)") }

    func attach(_ info: ClipboardInfoButton) {
        addSubview(info)
        let words = ceil((spec.label as NSString).size(withAttributes: [.font: titleLabel.font!]).width)
        NSLayoutConstraint.activate([info.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor, constant: words + ClipboardDesign.Gap.caption),
                                     info.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor)])
    }
    deinit { keyObservers.forEach(NotificationCenter.default.removeObserver) }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }

    override var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            if !isEnabled, hasKeyboardFocus { window?.makeFirstResponder(nil) }
            entry.isEnabled = isEnabled
            handle.isEnabled = isEnabled
            handle.toolTip = isEnabled ? dragHelp : nil
            entry.toolTip = isEnabled ? typeHelp : nil
            alphaValue = isEnabled ? 1 : 0.5
            refreshMagnets()
        }
    }

    private func paintField() {
        field.surface = ClipboardSurface(fill: .init(color: .controlBackgroundColor), rim: hasKeyboardFocus ? .controlAccentColor : .separatorColor,
                                         radius: 6, clips: true)
    }

    func submit(_ value: Double) { record(spec.clamped(value)) }

    func load(_ value: Double) {
        let value = spec.clamped(value)
        guard scrubbing == nil, value != self.value else { return }
        lastArrowPress = nil
        history.load(value)
        render()
    }

    private func record(_ value: Double) {
        lastArrowPress = nil
        guard value != self.value else { render(); return }
        history.submit(value)
        settled()
    }

    @objc func undo() {
        if hasKeyboardFocus, entry.typing.canUndo { entry.typing.undo(); return }
        guard scrubbing == nil, history.undo() else { return }
        lastArrowPress = nil
        settled()
    }

    @objc func redo() {
        if hasKeyboardFocus, entry.typing.canRedo { entry.typing.redo(); return }
        guard scrubbing == nil, history.redo() else { return }
        lastArrowPress = nil
        settled()
    }

    private func settled() {
        render()
        onChange?(value)
    }

    private func render() {
        show(value)
        refreshMagnets()
    }

    private func show(_ value: Double) {
        entry.stringValue = spec.text(value)
        entry.setAccessibilityValue(spec.text(value))
        entry.forgetTyping()
    }

    private func submitTyped() {
        if let typed = spec.parsed(entry.stringValue) { record(typed) } else { render() }
    }

    func submitDraft() {
        guard let editor = entry.currentEditor() else { return }
        submitTyped()
        editor.selectAll(nil)
    }

    private func nudge(_ presses: Int, large: Bool) {
        let now = clock()
        let coalesces = lastArrowPress.map { now - $0 < Self.arrowCoalescing } ?? false
        let next = spec.nudged(value, by: presses, large: large)
        let steps = history.past.count
        if coalesces { history.amend(next) } else { history.submit(next) }
        let stepOpen = coalesces ? history.past.count == steps : history.past.count > steps
        lastArrowPress = stepOpen ? now : nil
        settled()
        entry.currentEditor()?.selectAll(nil)
    }

    private func scrub(_ scrub: ClipboardTunerScrub) {
        switch scrub {
        case .began:
            lastArrowPress = nil
            scrubbing = (value, value)
        case .moved(let points):
            guard let scrubbing else { return }
            let live = spec.scrubbed(from: scrubbing.start, points: points)
            guard live != scrubbing.live else { return }
            self.scrubbing = (scrubbing.start, live)
            show(live)
            onChange?(live)
        case .ended(let points):
            guard let scrubbing else { return }
            self.scrubbing = nil
            history.submit(spec.scrubbed(from: scrubbing.start, points: points))
            settled()
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            submitTyped()
            textView.selectAll(nil)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            render()
            window?.makeFirstResponder(nil)
            return true
        case #selector(NSResponder.moveUp(_:)): nudge(1, large: false); return true
        case #selector(NSResponder.moveDown(_:)): nudge(-1, large: false); return true
        case #selector(NSResponder.moveUpAndModifySelection(_:)): nudge(1, large: true); return true
        case #selector(NSResponder.moveDownAndModifySelection(_:)): nudge(-1, large: true); return true
        default: return false
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) { submitTyped() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let command = ClipboardFieldEditing.command(for: event)
        guard hasKeyboardFocus, command == .undo || command == .redo,
              !(command == .undo ? entry.typing.canUndo : entry.typing.canRedo) else { return super.performKeyEquivalent(with: event) }
        if !event.isARepeat { command == .redo ? redo() : undo() }
        return true
    }

    var hasKeyboardFocus: Bool {
        guard let responder = window?.firstResponder else { return false }
        if responder === entry { return true }
        if let editor = responder as? NSTextView, editor.delegate === entry { return true }
        return (responder as? NSView)?.isDescendant(of: self) == true
    }

    private func keyboardMoved() {
        for tuner in group {
            tuner.paintField()
            tuner.refreshMagnets()
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        keyObservers = newWindow.map { window in
            [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map {
                NotificationCenter.default.addObserver(forName: $0, object: window, queue: nil) { [weak self] _ in self?.keyboardMoved() }
            }
        } ?? []
    }

    private var keyboardElsewhere: Bool { group.contains { $0 !== self && $0.hasKeyboardFocus } }

    private func refreshMagnets() {
        let revealed = isEnabled && (hasKeyboardFocus || (isHovered && !keyboardElsewhere))
        undoMagnet.isHidden = !(revealed && history.canUndo)
        redoMagnet.isHidden = !(revealed && history.canRedo)
    }

    func performHoveredChord(_ event: NSEvent) -> Bool {
        let command = ClipboardFieldEditing.command(for: event)
        guard isEnabled, isHovered, !keyboardElsewhere, command == .undo ? history.canUndo : (command == .redo && history.canRedo) else { return false }
        if !event.isARepeat { command == .redo ? redo() : undo() }
        return true
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; refreshMagnets() }
    override func mouseExited(with event: NSEvent) { isHovered = false; refreshMagnets() }

    override func mouseDown(with event: NSEvent) {
        guard field.bounds.contains(field.convert(event.locationInWindow, from: nil)) else { return super.mouseDown(with: event) }
        if entry.currentEditor() == nil { window?.makeFirstResponder(entry) }
    }

    func keepsKeyboard(forPressOn view: NSView) -> Bool {
        [field, undoMagnet, redoMagnet].contains { view.isDescendant(of: $0) }
    }

    func endHover() {
        isHovered = false
        hoverRegion.updateTrackingAreas()
        handle.endHover()
        [undoMagnet, redoMagnet].forEach { $0.endHover() }
        refreshMagnets()
    }
}
