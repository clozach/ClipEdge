import AppKit

enum ClipboardResizeHandle: CaseIterable, Equatable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight

    enum Side { case low, high }

    var horizontal: Side? {
        switch self {
        case .left, .topLeft, .bottomLeft: return .low
        case .right, .topRight, .bottomRight: return .high
        case .top, .bottom: return nil
        }
    }
    var vertical: Side? {
        switch self {
        case .bottom, .bottomLeft, .bottomRight: return .low
        case .top, .topLeft, .topRight: return .high
        case .left, .right: return nil
        }
    }

    init?(horizontal: Side?, vertical: Side?) {
        guard let match = Self.allCases.first(where: { $0.horizontal == horizontal && $0.vertical == vertical }) else { return nil }
        self = match
    }

    func resized(_ start: NSRect, by delta: NSPoint, minimum: NSSize, within limit: NSRect) -> NSRect {
        var frame = start
        if let side = horizontal {
            let (low, high) = Self.move(side, start.minX, start.maxX, by: delta.x, least: minimum.width, limit: limit.minX...limit.maxX)
            frame.origin.x = low; frame.size.width = high - low
        }
        if let side = vertical {
            let (low, high) = Self.move(side, start.minY, start.maxY, by: delta.y, least: minimum.height, limit: limit.minY...limit.maxY)
            frame.origin.y = low; frame.size.height = high - low
        }
        return frame
    }

    private static func move(_ side: Side, _ low: CGFloat, _ high: CGFloat, by delta: CGFloat, least: CGFloat,
                             limit: ClosedRange<CGFloat>) -> (CGFloat, CGFloat) {
        switch side {
        case .low:
            let farthest = min(limit.lowerBound, low), nearest = max(high - least, low)
            return (min(max((low + delta).rounded(), farthest), nearest), high)
        case .high:
            let nearest = min(low + least, high), farthest = max(limit.upperBound, high)
            return (low, min(max((high + delta).rounded(), nearest), farthest))
        }
    }

    var cursor: NSCursor {
        if #available(macOS 15.0, *) { return NSCursor.frameResize(position: position, directions: .all) }
        switch self {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        case .topLeft, .topRight, .bottomLeft, .bottomRight: return .crosshair
        }
    }

    @available(macOS 15.0, *)
    private var position: NSCursor.FrameResizePosition {
        switch self {
        case .left: return .left
        case .right: return .right
        case .top: return .top
        case .bottom: return .bottom
        case .topLeft: return .topLeft
        case .topRight: return .topRight
        case .bottomLeft: return .bottomLeft
        case .bottomRight: return .bottomRight
        }
    }
}

final class ClipboardHistoryResizeFrame: NSView {
    static let band: CGFloat = 5
    static let corner: CGFloat = 16
    var onBegin: ((ClipboardResizeHandle) -> Void)?
    var onDrag: ((NSPoint) -> Void)?
    var onEnd: (() -> Void)?
    var pointer: (NSEvent) -> NSPoint = { _ in NSEvent.mouseLocation }
    private struct Drag { let handle: ClipboardResizeHandle; let start: NSPoint }
    private var drag: Drag?
    override var isFlipped: Bool { true }

    private var perWindowPoint: CGFloat {
        let window = convert(NSSize(width: 1, height: 1), to: nil).width
        return window > 0 ? 1 / window : 1
    }

    func handle(at point: NSPoint) -> ClipboardResizeHandle? {
        guard bounds.contains(point) else { return nil }
        let band = Self.band * perWindowPoint, corner = Self.corner * perWindowPoint
        let left = point.x < bounds.minX + band, right = point.x >= bounds.maxX - band
        let top = point.y < bounds.minY + band, bottom = point.y >= bounds.maxY - band
        guard left || right || top || bottom else { return nil }
        let across = top || bottom, along = left || right
        let horizontal: ClipboardResizeHandle.Side? = left || (across && point.x < bounds.minX + corner) ? .low
            : right || (across && point.x >= bounds.maxX - corner) ? .high : nil
        let vertical: ClipboardResizeHandle.Side? = bottom || (along && point.y >= bounds.maxY - corner) ? .low
            : top || (along && point.y < bounds.minY + corner) ? .high : nil
        return ClipboardResizeHandle(horizontal: horizontal, vertical: vertical)
    }

    func rects(for handle: ClipboardResizeHandle) -> [NSRect] {
        let band = Self.band * perWindowPoint, corner = Self.corner * perWindowPoint, b = bounds
        let lowX = b.minX, highX = b.maxX - band, topY = b.minY, bottomY = b.maxY - band
        switch handle {
        case .left: return [NSRect(x: lowX, y: topY + corner, width: band, height: b.height - 2 * corner)]
        case .right: return [NSRect(x: highX, y: topY + corner, width: band, height: b.height - 2 * corner)]
        case .top: return [NSRect(x: lowX + corner, y: topY, width: b.width - 2 * corner, height: band)]
        case .bottom: return [NSRect(x: lowX + corner, y: bottomY, width: b.width - 2 * corner, height: band)]
        case .topLeft: return [NSRect(x: lowX, y: topY, width: corner, height: band), NSRect(x: lowX, y: topY, width: band, height: corner)]
        case .topRight: return [NSRect(x: b.maxX - corner, y: topY, width: corner, height: band), NSRect(x: highX, y: topY, width: band, height: corner)]
        case .bottomLeft: return [NSRect(x: lowX, y: bottomY, width: corner, height: band), NSRect(x: lowX, y: b.maxY - corner, width: band, height: corner)]
        case .bottomRight: return [NSRect(x: b.maxX - corner, y: bottomY, width: corner, height: band), NSRect(x: highX, y: b.maxY - corner, width: band, height: corner)]
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return nil }
        return handle(at: convert(point, from: superview)) == nil ? nil : self
    }

    override func resetCursorRects() {
        for handle in ClipboardResizeHandle.allCases { rects(for: handle).forEach { addCursorRect($0, cursor: handle.cursor) } }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let handle = handle(at: convert(event.locationInWindow, from: nil)) else { return super.mouseDown(with: event) }
        drag = Drag(handle: handle, start: pointer(event))
        window?.disableCursorRects()
        handle.cursor.push()
        onBegin?(handle)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        let now = pointer(event)
        onDrag?(NSPoint(x: now.x - drag.start.x, y: now.y - drag.start.y))
    }

    override func mouseUp(with event: NSEvent) {
        guard drag != nil else { return }
        mouseDragged(with: event)
        drag = nil
        NSCursor.pop()
        window?.enableCursorRects()
        window?.invalidateCursorRects(for: self)
        onEnd?()
    }
}
