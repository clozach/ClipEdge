import AppKit

struct ClipboardColorGrid {
    static let gap: CGFloat = 6
    let columns: Int
    let side: CGFloat

    init(width: CGFloat) {
        let minimumSide: CGFloat = 100
        columns = max(1, Int((width + Self.gap) / (minimumSide + Self.gap)))
        side = max(0, (width - CGFloat(columns - 1) * Self.gap) / CGFloat(columns))
    }

    func frame(at index: Int) -> NSRect {
        let stride = side + Self.gap
        return NSRect(x: CGFloat(index % columns) * stride, y: CGFloat(index / columns) * stride,
                      width: side, height: side)
    }

    func height(for count: Int) -> CGFloat {
        count == 0 ? 0 : frame(at: count - 1).maxY
    }

    static func neighbor(of index: Int, action: ClipboardBrowserAction, columns: Int, count: Int) -> Int {
        let column = index % columns
        switch action {
        case .newer: return column == 0 ? index : index - 1
        case .older: return column == columns - 1 ? index : min(index + 1, count - 1)
        case .previousRow: return index >= columns ? index - columns : index
        case .nextRow: return index - column + columns < count ? min(index + columns, count - 1) : index
        default: return index
        }
    }
}

extension ClipboardTile {
    static func swatchBackground(for appearance: NSAppearance) -> NSColor {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.14, green: 0.14, blue: 0.14, alpha: 1) : .white
    }

    func drawColorSwatch(in rect: NSRect) {
        guard let color = entry.swatchColor else { return }
        let surface = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        let background = Self.swatchBackground(for: effectiveAppearance)
        ClipboardColor.swatchFill(color, over: background).setFill()
        surface.fill()

        let ink = ClipboardColor.labelGray(on: color, over: background)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        let label = ClipboardColor.hexLabel(color) as NSString
        let labelBox = NSRect(x: rect.minX + 8, y: rect.maxY - 22, width: max(0, rect.width - 16), height: 14)
        let labelFont = NSFont(name: "Menlo-Regular", size: 11) ?? .systemFont(ofSize: 11)
        label.draw(in: labelBox, withAttributes: [.font: labelFont, .foregroundColor: ink, .paragraphStyle: paragraph])

        if isAttached || isArmed {
            let message = isAttached ? "Click to cancel" : keymap.label(.delete).map { "Delete?  \($0)" } ?? "Delete?"
            let y = isAttached ? rect.midY - 7 : rect.minY + 8
            let box = NSRect(x: rect.minX + 8, y: y, width: max(0, rect.width - 16), height: 16)
            (message as NSString).draw(in: box, withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                                                                  .foregroundColor: ink])
        }
        if isChosen {
            let inner = NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 4, yRadius: 4)
            ink.setStroke()
            inner.stroke()
        }
        let outline: NSColor = isArmed ? .systemRed : isChosen ? .controlAccentColor : .separatorColor
        outline.setStroke()
        if isAttached { surface.setLineDash([4, 4], count: 2, phase: 0) }
        surface.lineWidth = isChosen ? 2 : 1
        surface.stroke()
    }
}
