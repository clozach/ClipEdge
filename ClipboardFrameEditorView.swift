import AppKit

// Spec: ../../magnet-frame-editor/src/frame-editor.mjs; checks: tests/MagnetFrameTests.swift.
final class ClipboardFrameEditorView: NSView {
    unowned let editor: ClipboardFrameEditor
    let panel = ClipboardFrameEditorPanel()
    private var pointer = MagnetFramePointer.idle
    private var preview: MagnetFrame?
    private var dragStart: MagnetFrame?
    private var dragPoint: CGPoint?

    init(frame: NSRect, editor: ClipboardFrameEditor) {
        self.editor = editor
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        addSubview(panel)
        panel.bind(editor)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var isBusy: Bool {
        switch pointer { case .pressed, .dragging: return true; default: return false }
    }

    func request() -> ClipboardTipSolver.Request? {
        guard let target = editor.target, let source = target.source, source.window === window else { return nil }
        guard var request = ClipboardTipSolver.requests(target.anchors.map { (view: source, anchor: $0) }, in: self, frames: editor.store).first else { return nil }
        request.frame = preview ?? request.frame
        return request
    }

    func geometry() -> ClipboardFrameEditorGeometry? { request().map { ClipboardFrameEditorGeometry(request: $0, frame: $0.frame) } }

    func landing(_ request: ClipboardTipSolver.Request) -> ClipboardTipSolver.Option? {
        guard let content = superview else { return nil }
        let room = (content as? ClipboardTipRoom).map { convert($0.tipRoom, from: content) } ?? bounds
        let obstacles = ClipboardTipObstacles.placed(in: self, from: content).filter { !$0.owner.isDescendant(of: self) }
        return ClipboardTipSolver.options(for: request, room: room, obstacles: obstacles).first
    }

    override func layout() {
        super.layout()
        panel.place(in: bounds, avoiding: geometry()?.rect)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let request = request() else { return }
        let g = ClipboardFrameEditorGeometry(request: request, frame: request.frame), accent = NSColor.controlAccentColor
        let hovered: MagnetFramePart? = { if case .hover(let part) = pointer { return part }; return nil }()
        stroke(NSBezierPath(rect: g.control), .secondaryLabelColor, width: 1, dash: [3, 3])
        stroke(NSBezierPath(rect: g.rect), accent.withAlphaComponent(0.5), width: 1, dash: nil)
        for edge in MagnetSlot.edges {
            let (a, b) = MagnetFrames.edgeSegment(g.rect, edge), path = NSBezierPath()
            path.move(to: a); path.line(to: b)
            let on = g.frame.enabled(edge), width: CGFloat = hovered == .side(edge) ? 5 : on ? 3 : 1
            stroke(path, on ? accent : .tertiaryLabelColor, width: width, dash: on ? nil : [2, 3])
        }
        for corner in MagnetSlot.corners {
            let c = g.circle(corner), r = ClipboardFrameEditorGeometry.circleRadius + (hovered == .circle(corner) ? 1.5 : 0)
            let dot = NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            if g.frame.enabled(corner) { accent.setFill(); dot.fill() } else { stroke(dot, .tertiaryLabelColor, width: 1, dash: nil) }
        }
        for slot in g.frame.ranked { stroke(NSBezierPath(roundedRect: g.box(slot), xRadius: 4, yRadius: 4), accent.withAlphaComponent(0.3), width: 1, dash: nil) }
        if let inside = request.inside, request.instance.kind.insideFollows != nil {
            stroke(NSBezierPath(rect: NSRect(x: inside.maxX - g.tipSize.width, y: inside.midY - g.tipSize.height / 2, width: g.tipSize.width, height: g.tipSize.height)),
                   accent.withAlphaComponent(0.3), width: 1, dash: [2, 2])
        }
        if let option = landing(request) { drawTips(zip(request.keys, option.frames).map { ($0.shown, $1) }, scale: request.scale) }
        let dragged: MagnetSlot? = { if case .dragging(.number(let id), _) = pointer { return id }; return nil }()
        for number in g.numbers { chip(number.rank, at: number.id == dragged ? dragPoint ?? number.center : number.center) }
    }

    private func stroke(_ path: NSBezierPath, _ color: NSColor, width: CGFloat, dash: [CGFloat]?) {
        color.setStroke()
        path.lineWidth = width
        path.lineCapStyle = .round
        if let dash { path.setLineDash(dash, count: dash.count, phase: 0) }
        path.stroke()
    }

    private func chip(_ rank: Int, at center: CGPoint) {
        let r = ClipboardFrameEditorGeometry.chipRadius
        NSColor.controlAccentColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)).fill()
        let text = "\(rank)" as NSString, attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold), .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: attributes)
    }

    private func drawTips(_ tips: [(String, NSRect)], scale: CGFloat) {
        for (key, box) in tips {
            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: box.minX, yBy: box.minY)
            transform.scale(by: scale)
            transform.concat()
            ClipboardTipDrawing.draw(key, in: NSRect(x: 0, y: 0, width: box.width / scale, height: box.height / scale))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    override func mouseMoved(with event: NSEvent) { feed(.move(part(event), point(event)), at: point(event)) }
    override func mouseDown(with event: NSEvent) { feed(.down(part(event), point(event)), at: point(event)) }
    override func mouseDragged(with event: NSEvent) { feed(.move(part(event), point(event)), at: point(event)) }
    override func mouseUp(with event: NSEvent) { feed(.up, at: point(event)) }
    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
    private func part(_ event: NSEvent) -> MagnetFramePart? { geometry()?.part(at: point(event)) }

    func cancelGesture() -> Bool {
        guard isBusy else { return false }
        feed(.cancel, at: nil)
        editor.say("Drag cancelled.")
        return true
    }

    func feed(_ event: MagnetFramePointer.Event, at location: CGPoint?) {
        let (next, effect) = pointer.next(event)
        pointer = next
        dragPoint = location
        switch effect {
        case .begin?: dragStart = editor.frame
        case .drag(let part, let dx, let dy)?:
            guard let start = dragStart, let g = geometry() else { break }
            preview = MagnetFrames.dragFrame(start, part, dx: dx / g.scale, dy: dy / g.scale, target: g.unscaledTarget)
        case .toggle(.number)?: break
        case .toggle(let part)?:
            let after = MagnetFrames.togglePart(editor.frame, part)
            editor.edit({ _ in after }, what: Self.describe(part, on: after))
        case .commit(.number(let from))?:
            if let location, case .number(let to)? = geometry()?.part(at: location), to != from {
                editor.edit({ MagnetFrameStyling.swapSlots($0, from, to) }, what: "Swapped \(from.rawValue) and \(to.rawValue)")
            }
        case .commit?:
            if let after = preview, let start = dragStart {
                preview = nil
                editor.edit({ _ in after }, what: after.outset != start.outset ? "Frame outset \(Int(start.outset)) → \(Int(after.outset)) pt" : "Corner reach \(Int(start.reach)) → \(Int(after.reach)) pt")
            }
        case .revert?, nil: break
        }
        if case .revert? = effect { preview = nil }
        if !isBusy { preview = nil; dragStart = nil }
        needsDisplay = true
        needsLayout = true
    }

    static func describe(_ part: MagnetFramePart, on frame: MagnetFrame) -> String {
        switch part {
        case .circle(let id), .side(let id), .number(let id): return "\(id.rawValue) \(frame.enabled(id) ? "allowed" : "turned off")"
        }
    }
}
