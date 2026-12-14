import AppKit

@main enum ShortcutTipTests {
    static var assertions = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    static let tips = ClipboardShortcutTips.shared
    static var now: TimeInterval = 0
    static var scheduled: [() -> Void] = []
    static func elapse(to time: TimeInterval) {
        now = time
        let due = scheduled
        scheduled = []
        due.forEach { $0() }
    }
    static func label(_ shown: String) -> ClipboardKeyLabel { ClipboardKeyLabel(shown: shown, spoken: shown) }
    static func window(_ size: NSSize = NSSize(width: 400, height: 200), content: NSView? = nil) -> ClipboardWindow {
        let window = ClipboardWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = content ?? NSView(frame: NSRect(origin: .zero, size: size))
        return window
    }
    static func frames(_ view: NSView) -> [NSRect] {
        view.subviews.filter { !($0 is ClipboardTipLayer) }.flatMap { [$0.frame] + frames($0) }
    }
    static func shown(_ window: NSWindow) -> [String] { ClipboardShortcutTips.layer(in: window)?.tips.map(\.key.shown) ?? [] }
    static func hold() { tips.apply(.flags([.command], at: now)); elapse(to: now + 0.4) }
    static func release() { tips.apply(.flags([], at: now)) }

    static func main() {
        tips.clock = { now }
        tips.after = { _, work in scheduled.append(work) }
        testPlacement()
        testHold()
        testOneWindow()
        testZoom()
        print("PASS: \(assertions) shortcut tip assertions; windows never ordered on screen, made-up modifier events")
    }

    static func testPlacement() {
        let size = NSSize(width: 30, height: 16), control = NSRect(x: 100, y: 50, width: 60, height: 22)
        let field = NSRect(x: 104, y: 53, width: 40, height: 16)
        let spots = ClipboardTipPlacement.candidates(size: size, control: control, inside: field, gap: 3)
        check(spots.map(\.placement) == [.above, .below, .inside, .trailing, .leading], "places, in order: above, below, inside a field, trailing, leading")
        check(spots[0].frame == NSRect(x: 130, y: 75, width: 30, height: 16) && spots[1].frame == NSRect(x: 130, y: 31, width: 30, height: 16),
              "3 points above or below, right edges aligned (\(spots[0].frame), \(spots[1].frame))")
        check(spots[2].frame.maxX == field.maxX && spots[2].frame.midY == field.midY, "inside a field: at its text area's trailing end")
        check(spots[3].frame.minX == 163 && spots[4].frame.maxX == 97 && spots[3].frame.midY == control.midY, "beside: 3 points off its trailing or leading edge")
        check(!ClipboardTipPlacement.candidates(size: size, control: control, inside: nil, gap: 3).contains { $0.placement == .inside }, "only a field has an inside place")
        let row = ClipboardTipPlacement.rowCandidates(sizes: [size, size], controls: [NSRect(x: 0, y: 0, width: 40, height: 28), NSRect(x: 40, y: 0, width: 80, height: 28)], gap: 3)
        check(row.count == 2 && row[0].frames.map(\.minY) == [31, 31] && row[0].frames.map(\.midX) == [20, 80], "a tab bar's tips share one row, each centred on its tab")
        let spot = { (frames: [NSRect]) in ClipboardTipSolver.Option(frames: frames, placement: .above) }
        let a = NSRect(x: 0, y: 0, width: 20, height: 16), b = NSRect(x: 40, y: 0, width: 20, height: 16)
        check(ClipboardTipSolver.solve([[spot([a]), spot([b])], [spot([a])]], ranks: [(0, 0), (1, 0)]) == [1, 0],
              "when two tips want one spot, the one with no other place gets it")
        check(ClipboardTipSolver.solve([[spot([a])], [spot([a])], []], ranks: [(0, 0), (1, 0), (2, 0)]).compactMap { $0 }.count == 1,
              "a tip with no clear place stays hidden; tips never overlap")
        check(ClipboardTipDrawing.size("S") == NSSize(width: 16, height: 16), "a one-key tip is a 16-point square")
        let chord = ClipboardTipDrawing.size("⌥⌘A"), text = ceil(("⌥⌘A" as NSString).size(withAttributes: [.font: ClipboardTipDrawing.font]).width)
        check(chord.height == 16 && chord.width == max(16, text + 8), "a chord's tip is its keys with 4 points either side (\(chord))")
        check(ClipboardTipDrawing.size("⌫ or ⌘⌫").width > ClipboardTipDrawing.size("⌫").width + ClipboardTipDrawing.size("⌘⌫").width, "an alternative is two caps with or between")
    }

    static func testHold() {
        typealias Hold = ClipboardCommandHold
        check(Hold.released.next(.flags([.command], at: 1)) == .waiting(since: 1), "⌘ alone starts the wait")
        check(Hold.waiting(since: 1).next(.elapsed(at: 1.2)) == .waiting(since: 1) && Hold.waiting(since: 1).next(.elapsed(at: 1.4)) == .held, "0.4 s later it is held")
        check(Hold.held.next(.flags([], at: 2)) == .released && Hold.waiting(since: 1).next(.flags([], at: 1.1)) == .released, "letting go ends it")
        check(Hold.waiting(since: 1).next(.key) == .spent && Hold.held.next(.key) == .spent && Hold.waiting(since: 1).next(.click) == .spent, "a key or a click spends it")
        check(Hold.spent.next(.flags([.command], at: 2)) == .spent && Hold.spent.next(.elapsed(at: 9)) == .spent, "spent stays spent while ⌘ is down")
        check(Hold.released.next(.flags([.command, .shift], at: 1)) == .spent && Hold.held.next(.flags([.command, .option], at: 2)) == .spent,
              "any other modifier cancels")
        check(Hold.released.next(.key) == .released && Hold.released.next(.sync([.command, .option])) == .spent && Hold.held.next(.sync([])) == .released,
              "plain typing changes nothing; a window that becomes key starts from the keys already down")
    }

    static func testOneWindow() {
        let window = window()
        let content = window.contentView!
        let copy = ClipboardButton("Copy", shortcut: label("⌘C")), paste = ClipboardButton("Paste", shortcut: label("⏎"))
        let hidden = ClipboardButton("Hidden", shortcut: label("⌘H")), off = ClipboardButton("Off", shortcut: label("⌘O"))
        let plain = ClipboardButton("No key"), top = ClipboardButton("Top", shortcut: label("⌘T"))
        let tabs = ClipboardTabBar(keymap: .window, home: .search, tooltips: .none)
        hidden.isHidden = true; off.isEnabled = false
        for (index, button) in [copy, paste, hidden, off, plain].enumerated() {
            button.frame = NSRect(origin: NSPoint(x: 20 + 76 * CGFloat(index), y: 40), size: button.intrinsicContentSize)
        }
        top.frame = NSRect(origin: NSPoint(x: 300, y: 178), size: top.intrinsicContentSize)
        tabs.frame = NSRect(x: 20, y: 100, width: tabs.naturalWidth + 8, height: 28)
        [copy, paste, hidden, off, plain, top, tabs].forEach(content.addSubview)
        tips.register(window)
        window.makeKeyAndOrderFront(nil)
        let before = frames(content)

        copy.hover(true)
        let layer = ClipboardShortcutTips.layer(in: window)
        check(shown(window) == ["⌘C"], "the pointer on a button shows its one tip (\(shown(window)))")
        if let tip = layer?.tips.first {
            let control = layer!.convert(copy.bounds, from: copy)
            check(tip.frame.maxX == control.maxX && tip.frame.minY == control.maxY + 3 && tip.frame.height == 16 && tip.placement == .above,
                  "3 points above it, right edges aligned, 16 tall (\(tip.frame) over \(control))")
        }
        check(content.subviews.last === layer && layer?.hitTest(NSPoint(x: 30, y: 70)) == nil, "the tips float over everything and never take a click")
        copy.hover(false)
        check(shown(window).isEmpty && ClipboardShortcutTips.layer(in: window) == nil, "the pointer leaves: the tip goes")
        tabs.hover(at: NSPoint(x: tabs.segmentRect(2).midX, y: 14)); check(shown(window) == ["⌘2"], "on a tab, only that tab's key shows")
        tabs.hover(at: nil)

        tips.apply(.flags([.command], at: now))
        check(shown(window).isEmpty && scheduled.count == 1, "⌘ pressed: nothing yet")
        elapse(to: now + 0.4)
        check(Set(shown(window)) == ["⌘C", "⏎", "⌘T", "⌘0", "⌘1", "⌘2", "⌘3"],
              "held 0.4 s: every visible, enabled control with a shortcut shows its tip, none for hidden, disabled or keyless ones (\(shown(window)))")
        check(ClipboardShortcutTips.layer(in: window)?.tips.first { $0.key.shown == "⌘T" }?.placement == .below, "the control at the window's top has its tip below")
        check(frames(content) == before, "no tip changes any view's frame")
        let shownTips = ClipboardShortcutTips.layer(in: window)?.tips ?? []
        check(shownTips.allSatisfy { tip in shownTips.allSatisfy { $0 === tip || !$0.frame.intersects(tip.frame) } }, "no two tips overlap")
        release()
        check(shown(window).isEmpty, "letting ⌘ go hides them all")

        tips.apply(.flags([.command], at: now))
        tips.apply(.key)
        elapse(to: now + 0.4)
        check(shown(window).isEmpty, "a quick ⌘C shows no tips")
        release()
        tips.apply(.flags([.command], at: now))
        tips.apply(.flags([.command, .shift], at: now + 0.1))
        tips.apply(.flags([.command], at: now + 0.2))
        elapse(to: now + 0.6)
        check(shown(window).isEmpty, "⌘ then ⇧ cancels, even when ⇧ is let go")
        release()

        let beside = self.window(), elsewhere = self.window()
        for (host, name, key) in [(beside, "Beside", "⌘B"), (elsewhere, "Elsewhere", "⌘E")] {
            let button = ClipboardButton(name, shortcut: label(key))
            button.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: button.intrinsicContentSize)
            host.contentView!.addSubview(button)
        }
        tips.register(window) { [beside] }
        tips.register(elsewhere)
        beside.orderFront(nil); elsewhere.orderFront(nil)
        hold()
        check(shown(beside) == ["⌘B"] && shown(elsewhere).isEmpty, "⌘ shows tips in the key window and the panels beside it, not in another window")
        release()
        window.orderOut(nil)
    }

    static func testZoom() {
        let inner = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let host = ClipboardZoomHost(inner)
        let window = window(NSSize(width: 300, height: 150), content: host)
        host.scale = 1.5
        host.frame = NSRect(x: 0, y: 0, width: 300, height: 150)
        host.layoutSubtreeIfNeeded()
        let button = ClipboardButton("Copy", shortcut: label("⌘C"))
        button.frame = NSRect(origin: NSPoint(x: 20, y: 20), size: button.intrinsicContentSize)
        inner.addSubview(button)
        button.hover(true)
        if let tip = ClipboardShortcutTips.layer(in: window)?.tips.first {
            let onScreen = tip.convert(tip.bounds, to: nil), control = button.convert(button.bounds, to: nil)
            check(abs(onScreen.height - 24) < 0.01 && abs(onScreen.minY - control.maxY - 4.5) < 0.01 && abs(onScreen.maxX - control.maxX) < 0.01,
                  "under the Text-size zoom the tip and its gap grow with the control (\(onScreen) over \(control))")
        } else { check(false, "a zoomed button shows its tip") }
        button.hover(false)
    }
}
