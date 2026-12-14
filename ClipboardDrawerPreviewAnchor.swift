import AppKit

struct ClipboardDrawerPreviewAnchor: Equatable {
    let drawer: NSRect
    let screen: NSRect
    let edge: ClipboardDockEdge
    static let preferredSize = NSSize(width: 640, height: 520)
    private static let gap: CGFloat = 8
    var previewScale: CGFloat = 1

    var frame: NSRect { frame(fitting: NSSize(width: Self.preferredSize.width * previewScale, height: Self.preferredSize.height * previewScale)) }

    func frame(fitting preferred: NSSize, centeredAtY rowY: CGFloat? = nil) -> NSRect {
        let usable = screen.insetBy(dx: 8, dy: 8)
        let left = NSRect(x: usable.minX, y: usable.minY,
                          width: max(0, drawer.minX - Self.gap - usable.minX), height: usable.height)
        let right = NSRect(x: drawer.maxX + Self.gap, y: usable.minY,
                           width: max(0, usable.maxX - drawer.maxX - Self.gap), height: usable.height)
        let below = NSRect(x: usable.minX, y: usable.minY, width: usable.width,
                           height: max(0, drawer.minY - Self.gap - usable.minY))
        let region: NSRect
        switch edge {
        case .left: region = right
        case .right: region = left
        case .top:
            region = [below, left, right].reduce(below) { best, candidate in
                capacity(candidate, preferred) > capacity(best, preferred) ? candidate : best
            }
        }
        let size = NSSize(width: min(preferred.width, region.width),
                          height: min(preferred.height, region.height))
        let x: CGFloat
        let y: CGFloat
        if region == below {
            x = min(max(drawer.midX - size.width / 2, region.minX), region.maxX - size.width)
            y = region.maxY - size.height
        } else {
            x = region == left ? region.maxX - size.width : region.minX
            y = min(max((rowY ?? drawer.midY) - size.height / 2, region.minY), region.maxY - size.height)
        }
        return NSRect(x: floor(x), y: floor(y), width: floor(size.width), height: floor(size.height))
    }

    func contains(_ point: NSPoint) -> Bool {
        frame.insetBy(dx: -Self.gap, dy: -Self.gap).contains(point)
    }

    private func capacity(_ region: NSRect, _ preferred: NSSize) -> CGFloat {
        min(preferred.width, region.width) * min(preferred.height, region.height)
    }
}
