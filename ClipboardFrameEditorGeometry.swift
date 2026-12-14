import AppKit

// Spec: ../../magnet-frame-editor/src/frame-editor.mjs; checks: tests/MagnetFrameTests.swift.
struct ClipboardFrameEditorGeometry {
    static let chipRadius: CGFloat = 7, circleRadius: CGFloat = 5, sideReach: CGFloat = 5, chipOutside: CGFloat = 4
    let control: NSRect
    let frame: MagnetFrame
    let scale: CGFloat
    let tipSize: NSSize
    let gap: CGFloat

    init(request: ClipboardTipSolver.Request, frame: MagnetFrame) {
        let first = request.controls[0]
        let top = request.controls.map(\.maxY).max() ?? first.maxY, bottom = request.controls.map(\.minY).min() ?? first.minY
        control = request.sharesRow ? NSRect(x: first.minX, y: bottom, width: first.width, height: top - bottom) : first
        self.frame = frame.scaled(by: request.scale)
        scale = request.scale
        let size = ClipboardTipDrawing.size(request.keys[0].shown)
        tipSize = NSSize(width: size.width * request.scale, height: size.height * request.scale)
        gap = ClipboardDesign.Gap.tip * request.scale
    }

    var rect: NSRect { MagnetFrames.frameRect(control, outset: frame.outset) }
    var unscaledTarget: NSRect { NSRect(x: 0, y: 0, width: control.width / scale, height: control.height / scale) }
    func circle(_ corner: MagnetSlot) -> CGPoint { MagnetFrames.cornerAnchor(rect, corner, reach: frame.reach) }
    func box(_ id: MagnetSlot) -> NSRect { MagnetFrames.slotBox(rect, frame, id, size: tipSize, gap: gap) }

    func chip(_ id: MagnetSlot) -> CGPoint {
        let b = box(id), d: CGPoint
        switch id.anchor?.side {
        case .top?: d = CGPoint(x: 0, y: 1)
        case .bottom?: d = CGPoint(x: 0, y: -1)
        case .right?: d = CGPoint(x: 1, y: 0)
        case .left?: d = CGPoint(x: -1, y: 0)
        case nil: d = id.cornerDirection
        }
        let edge = CGPoint(x: d.x == 0 ? b.midX : d.x < 0 ? b.minX : b.maxX, y: d.y == 0 ? b.midY : d.y < 0 ? b.minY : b.maxY)
        return CGPoint(x: edge.x + d.x * Self.chipOutside, y: edge.y + d.y * Self.chipOutside)
    }

    var numbers: [(id: MagnetSlot, rank: Int, center: CGPoint)] {
        frame.ranked.enumerated().map { (id: $1, rank: $0 + 1, center: chip($1)) }
    }

    func part(at point: CGPoint) -> MagnetFramePart? {
        func near(_ p: CGPoint, _ r: CGFloat) -> Bool { hypot(point.x - p.x, point.y - p.y) <= r }
        if let hit = numbers.last(where: { near($0.center, Self.chipRadius) }) { return .number(hit.id) }
        if let corner = MagnetSlot.corners.first(where: { near(circle($0), Self.circleRadius + 2) }) { return .circle(corner) }
        return MagnetSlot.edges.first { Self.distance(point, MagnetFrames.edgeSegment(rect, $0)) <= Self.sideReach }.map(MagnetFramePart.side)
    }

    static func distance(_ p: CGPoint, _ segment: (CGPoint, CGPoint)) -> CGFloat {
        let (a, b) = segment, dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
        let t = length == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
