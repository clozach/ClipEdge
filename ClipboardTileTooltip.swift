import AppKit

final class ClipboardTileTooltip {
    static let shared = ClipboardTileTooltip()
    static let delay: TimeInterval = 2
    var besideDrawer: ((_ card: NSRect, _ size: NSSize) -> NSRect?)?
    var isRoomTaken: () -> Bool = { false }
    var textScale: () -> CGFloat = { 1 }
    static func groups(_ keymap: ClipboardKeymap, asker: ClipboardPreviewAsker?, spoken: Bool = false) -> [[(String, String)]] {
        func key(_ action: ClipboardBrowserAction) -> String? { spoken ? keymap.spoken(action) : keymap.label(action) }
        let commandClick = spoken ? "Command-click" : "⌘click"
        let tabs = spoken ? ClipboardBrowserTab.allCases.compactMap { key(.tab($0)) }.joined(separator: ", ") : keymap.tabRange
        func row(_ name: String, _ action: ClipboardBrowserAction) -> (String, String)? { key(action).map { (name, $0) } }
        let pick = key(.primary).map { ("Pick up", "\($0) or click") } ?? ("Pick up", "click")
        let ask = asker == nil ? [] : [row("Ask for a preview", .ask)]
        return [[pick] + [row("Preview magnet", .quickLook), row("Raw data", .flip), row("Raw data's text", .selectRawText), row("Open in Preview", .open), row("Send to", .sendTo), row("Delete", .delete)].compactMap { $0 },
                [row("Search", .find), tabs.map { ("Tabs", $0) }, row("Settings", .settings)].compactMap { $0 },
                [row("Select several", .selecting).map { ($0.0, "\($0.1) or \(commandClick)") }, row("Select all", .markAll),
                 extendKeys(keymap, spoken: spoken).map { ("Select up or down", $0) }].compactMap { $0 },
                [("Paste held item", commandClick), ("Keep holding", "click")] + ask.compactMap { $0 }]
    }
    private static func extendKeys(_ keymap: ClipboardKeymap, spoken: Bool) -> String? {
        let keys = [spoken ? keymap.spoken(.extendNewer) : keymap.label(.extendNewer), spoken ? keymap.spoken(.extendOlder) : keymap.label(.extendOlder)].compactMap { $0 }
        return keys.isEmpty ? nil : keys.joined(separator: " ")
    }
    static func rows(_ keymap: ClipboardKeymap, asker: ClipboardPreviewAsker?) -> [(String, String)] { groups(keymap, asker: asker).flatMap { $0 } }
    static func legendText(_ keymap: ClipboardKeymap, asker: ClipboardPreviewAsker?, spoken: Bool = false) -> String {
        groups(keymap, asker: asker, spoken: spoken).flatMap { $0 }.map { "\($0.0)\(spoken ? ": " : " ← ")\($0.1)" }.joined(separator: "\n")
    }
    private weak var owner: ClipboardTile?
    private var pending: DispatchWorkItem?
    private var panel: NSPanel?

    func schedule(for tile: ClipboardTile) {
        hide()
        owner = tile
        let work = DispatchWorkItem { [weak self, weak tile] in
            guard let self, let tile, self.owner === tile, tile.window?.isVisible == true,
                  tile.isChosen else { return }
            self.show(for: tile)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delay, execute: work)
    }

    func hide(for tile: ClipboardTile? = nil) {
        if let tile, owner !== tile { return }
        pending?.cancel(); pending = nil
        panel?.orderOut(nil); panel = nil; owner = nil
    }

    static func content(for text: String, details: String = "", keymap: ClipboardKeymap, asker: ClipboardPreviewAsker?) -> NSView {
        let rows = Self.rows(keymap, asker: asker), groups = Self.groups(keymap, asker: asker)
        let view = ClipboardSurfaceView()
        view.surface = ClipboardSurface(fill: .init(color: .windowBackgroundColor), radius: 8)
        let summary = NSTextField(wrappingLabelWithString: String(text.prefix(700)))
        summary.maximumNumberOfLines = 5
        summary.font = .systemFont(ofSize: 11)
        let facts = NSTextField(wrappingLabelWithString: details)
        facts.font = .systemFont(ofSize: 11)
        facts.textColor = .secondaryLabelColor
        facts.isHidden = details.isEmpty
        let grid = NSGridView(views: rows.enumerated().map { index, pair in
            let left = NSTextField(labelWithString: pair.0)
            left.alignment = .right
            let arrow = NSTextField(labelWithString: "←")
            let right = NSTextField(labelWithString: pair.1)
            right.setAccessibilityLabel(Self.groups(keymap, asker: asker, spoken: true).flatMap { $0 }[index].1)
            arrow.setAccessibilityElement(false)
            [left, arrow, right].forEach { $0.font = .systemFont(ofSize: 12) }
            return [left, arrow, right]
        })
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .center
        grid.column(at: 2).xPlacement = .leading
        grid.columnSpacing = 5; grid.rowSpacing = 3
        grid.setContentHuggingPriority(.required, for: .horizontal)
        for index in rows.indices { grid.row(at: index).height = 18 }
        var start = 0
        for group in groups.dropLast() {
            start += group.count
            grid.row(at: start).topPadding = 10
        }
        let stack = NSStackView(views: [summary, facts, NSBox.separator(), grid])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -12),
            summary.widthAnchor.constraint(lessThanOrEqualToConstant: 330),
            facts.widthAnchor.constraint(lessThanOrEqualToConstant: 330)
        ])
        view.setFrameSize(NSSize(width: max(280, stack.fittingSize.width + 24), height: stack.fittingSize.height + 24))
        return view
    }

    static func frame(fitting size: NSSize, card: NSRect, screen: NSRect, beside: NSRect?) -> NSRect {
        if let beside, beside.width >= size.width, beside.height >= size.height {
            return NSRect(origin: beside.origin, size: size)
        }
        let usable = screen.insetBy(dx: 8, dy: 8), gap: CGFloat = 6
        let below = card.minY - gap - size.height
        let y = below >= usable.minY ? below : min(card.maxY + gap, usable.maxY - size.height)
        let x = min(max(card.minX, usable.minX), usable.maxX - size.width)
        return NSRect(x: floor(x), y: floor(y), width: size.width, height: size.height)
    }

    var frame: NSRect? { panel?.frame }

    func plannedFrame(for tile: ClipboardTile, size: NSSize) -> NSRect? {
        guard !isRoomTaken(), let host = tile.window else { return nil }
        let card = host.convertToScreen(tile.convert(tile.bounds, to: nil))
        let screen = host.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        return Self.frame(fitting: size, card: card, screen: screen, beside: besideDrawer?(card, size))
    }

    func show(for tile: ClipboardTile) {
        let content = Self.content(for: tile.tooltipSummary, details: tile.tooltipDetails, keymap: tile.keymap, asker: tile.asker())
        let zoom = ClipboardZoomHost(content)
        zoom.scale = textScale()
        guard let frame = plannedFrame(for: tile, size: zoom.scaled(content.fittingSize)) else { return }
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.contentView = zoom; window.level = .popUpMenu
        zoom.layoutSubtreeIfNeeded()
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = true
        window.ignoresMouseEvents = true; window.hidesOnDeactivate = false
        window.orderFrontRegardless(); panel = window
    }
}

private extension NSBox {
    static func separator() -> NSBox { let box = NSBox(); box.boxType = .separator; return box }
}
