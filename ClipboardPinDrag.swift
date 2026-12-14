import AppKit

final class ClipboardPinDrag {
    static let type = NSPasteboard.PasteboardType("local.codex.ClipEdge.urgent-pin")
    struct Destination: Equatable {
        let id: UUID
        let after: Bool
        let line: NSRect
    }
    weak var source: ClipboardTile?
    private let marker = NSView()

    init() {
        marker.wantsLayer = true
        marker.setAccessibilityElement(false)
    }

    static func destination(at point: NSPoint, moving: UUID, in canvas: ClipboardCanvas) -> Destination? {
        guard canvas.pinsOnly, canvas.tiles.contains(where: { $0.entry.id == moving && $0.entry.isUrgent }),
              let target = canvas.tiles.first(where: { $0.frame.insetBy(dx: -3, dy: -3).contains(point) }),
              target.entry.isUrgent, moving != target.entry.id else { return nil }
        let frame = target.frame
        if canvas.columns > 1 {
            let after = point.x >= frame.midX
            return Destination(id: target.entry.id, after: after,
                               line: NSRect(x: after ? frame.maxX - 2 : frame.minX, y: frame.minY, width: 2, height: frame.height))
        }
        let after = point.y >= frame.midY
        return Destination(id: target.entry.id, after: after,
                           line: NSRect(x: frame.minX, y: after ? frame.maxY - 2 : frame.minY, width: frame.width, height: 2))
    }

    private func destination(_ sender: NSDraggingInfo, in canvas: ClipboardCanvas) -> Destination? {
        guard let source, sender.draggingSource as? ClipboardTile === source else { return nil }
        let point = canvas.convert(sender.draggingLocation, from: nil)
        return Self.destination(at: point, moving: source.entry.id, in: canvas)
    }

    func update(_ sender: NSDraggingInfo, in canvas: ClipboardCanvas) -> NSDragOperation {
        if source != nil, sender.draggingSource as? ClipboardTile === source,
           let scroll = canvas.enclosingScrollView {
            let visible = canvas.visibleRect
            let y = canvas.convert(sender.draggingLocation, from: nil).y
            let step = y < visible.minY + 18 ? -6 : y > visible.maxY - 18 ? 6 : 0
            if step != 0 {
                let clip = scroll.contentView
                let origin = NSPoint(x: visible.minX, y: visible.minY + CGFloat(step))
                clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: visible.size)).origin)
                scroll.reflectScrolledClipView(clip)
            }
        }
        guard let dest = destination(sender, in: canvas) else { clearMarker(); return [] }
        if marker.superview !== canvas { canvas.addSubview(marker, positioned: .above, relativeTo: nil) }
        marker.frame = dest.line
        marker.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        return .move
    }

    func drop(_ sender: NSDraggingInfo, in canvas: ClipboardCanvas) -> Bool {
        defer { reset() }
        guard let source, let dest = destination(sender, in: canvas) else { return false }
        canvas.onMoveUrgent(source.entry.id, dest.id, dest.after)
        return true
    }
    func clearMarker() { marker.removeFromSuperview() }
    func reset() { clearMarker(); source = nil }
}

extension ClipboardTile: NSDraggingSource {
    func beginUrgentPress(_ event: NSEvent) -> Bool {
        guard let canvas = superview as? ClipboardCanvas, canvas.pinsOnly, entry.isUrgent, !marking.isOn,
              ClipboardMarkClick(event.modifierFlags) == nil else { return false }
        pinPressOrigin = event.locationInWindow
        dragCanvas = canvas
        return true
    }

    func endUrgentPress() -> Bool {
        let pending = pinPressOrigin != nil
        pinPressOrigin = nil
        return pending
    }

    func dragUrgentPin(_ event: NSEvent) {
        guard let start = pinPressOrigin, let canvas = dragCanvas, entry.isUrgent, canvas.pinsOnly else { return }
        let point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) >= 4 else { return }
        _ = endUrgentPress()
        ClipboardTileTooltip.shared.hide()
        let item = NSPasteboardItem()
        item.setString(entry.id.uuidString, forType: ClipboardPinDrag.type)
        let dragged = NSDraggingItem(pasteboardWriter: item)
        let image = NSImage(size: bounds.size)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: rep)
            image.addRepresentation(rep)
        }
        dragged.setDraggingFrame(bounds, contents: image)
        canvas.pinDrag.source = self
        beginDraggingSession(with: [dragged], event: event, source: self).animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragCanvas?.endPinDrag()
        dragCanvas = nil
        pinControls?.pin.highlight(false)
    }
}
