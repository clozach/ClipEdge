import AppKit

@main enum TipCoverageTests {
    static var assertions = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    static let tips = ClipboardShortcutTips.shared
    static var now: TimeInterval = 0
    static var scheduled: [() -> Void] = []
    static func hold() {
        tips.apply(.flags([.command], at: now))
        now += 0.4
        let due = scheduled
        scheduled = []
        due.forEach { $0() }
    }
    static func release() { tips.apply(.flags([], at: now)) }
    static func label(_ shown: String) -> ClipboardKeyLabel { ClipboardKeyLabel(shown: shown, spoken: shown) }
    static func entry(_ title: String) -> ClipboardEntry {
        ClipboardEntry(fingerprint: title, capturedAt: Date(timeIntervalSince1970: 1_780_000_000),
                       payloads: [ClipboardPayload(values: [(.string, Data(title.utf8))])], title: title, detail: "Fixture", kind: .text, thumbnail: nil)
    }
    static let entries = ["Ferry notes: meet at the pier at seven with the tide table and two pens", "Tide table", "Harbour map", "Two pens"].map(entry)
    static func window(_ content: NSView, _ appearance: NSAppearance.Name) -> ClipboardWindow {
        let window = ClipboardWindow(contentRect: content.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = content
        return window
    }

    static func main() {
        _ = NSApplication.shared
        tips.clock = { now }
        tips.after = { _, work in scheduled.append(work) }
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            palette(appearance)
            let standard = floor(ClipboardTabGeometry.defaultBodyWidth / ClipboardSizes.standard.textScale)
            for width: CGFloat in [standard, ClipboardTabGeometry.contentMinimumWidth, 420] { drawer(width, appearance) }
        }
        print("PASS: \(assertions) tip coverage assertions; windows never ordered on screen, made-up copies and modifier events")
    }

    static func covers(_ window: NSWindow, _ name: String) -> [ClipboardTipView] {
        guard let layer = ClipboardShortcutTips.layer(in: window), let content = window.contentView else { check(false, "\(name): tips show"); return [] }
        let shown = layer.tips
        let obstacles = ClipboardTipObstacles.placed(in: layer, from: content)
        for tip in shown {
            let others = obstacles.filter { $0.kind != .control || tip.placement != .inside || !$0.rect.contains(tip.frame) }
            let hit = others.first { $0.rect.intersection(tip.frame).hasArea }
            check(hit == nil, "\(name): \(tip.key.shown)'s tip (\(tip.placement)) covers no text, outline or control (\(hit.map { "\($0.kind) of \(type(of: $0.owner))" } ?? ""))")
            check(shown.allSatisfy { $0 === tip || !$0.frame.intersection(tip.frame).hasArea }, "\(name): \(tip.key.shown)'s tip covers no other tip")
            check(layer.room.insetBy(dx: -0.01, dy: -0.01).contains(tip.frame), "\(name): \(tip.key.shown)'s tip stays inside the window")
        }
        return shown
    }
    static func text(of field: NSTextField, in layer: NSView) -> NSRect {
        layer.convert(ClipboardTipObstacles.drawnText(field) ?? .zero, from: field)
    }
    static func outline(of tile: ClipboardTile, in layer: NSView) -> [NSRect] {
        let frame = layer.convert(tile.bounds, from: tile)
        return [NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 2), NSRect(x: frame.minX, y: frame.maxY - 2, width: frame.width, height: 2)]
    }

    static func palette(_ appearance: NSAppearance.Name) {
        let name = "Palette, \(appearance.rawValue)"
        let view = ClipboardHistoryView(frame: NSRect(x: 0, y: 0, width: 800, height: 470))
        let panel = window(view, appearance)
        view.footer.items = [("Paste", "⏎"), ("Plain text", "⌃⌘⏎"), ("Copy", "⌘C"), ("Send to", "⇥"), ("Open in Preview", "⌘O"), ("Raw data", "⌘I"), ("Delete", "⌘⌫")]
            .map { name, key in .init(title: ClipboardKeyedTitle(name: name, key: label(key)), help: name) {} }
        view.update(entries: entries)
        view.canvas.choose(entries[0].id)
        view.layoutSubtreeIfNeeded()
        tips.register(panel)
        panel.makeKeyAndOrderFront(nil)
        hold()
        let shown = covers(panel, name)
        check(Set(shown.map(\.key.shown)) == ["⌘F", "⌘0", "⌘1", "⌘2", "⌘3", "⌘P", "⌘S", "⏎", "⌃⌘⏎", "⌘C", "⇥", "⌘O", "⌘I", "⌘⌫"],
              "\(name): every control's tip shows (\(shown.map(\.key.shown)))")
        let layer = ClipboardShortcutTips.layer(in: panel)!
        let count = view.subviews.compactMap { $0 as? ClipboardCountLabel }.first!
        let chosen = view.canvas.tiles.first { $0.isChosen }!
        check(shown.allSatisfy { !$0.frame.intersects(text(of: count, in: layer)) && !outline(of: chosen, in: layer).contains(where: $0.frame.intersects) },
              "\(name): no tip on the count's words or on the selected row's edge")
        let tabRow = shown.filter { ["⌘0", "⌘1", "⌘2", "⌘3"].contains($0.key.shown) }
        check(Set(tabRow.map(\.frame.minY)).count == 1, "\(name): the tabs' tips share one row")
        release()
        panel.orderOut(nil)
    }

    static func drawer(_ width: CGFloat, _ appearance: NSAppearance.Name) {
        let name = "drawer \(Int(width)), \(appearance.rawValue)"
        let header = ClipboardDrawerHeader(appIcon: nil), browser = ClipboardBrowserView(frame: .zero)
        let glass = ClipboardGlassView(frame: NSRect(x: 0, y: 0, width: width, height: 640))
        let drawer = window(glass, appearance)
        glass.updateLayout(bodyRect: NSRect(x: 0, y: 0, width: width, height: 640), tabRect: .zero, edge: .right, tabVisible: false)
        header.install(above: browser, in: glass.bodyContent)
        browser.update(entries: entries, attachedID: nil)
        browser.canvas.choose(entries[0].id)
        glass.layoutSubtreeIfNeeded()
        tips.register(drawer)
        drawer.makeKeyAndOrderFront(nil)
        hold()
        let shown = covers(drawer, name)
        check(Set(shown.map(\.key.shown)).isSuperset(of: [",", "0", "1", "2", "3", "S", "/", "⌘P"]), "\(name): the header's and the filters' tips show (\(shown.map(\.key.shown)))")
        let layer = ClipboardShortcutTips.layer(in: drawer)!
        let count = browser.list.countLine.count, chosen = browser.canvas.tiles.first { $0.isChosen }!
        check(shown.allSatisfy { !$0.frame.intersects(text(of: count, in: layer)) && !outline(of: chosen, in: layer).contains(where: $0.frame.intersects) },
              "\(name): no tip on the count's words or on the selected row's edge")
        let tabRow = shown.filter { ["0", "1", "2", "3"].contains($0.key.shown) }
        let hairline = layer.convert(header.hairline, from: header)
        check(Set(tabRow.map(\.frame.minY)).count == 1 && shown.allSatisfy { !$0.frame.intersects(hairline) }, "\(name): the tabs' tips share one row; no tip sits on the header's hairline")
        check(shown.first { $0.key.shown == "/" }?.placement == .inside, "\(name): the search's tip sits inside the field's trailing end")
        release()
        drawer.orderOut(nil)
    }
}
