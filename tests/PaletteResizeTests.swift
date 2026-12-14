import AppKit

@main enum PaletteResizeTests {
    private static var assertions = 0
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    private static let key = "ClipEdge.historyWindowPosition"
    private static func same(_ a: NSRect, _ b: NSRect, sizes: Bool = true) -> Bool {
        abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01 && (!sizes || (abs(a.width - b.width) < 0.01 && abs(a.height - b.height) < 0.01))
    }
    private static let screen = NSScreen.main!

    static func main() {
        _ = NSApplication.shared
        handleChecks()
        layoutChecks()
        let suite = "ClipEdgeTests.paletteResize.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        for index in 1...30 { board.clearContents(); board.setString("Note \(index)", forType: .string); _ = store.saveNow(); store.cancelStaging() }
        resizeChecks(store, defaults)
        clampChecks()
        print("PASS: \(assertions) palette resize assertions; isolated preferences, windows never ordered on screen")
    }

    static func palette(_ store: ClipboardStore, _ defaults: UserDefaults, text: Double = 100) -> (TestPanel, ClipboardHistoryController) {
        let panel = TestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: ClipboardPreviewService(), panel: panel, positionDefaults: defaults)
        history.prepare = { nil }
        history.sizes = { ClipboardSizes(text: text, thumbnails: 100, preview: 100) }
        history.show()
        history.view.layoutSubtreeIfNeeded()
        return (panel, history)
    }

    static func drag(_ history: ClipboardHistoryController, _ panel: NSPanel, at window: NSPoint, by delta: NSPoint) {
        var pointer = NSPoint(x: 500, y: 500)
        let frame = history.view.resizeFrame
        frame.pointer = { _ in pointer }
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: window, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        frame.mouseDown(with: event(.leftMouseDown))
        for step in 1...4 {
            pointer = NSPoint(x: 500 + delta.x * CGFloat(step) / 4, y: 500 + delta.y * CGFloat(step) / 4)
            frame.mouseDragged(with: event(.leftMouseDragged))
        }
        frame.mouseUp(with: event(.leftMouseUp))
    }

    static func handleChecks() {
        let view = ClipboardHistoryResizeFrame(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        for handle in ClipboardResizeHandle.allCases {
            check(view.rects(for: handle).allSatisfy { view.handle(at: NSPoint(x: $0.midX, y: $0.midY)) == handle && !$0.isEmpty },
                  "\(handle): its cursor area is where it resizes from")
            check(ClipboardResizeHandle(horizontal: handle.horizontal, vertical: handle.vertical) == handle, "\(handle) is its two sides")
        }
        check(ClipboardResizeHandle(horizontal: nil, vertical: nil) == nil, "no side is no handle")
        check(view.handle(at: NSPoint(x: 1, y: 1)) == .topLeft && view.handle(at: NSPoint(x: 399, y: 150)) == .right
              && view.handle(at: NSPoint(x: 10, y: 299)) == .bottomLeft && view.handle(at: NSPoint(x: 200, y: 150)) == nil,
              "corners, edges and the middle (a flipped view: y 0 is the top)")
        let start = NSRect(x: 100, y: 100, width: 800, height: 470), limit = NSRect(x: 0, y: 0, width: 1400, height: 900)
        let least = NSSize(width: 700, height: 400)
        check(ClipboardResizeHandle.right.resized(start, by: NSPoint(x: 900, y: 0), minimum: least, within: limit) == NSRect(x: 100, y: 100, width: 1300, height: 470),
              "the right edge stops at the display")
        check(ClipboardResizeHandle.topLeft.resized(start, by: NSPoint(x: 500, y: -500), minimum: least, within: limit) == NSRect(x: 200, y: 100, width: 700, height: 400),
              "a corner stops at the minimum, its opposite corner fixed")
        let outside = NSRect(x: -50, y: 100, width: 800, height: 470)
        check(ClipboardResizeHandle.left.resized(outside, by: .zero, minimum: least, within: limit) == outside, "a window already past the display does not jump")
    }

    static func layoutChecks() {
        let widest = ClipboardPublishControl.widestWidth
        let probe = ClipboardHistoryView(frame: NSRect(origin: .zero, size: ClipboardHistoryLayout.defaultSize), keymap: .window)
        probe.layoutSubtreeIfNeeded()
        let top = ClipboardDesign.Gap.tipRoom
        check(probe.search.frame == NSRect(x: 14, y: top, width: 288, height: 28) && probe.tabs.frame.origin == NSPoint(x: 320, y: top + 1)
              && probe.flip.frame.minX == 324 && probe.flip.frame.width == 468,
              "at its default size the Palette keeps its columns, its first row 20 points down to leave tips room (\(probe.flip.frame))")
        let least = probe.minimumSize
        check(least.width < 800 && least.height < 470, "the minimum is under the default size (\(least))")
        let difference = PublishDifference(latestVersion: "2", detail: "")
        let candidate = PublishCandidate(id: "f", version: "2", fingerprint: "", archiveSHA256: "", changes: "", previousVersion: "1")
        let footer = ClipboardHistoryFooter()
        for width in [least.width, 760, 800, 1_000, 1_400] {
            for height in [least.height, 470, 820] {
                let view = ClipboardHistoryView(frame: NSRect(x: 0, y: 0, width: width, height: height), keymap: .window)
                view.publishControl.apply(PublishState.ready(candidate, difference).presentation)
                view.layoutSubtreeIfNeeded()
                let name = "\(Int(width)) × \(Int(height))"
                check(view.publishControl.frame.width <= widest && view.tabs.frame.maxX + 8 <= width - 16 - widest
                      && view.tabs.frame.maxX + 8 <= view.publishControl.frame.minX, "\(name): the tabs end at least 8 points short of Publish's widest title")
                check(view.flip.frame.minX == view.listWidth + 16 && view.flip.frame.maxX == width - 8
                      && view.flip.frame.maxY == view.footer.frame.minY - 4, "\(name): the card fills the rest, beside the list and above the footer")
                check(view.listWidth == (width >= 800 ? 308 : min(308, max(240, floor(width - ClipboardHistoryLayout.cardColumnNeeds(tabs: view.tabs.frame.width, publish: widest))))),
                      "\(name): the list keeps 308 points and gives way only when the card column needs the room (\(view.listWidth))")
                check(view.search.frame.width == view.listWidth - 20 && view.footer.frame.maxY == height && view.footer.frame.width == width
                      && view.resizeFrame.frame == view.bounds, "\(name): search, footer and resize edges follow")
                let hint = view.search.placeholderAttributedString?.string ?? ""
                let room = (view.search.cell as! NSSearchFieldCell).searchTextRect(forBounds: view.search.bounds).width
                let full = "Search clipboard and image text"
                let fits = ("Search clipboard and image text" as NSString).size(withAttributes: [.font: view.search.font!]).width <= room
                check(hint == (fits ? full : "Search") && (view.listWidth < 308 || fits),
                      "\(name): the search's hint shortens only when the field is too narrow for it (\(hint) in \(room))")
            }
        }
        let history = ClipboardHistoryView(frame: NSRect(origin: .zero, size: least), keymap: .window)
        let titles = ["Paste", "Plain text", "Copy", "Send to", "Open in Preview", "Raw data", "Delete", "Ask for a preview"]
        let actions: [ClipboardBrowserAction] = [.primary, .plainPaste, .pickUp, .sendTo, .open, .flip, .delete, .ask]
        footer.items = zip(titles, actions).map { title, action in .init(title: history.keymap.keyed(title, action), help: "") {} }
        footer.hint = .key(ClipboardKeyLabel(shown: "⌥⌘\\", spoken: "Option-Command-Backslash")) + " older"
        check(footer.preferredHeight(for: least.width) <= ClipboardHistoryLayout.footerAllowance,
              "at the narrowest, the footer with every button fits the height kept for it (\(footer.preferredHeight(for: least.width)))")
    }

    static func resizeChecks(_ store: ClipboardStore, _ defaults: UserDefaults) {
        var changes = 0
        let observer = NotificationCenter.default.addObserver(forName: ClipboardHistoryPlacement.didChange, object: nil, queue: nil) { _ in changes += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        let (panel, history) = palette(store, defaults)
        let first = panel.frame, scale = ClipboardSizes.standard.textScale
        check(history.isAtDefaultPlacement && ClipboardHistoryPlacement.isDefault(in: defaults), "a first opening is the default size and place")
        let view = history.view, search = view.search.frame, tabs = view.tabs.frame, card = view.flip.frame
        drag(history, panel, at: NSPoint(x: first.width - 2, y: 2), by: NSPoint(x: 120, y: -100))
        let grown = panel.frame
        check(grown.size == NSSize(width: first.width + 120, height: first.height + 100) && grown.minX == first.minX && grown.maxY == first.maxY,
              "the bottom-right corner grows the Palette, its top-left corner fixed (\(grown))")
        check(same(view.search.frame, search) && same(view.tabs.frame, tabs) && same(view.flip.frame, card, sizes: false)
              && view.flip.frame.width > card.width, "nothing moves but the card's edges (\(tabs) \(view.tabs.frame) \(card) \(view.flip.frame))")
        let saved = ClipboardHistoryPlacement.saved(in: defaults)
        check(saved?.size == .init(NSSize(width: grown.width / scale, height: grown.height / scale)) && changes == 1 && !history.isAtDefaultPlacement,
              "letting go saves the size, in the Palette's own points (\(String(describing: saved?.size)))")
        history.close(); history.show()
        check(panel.frame == grown, "reopening restores size and place (\(panel.frame))")
        history.close()
        let (_, next) = palette(store, defaults)
        check(next.frame == grown, "so does the next launch")
        next.close()
        let (larger, zoomed) = palette(store, defaults, text: 130)
        let zoom = ClipboardSizes(text: 130, thumbnails: 100, preview: 100).textScale, room = ClipboardHistoryPlacement.usable(screen.visibleFrame)
        check(larger.frame.size == NSSize(width: min((saved!.size!.width * zoom).rounded(), floor(room.width)), height: min((saved!.size!.height * zoom).rounded(), floor(room.height))),
              "Text size zooms the remembered size (\(larger.frame.size))")
        zoomed.close()

        history.show()
        history.view.canvas.choose(store.entries[5].id)
        history.view.layoutSubtreeIfNeeded()
        let tile = { history.view.canvas.tiles.first { $0.entry === store.entries[5] }! }
        check(history.view.canvas.visibleRect.contains(tile().frame.insetBy(dx: 0.5, dy: 0.5)), "the sixth row is selected and in view")
        drag(history, panel, at: NSPoint(x: panel.frame.width / 2, y: 2), by: NSPoint(x: 0, y: 2_000))
        let least = history.placer.minimum(in: screen.visibleFrame)
        check(panel.frame.height == least.height && history.view.canvas.visibleRect.contains(tile().frame.insetBy(dx: 0.5, dy: 0.5)),
              "shortening to the minimum keeps the selection in view (\(panel.frame.height) of \(least.height); \(tile().frame) in \(history.view.canvas.visibleRect), selected \(String(describing: history.view.canvas.selected?.entry.title)))")
        drag(history, panel, at: NSPoint(x: 2, y: panel.frame.height / 2), by: NSPoint(x: 2_000, y: 0))
        check(panel.frame.width == least.width && history.view.listWidth - ClipboardHistoryLayout.narrowestListColumn < 2,
              "narrowing stops at the minimum, where the list column is at its narrowest")
        check(abs(least.width - ceil(history.view.minimumSize.width * scale)) < 1, "the minimum is what the content needs, zoomed")
        history.resetPlacement()
        check(panel.frame == ClipboardHistoryController.frame(in: (panel.screen ?? screen).visibleFrame, scale: scale) && history.isAtDefaultPlacement
              && ClipboardHistoryPlacement.saved(in: defaults) == nil && changes >= 3, "reset returns to the default size, centred, and forgets the placement")
        drag(history, panel, at: NSPoint(x: panel.frame.width - 2, y: 2), by: NSPoint(x: 60, y: -40))
        history.placer.animates = { true }
        history.resetPlacement()
        let animation = panel.animatedFrames
        check(animation.count == 1 && animation.first?.frame == first
              && abs((animation.first?.duration ?? 0) - ClipboardHistoryPlacer.resetDuration) < 0.001,
              "an animated reset animates to the default frame over the reset duration (\(animation))")
        RunLoop.main.run(until: Date().addingTimeInterval(ClipboardHistoryPlacer.resetDuration + 0.3))
        check(panel.frame == first, "an animated reset ends at the default frame (\(panel.frame))")
        drag(history, panel, at: NSPoint(x: panel.frame.width - 2, y: 2), by: NSPoint(x: 60, y: -40))
        check(!history.isAtDefaultPlacement, "resized again")
        ClipboardHistoryPlacement.reset(in: defaults)
        history.close(); history.show()
        check(history.isAtDefaultPlacement && panel.frame == first, "a reset made without the controller (Settings reading the defaults) holds at the next opening")
        history.close()

        let display = ClipboardHistoryPlacement.identifier(for: screen)!
        defaults.set(Data(#"{"display":"\#(display)","horizontal":0,"vertical":1}"#.utf8), forKey: key)
        let (_, old) = palette(store, defaults)
        let usable = ClipboardHistoryPlacement.usable(screen.visibleFrame)
        check(old.frame.size == first.size && old.frame.minX == usable.minX && old.frame.maxY == usable.maxY && old.isAtDefaultPlacement == false,
              "a position saved by the previous version still loads, at the default size (\(old.frame))")
        old.close()
    }

    static func clampChecks() {
        let small = NSRect(x: 0, y: 0, width: 1_000, height: 700), usable = ClipboardHistoryPlacement.usable(small)
        let big = ClipboardHistoryPlacement(frame: NSRect(x: 2_000, y: 0, width: 1_600, height: 1_000), visible: NSRect(x: 0, y: 0, width: 3_000, height: 1_600),
                                            display: "elsewhere", size: .init(NSSize(width: 1_400, height: 900)))
        let fitted = ClipboardHistoryPlacement.frame(in: small, scale: 1.15, defaultSize: ClipboardHistoryLayout.defaultSize, minimum: NSSize(width: 729, height: 352), placement: big)
        check(usable.contains(fitted) && fitted.width == usable.width && fitted.height == usable.height, "on a smaller display the saved size shrinks to fit (\(fitted))")
        let tiny = ClipboardHistoryPlacement(frame: NSRect(x: 0, y: 0, width: 100, height: 100), visible: small, display: "x", size: .init(NSSize(width: 100, height: 100)))
        let raised = ClipboardHistoryPlacement.frame(in: small, scale: 1, defaultSize: ClipboardHistoryLayout.defaultSize, minimum: NSSize(width: 729, height: 352), placement: tiny)
        check(raised.size == NSSize(width: 729, height: 352) && usable.contains(raised), "a saved size under the minimum opens at the minimum")
        let encoded = try! JSONEncoder().encode(big)
        check(try! JSONDecoder().decode(ClipboardHistoryPlacement.self, from: encoded) == big, "size and place round-trip through the saved form")
    }
}

final class TestPanel: NSPanel {
    private var fixtureVisible = false
    // Why: projects/clipedge/comms.md, 2026-12-14 palette reset.
    private(set) var animatedFrames: [(frame: NSRect, duration: TimeInterval)] = []
    private var animating = false
    override func animator() -> Self {
        animating = true
        return self
    }
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        guard animating else { return super.setFrame(frameRect, display: flag) }
        animating = false
        animatedFrames.append((frameRect, NSAnimationContext.current.duration))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            super.setFrame(frameRect, display: flag)
        }
    }
    override var isVisible: Bool { fixtureVisible }
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override func orderFrontRegardless() { fixtureVisible = true }
    override func makeKeyAndOrderFront(_ sender: Any?) { fixtureVisible = true }
    override func orderOut(_ sender: Any?) { fixtureVisible = false }
    override func makeKey() {}
    override func resignKey() {}
}
