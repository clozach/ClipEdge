import AppKit

// Spec: design-system.md § Pictures and motion; checks: tests/SettingsWindowTests.swift.
final class ClipboardPictographView: NSView {
    let story: ClipboardPictographStory
    var rest: CGFloat = 1 { didSet { if animation == nil { progress = rest } } }
    private(set) var progress: CGFloat = 1 { didSet { if progress != oldValue { needsDisplay = true } } }
    var isChosen = false { didSet { if isChosen != oldValue { needsDisplay = true } } }
    var isHovered = false {
        didSet {
            guard isHovered != oldValue else { return }
            needsDisplay = true
            if !isHovered, holdsEnd, animation == nil, progress != rest { settle() }
        }
    }
    var holdsEnd = false
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    private struct Animation { let from: CGFloat, to: CGFloat, start: TimeInterval, duration: TimeInterval, eased: Bool }
    private var animation: Animation?
    private var timer: Timer?
    var isPlaying: Bool { animation != nil }

    init(story: ClipboardPictographStory) {
        self.story = story
        super.init(frame: NSRect(origin: .zero, size: ClipboardDesign.pictograph))
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("Use init(story:)") }

    override var intrinsicContentSize: NSSize { ClipboardDesign.pictograph }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func play() { run(from: 0, to: 1, duration: ClipboardDesign.Motion.story, eased: false) }
    func settle() { run(from: progress, to: rest, duration: ClipboardDesign.Motion.stateChange, eased: true) }
    func show(_ moment: CGFloat) { stop(); progress = moment }

    private func run(from: CGFloat, to: CGFloat, duration: TimeInterval, eased: Bool) {
        guard !reducesMotion(), from != to else { stop(); progress = holdsEnd && isHovered && to == 1 ? 1 : rest; return }
        animation = Animation(from: from, to: to, start: clock(), duration: duration, eased: eased)
        progress = from
        guard timer == nil else { return }
        let ticking = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(ticking, forMode: .common)
        timer = ticking
    }

    func tick(at now: TimeInterval? = nil) {
        guard let animation else { return }
        let elapsed = min(1, max(0, ((now ?? clock()) - animation.start) / animation.duration))
        let f = animation.eased ? elapsed * elapsed * (3 - 2 * elapsed) : elapsed
        progress = animation.from + (animation.to - animation.from) * CGFloat(f)
        guard elapsed >= 1 else { return }
        stop()
        if holdsEnd, animation.to == 1, rest != 1 { if !isHovered { settle() } } else { progress = rest }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        animation = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop(); progress = rest }
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = ClipboardDesign.Radius.control
        let shape = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        NSColor.controlBackgroundColor.setFill()
        shape.fill()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        story.draw(at: progress, in: bounds)
        NSGraphicsContext.restoreGraphicsState()
        let rim = isChosen ? ClipboardDesign.Settings.chosenRim : 1
        let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: rim / 2, dy: rim / 2), xRadius: radius - rim / 2, yRadius: radius - rim / 2)
        edge.lineWidth = rim
        (isChosen ? NSColor.controlAccentColor : isHovered ? ClipboardDesign.Fill.label((0.3, 0.4)) : NSColor.separatorColor).setStroke()
        edge.stroke()
    }
}
