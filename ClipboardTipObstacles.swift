import AppKit

// Spec: design-system.md § Shortcut tips; checks: tests/TipCoverageTests.swift.
struct ClipboardTipObstacle {
    enum Kind: Equatable { case text, control, outline }
    let rect: NSRect
    let owner: NSView
    let kind: Kind

    struct Placed {
        let rect: NSRect
        let owner: NSView
        let kind: Kind
        func belongs(to source: NSView) -> Bool { kind == .control && (owner === source || owner.isDescendant(of: source)) }
    }
}

protocol ClipboardTipObstacleSource: NSView {
    var tipObstacles: [ClipboardTipObstacle] { get }
}

enum ClipboardTipObstacles {
    static func collect(in view: NSView) -> [ClipboardTipObstacle] {
        guard !view.isHidden, view.alphaValue > 0.01, !(view is ClipboardTipLayer) else { return [] }
        let visible = view.visibleRect
        guard !visible.isEmpty else { return [] }
        var found: [ClipboardTipObstacle] = []
        var descends = true
        if let source = view as? ClipboardTipObstacleSource {
            found = source.tipObstacles
        } else if let text = view as? NSTextView {
            found = usedRect(text).map { [ClipboardTipObstacle(rect: $0, owner: text, kind: .text)] } ?? []
            descends = false
        } else if let field = view as? NSTextField {
            let words = drawnText(field).map { ClipboardTipObstacle(rect: $0, owner: field, kind: .text) }
            let frame = field.isEditable || field.isBezeled ? ClipboardTipObstacle(rect: field.bounds, owner: field, kind: .control) : nil
            found = [words, frame].compactMap { $0 }
            descends = false
        } else if view is NSControl {
            found = [ClipboardTipObstacle(rect: view.bounds, owner: view, kind: .control)]
            descends = !(view is NSButton) && !(view is NSSegmentedControl)
        }
        let clipped = found.compactMap { obstacle -> ClipboardTipObstacle? in
            let rect = obstacle.rect.intersection(obstacle.owner === view ? visible : obstacle.owner.visibleRect)
            return rect.hasArea ? ClipboardTipObstacle(rect: rect, owner: obstacle.owner, kind: obstacle.kind) : nil
        }
        return clipped + (descends ? view.subviews.flatMap(collect(in:)) : [])
    }

    static func placed(in layer: NSView, from content: NSView) -> [ClipboardTipObstacle.Placed] {
        collect(in: content).map { ClipboardTipObstacle.Placed(rect: layer.convert($0.rect, from: $0.owner), owner: $0.owner, kind: $0.kind) }
    }

    static func usedRect(_ text: NSTextView) -> NSRect? {
        guard let manager = text.layoutManager, let container = text.textContainer, !text.string.isEmpty else { return nil }
        var used = manager.usedRect(for: container)
        used.origin.x += text.textContainerOrigin.x
        used.origin.y += text.textContainerOrigin.y
        return used.hasArea ? used : nil
    }

    static func drawnText(_ field: NSTextField) -> NSRect? {
        let font = field.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let shown: NSAttributedString = field.stringValue.isEmpty
            ? field.placeholderAttributedString ?? NSAttributedString(string: field.placeholderString ?? "", attributes: [.font: font])
            : field.attributedStringValue
        guard shown.length > 0, let cell = field.cell else { return nil }
        let area = (field.cell as? NSSearchFieldCell)?.searchTextRect(forBounds: field.bounds) ?? cell.titleRect(forBounds: field.bounds)
        let size = shown.size()
        guard ceil(size.width) <= area.width + 1, !shown.string.contains("\n") else { return area }
        let width = ceil(size.width) + 2
        let alignment = (shown.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.alignment ?? field.alignment
        let x: CGFloat
        switch alignment {
        case .right: x = area.maxX - width
        case .center: x = area.midX - width / 2
        default: x = area.minX
        }
        return NSRect(x: x, y: area.minY, width: width, height: area.height)
    }
}
