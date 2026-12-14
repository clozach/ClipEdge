import AppKit

// Spec: ../../magnet-frame-editor/src/frame-model.mjs; checks: tests/MagnetFrameTests.swift.
enum MagnetSlot: String, CaseIterable, Codable {
    case topLeft = "top-left", topCenter = "top-center", topRight = "top-right"
    case rightTop = "right-top", rightMiddle = "right-middle", rightBottom = "right-bottom"
    case bottomRight = "bottom-right", bottomCenter = "bottom-center", bottomLeft = "bottom-left"
    case leftBottom = "left-bottom", leftMiddle = "left-middle", leftTop = "left-top"
    case tl, tr, br, bl

    enum Side: Equatable { case top, right, bottom, left }
    enum Align: Equatable { case start, center, end }

    static let corners: [MagnetSlot] = [.tl, .tr, .br, .bl]
    static let edges: [MagnetSlot] = Array(allCases.prefix(12))
    static let slotIDs: [MagnetSlot] = edges + corners
    static let defaultOrder: [MagnetSlot] = [
        .topCenter, .bottomCenter, .topLeft, .topRight, .bottomLeft, .bottomRight,
        .rightMiddle, .leftMiddle, .rightTop, .leftTop, .rightBottom, .leftBottom,
        .tr, .tl, .br, .bl,
    ]

    var isCorner: Bool { Self.corners.contains(self) }

    var anchor: (side: Side, align: Align)? {
        guard !isCorner else { return nil }
        let parts = rawValue.split(separator: "-").map(String.init)
        let side: Side = ["top": .top, "right": .right, "bottom": .bottom][parts[0]] ?? .left
        let align: Align = parts[1] == "center" || parts[1] == "middle" ? .center : parts[1] == "left" || parts[1] == "top" ? .start : .end
        return (side, align)
    }

    var cornerDirection: CGPoint {
        switch self {
        case .tl: return CGPoint(x: -1, y: 1)
        case .tr: return CGPoint(x: 1, y: 1)
        case .br: return CGPoint(x: 1, y: -1)
        default: return CGPoint(x: -1, y: -1)
        }
    }
}

struct MagnetFrame: Equatable {
    var outset: CGFloat = 0
    var reach: CGFloat = 0
    var corners: [MagnetSlot: Bool] = Dictionary(uniqueKeysWithValues: MagnetSlot.corners.map { ($0, true) })
    var sides: [MagnetSlot: Bool] = Dictionary(uniqueKeysWithValues: MagnetSlot.edges.map { ($0, true) })
    var order: [MagnetSlot] = MagnetSlot.defaultOrder

    func enabled(_ id: MagnetSlot) -> Bool { (id.isCorner ? corners[id] : sides[id]) ?? true }
    var ranked: [MagnetSlot] { order.filter(enabled) }
    func scaled(by scale: CGFloat) -> MagnetFrame { var frame = self; frame.outset *= scale; frame.reach *= scale; return frame }
}

enum MagnetFramePart: Equatable {
    case circle(MagnetSlot)
    case side(MagnetSlot)
    case number(MagnetSlot)
}

enum MagnetFrames {
    static let magnetGap: CGFloat = 9

    struct Slot: Equatable {
        let id: MagnetSlot
        let box: NSRect
        var isCorner: Bool { id.isCorner }
    }

    static func defaultFrame() -> MagnetFrame { MagnetFrame() }

    static func outsetRange(_ target: NSRect) -> ClosedRange<CGFloat> {
        -floor(min(target.width, target.height) / 2)...max(target.width, target.height)
    }

    static func roundHalfUp(_ value: CGFloat) -> CGFloat { (value + 0.5).rounded(.down) }

    static func clampTo(_ value: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat { max(range.lowerBound, min(range.upperBound, value)) }

    static func frameRect(_ target: NSRect, outset: CGFloat) -> NSRect {
        let o = clampTo(outset, outsetRange(target))
        return o == 0 ? target : NSRect(x: target.minX - o, y: target.minY - o, width: target.width + 2 * o, height: target.height + 2 * o)
    }

    static func reachRange(_ frameHeight: CGFloat) -> ClosedRange<CGFloat> { -frameHeight / 2.squareRoot()...frameHeight }

    static func cornerPoint(_ rect: NSRect, _ corner: MagnetSlot) -> CGPoint {
        let d = corner.cornerDirection
        return CGPoint(x: d.x < 0 ? rect.minX : rect.maxX, y: d.y < 0 ? rect.minY : rect.maxY)
    }

    static func cornerAnchor(_ rect: NSRect, _ corner: MagnetSlot, reach: CGFloat) -> CGPoint {
        let step = clampTo(reach, reachRange(rect.height)) / 2.squareRoot()
        let p = cornerPoint(rect, corner), d = corner.cornerDirection
        return CGPoint(x: p.x + d.x * step, y: p.y + d.y * step)
    }

    static func edgeSegment(_ rect: NSRect, _ edge: MagnetSlot) -> (CGPoint, CGPoint) {
        guard let (side, align) = edge.anchor else { return (.zero, .zero) }
        if side == .top || side == .bottom {
            let y = side == .top ? rect.maxY : rect.minY, w = rect.width / 3
            let third: CGFloat = align == .start ? 0 : align == .center ? 1 : 2
            return (CGPoint(x: rect.minX + w * third, y: y), CGPoint(x: rect.minX + w * (third + 1), y: y))
        }
        let x = side == .left ? rect.minX : rect.maxX, h = rect.height / 3
        let third: CGFloat = align == .start ? 0 : align == .center ? 1 : 2
        return (CGPoint(x: x, y: rect.maxY - h * third), CGPoint(x: x, y: rect.maxY - h * (third + 1)))
    }

    static func sideSlot(_ rect: NSRect, _ edge: MagnetSlot, size: NSSize, gap: CGFloat = magnetGap) -> NSRect {
        guard let (side, align) = edge.anchor else { return .null }
        if side == .top || side == .bottom {
            let x = align == .start ? rect.minX : align == .center ? rect.midX - size.width / 2 : rect.maxX - size.width
            return NSRect(x: x, y: side == .top ? rect.maxY + gap : rect.minY - gap - size.height, width: size.width, height: size.height)
        }
        let y = align == .start ? rect.maxY - size.height : align == .center ? rect.midY - size.height / 2 : rect.minY
        return NSRect(x: side == .left ? rect.minX - gap - size.width : rect.maxX + gap, y: y, width: size.width, height: size.height)
    }

    static func cornerSlot(_ rect: NSRect, _ corner: MagnetSlot, reach: CGFloat, size: NSSize) -> NSRect {
        let c = cornerAnchor(rect, corner, reach: reach)
        return NSRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
    }

    static func slotBox(_ rect: NSRect, _ frame: MagnetFrame, _ id: MagnetSlot, size: NSSize, gap: CGFloat = magnetGap) -> NSRect {
        id.isCorner ? cornerSlot(rect, id, reach: frame.reach, size: size) : sideSlot(rect, id, size: size, gap: gap)
    }

    static func allowedSlots(_ rect: NSRect, _ frame: MagnetFrame, size: NSSize, gap: CGFloat = magnetGap) -> [Slot] {
        frame.ranked.map { Slot(id: $0, box: slotBox(rect, frame, $0, size: size, gap: gap)) }
    }

    static func keepClear(_ target: NSRect, _ frame: MagnetFrame) -> NSRect {
        frame.outset < 0 ? frameRect(target, outset: frame.outset) : target
    }

    static func covers(_ slot: Slot, _ clear: NSRect) -> Bool { !slot.isCorner && slot.box.intersection(clear).hasArea }

    static func placeMagnet(_ target: NSRect, _ frame: MagnetFrame, size: NSSize, view: NSRect, margin: CGFloat = 8, gap: CGFloat = magnetGap) -> Slot? {
        let room = view.insetBy(dx: margin, dy: margin), clear = keepClear(target, frame)
        return allowedSlots(frameRect(target, outset: frame.outset), frame, size: size, gap: gap).first { room.contains($0.box) && !covers($0, clear) }
    }

    static func promote(_ frame: MagnetFrame, _ id: MagnetSlot) -> MagnetFrame {
        var next = frame
        next.order = [id] + frame.order.filter { $0 != id }
        return next
    }

    static func togglePart(_ frame: MagnetFrame, _ part: MagnetFramePart) -> MagnetFrame {
        var next = frame
        switch part {
        case .circle(let corner): next.corners[corner] = !frame.enabled(corner)
        case .side(let edge): next.sides[edge] = !frame.enabled(edge)
        case .number: break
        }
        return next
    }

    static func dragFrame(_ start: MagnetFrame, _ part: MagnetFramePart, dx: CGFloat, dy: CGFloat, target: NSRect) -> MagnetFrame {
        var next = start
        switch part {
        case .circle(let corner):
            let d = corner.cornerDirection
            let along = (dx * d.x + dy * d.y) / 2.squareRoot()
            next.reach = roundHalfUp(clampTo(start.reach + along, reachRange(frameRect(target, outset: start.outset).height)))
        case .side(let edge):
            let n: CGPoint = [.top: CGPoint(x: 0, y: 1), .right: CGPoint(x: 1, y: 0), .bottom: CGPoint(x: 0, y: -1)][edge.anchor?.side ?? .left] ?? CGPoint(x: -1, y: 0)
            next.outset = roundHalfUp(clampTo(start.outset + dx * n.x + dy * n.y, outsetRange(target)))
            next.reach = clampTo(start.reach, reachRange(frameRect(target, outset: next.outset).height))
        case .number: break
        }
        return next
    }
}
