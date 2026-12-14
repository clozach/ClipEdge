import AppKit

@main enum SettingsWindowTests {
    private static var assertions = 0
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    private static func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    private static func inWindow(_ view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }
    private static func center(_ view: NSView) -> NSPoint { NSPoint(x: inWindow(view).midX, y: inWindow(view).midY) }
    private static func nudged(_ point: NSPoint) -> NSPoint { NSPoint(x: point.x + 2, y: point.y) }
    private static func same(_ a: [NSRect], _ b: [NSRect]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { abs($0.minX - $1.minX) < 0.01 && abs($0.minY - $1.minY) < 0.01 && abs($0.width - $1.width) < 0.01 && abs($0.height - $1.height) < 0.01 }
    }
    private static func spin(_ seconds: TimeInterval = 0.05) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private static func tracker(_ window: NSWindow) -> ((NSPoint) -> Void)? {
        guard let ivar = class_getInstanceVariable(NSWindow.self, "_trackingAreaManager"),
              let manager = object_getIvar(window, ivar) as? NSObject else { return nil }
        let selector = NSSelectorFromString("_updateActiveTrackingAreasForWindowLocation:modifierFlags:")
        guard let method = class_getInstanceMethod(type(of: manager), selector) else { return nil }
        typealias Update = @convention(c) (NSObject, Selector, NSPoint, UInt) -> Void
        let update = unsafeBitCast(method_getImplementation(method), to: Update.self)
        return { point in update(manager, selector, point, 0) }
    }

    private static func movePointer(to point: NSPoint, in window: NSWindow, with track: (NSPoint) -> Void) {
        track(point)
        spin()
        while let event = NSApp.nextEvent(matching: [.mouseEntered, .mouseExited], until: Date(), inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
        }
    }

    private struct Opened {
        let controller: ClipboardRevealSettingsController
        let settings: ClipboardRevealSettings
        let window: NSWindow
        var document: NSView { controller.window!.contentView!.subviews.compactMap { $0 as? NSScrollView }.first!.documentView! }
        var tuners: [ClipboardTuner] { controller.tuners }
        func view<T: NSView>(_ type: T.Type, _ match: (T) -> Bool) -> T { descendants(window.contentView!).compactMap { $0 as? T }.first(where: match)! }
    }

    private static func build(_ board: NSPasteboard) -> Opened {
        let settings = ClipboardRevealSettings(defaults: nil)
        let controller = ClipboardRevealSettingsController(settings: settings, pasteboard: board)
        return Opened(controller: controller, settings: settings, window: controller.window!)
    }

    private static func show(_ opened: Opened) {
        NotificationCenter.default.post(name: ClipboardRevealSettings.didChange, object: opened.settings)
        if !opened.window.isVisible { opened.window.center() }
        opened.window.makeFirstResponder(opened.window.initialFirstResponder)
        spin()
    }

    private static func shown(_ tuners: [ClipboardTuner]) -> [String] { tuners.filter(\.magnetsRevealed).map(\.spec.label) }
    private static func change(_ tuner: ClipboardTuner) {
        tuner.submit(tuner.spec.defaultValue == tuner.spec.maximum ? tuner.spec.minimum : tuner.spec.maximum)
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .aqua)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        testStructure(board)
        testDrawing(board)
        testPictographs(board)
        testLinktips(board)
        testPaletteReset(board)
        testStillFrames(board)
        let probe = build(board)
        guard tracker(probe.window) != nil else {
            print("Skipped pointer checks: AppKit's tracking-area manager is not reachable on this macOS. PASS: \(assertions) Settings window assertions")
            return
        }
        testHover(board)
        testHandleTakesKeyboard(board)
        testReopenUnderPointer(board)
        print("PASS: \(assertions) Settings window assertions; AppKit's own pointer tracking, nothing on screen")
    }

    private static func testStructure(_ board: NSPasteboard) {
        let opened = build(board)
        show(opened)
        let content = opened.window.contentView!
        let layer = opened.tuners[0].undoMagnet.superview as? ClipboardTunerMagnetLayer
        let shown = content.convert(content.bounds, to: nil)
        let changes: [(String, () -> Void)] = [
            ("as opened", {}),
            ("with the tab hidden", { opened.settings.drawerAvailability = .hiddenTab }),
            ("with the drawer off", { opened.settings.drawerAvailability = .disabled }),
            ("with the drawer back", { opened.settings.drawerAvailability = .visibleTab }),
            ("in delayed hover", { opened.settings.mode = .delayed }),
            ("with cursor magnets off", { opened.settings.magnetsEnabled = false }),
            ("with cursor magnets on", { opened.settings.magnetsEnabled = true })]
        for (moment, change) in changes {
            change()
            content.layoutSubtreeIfNeeded()
            check(layer != nil && opened.document.subviews.last === layer && layer!.frame.origin == .zero && abs(layer!.frame.width - opened.document.bounds.width) < 0.01
                  && abs(layer!.frame.height - opened.document.bounds.height) < 0.01,
                  "\(moment): the magnets' layer is the document's last view and covers it whole (\(String(describing: layer?.frame)) of \(opened.document.bounds))")
            for tuner in opened.tuners {
                let region = inWindow(tuner.hoverRegion), field = inWindow(tuner.field)
                check(!tuner.hasAmbiguousLayout && !tuner.hoverRegion.hasAmbiguousLayout && !tuner.undoMagnet.hasAmbiguousLayout && !tuner.redoMagnet.hasAmbiguousLayout,
                      "\(moment): \(tuner.spec.label)'s layout is settled")
                check(!field.isEmpty && region.insetBy(dx: -1, dy: -1).contains(field) && shown.contains(region) && shown.contains(inWindow(tuner.undoMagnet)),
                      "\(moment): \(tuner.spec.label)'s field, hover region and magnets sit inside the window (\(region))")
                let areas = tuner.hoverRegion.trackingAreas
                check(areas.count == 1 && areas[0].owner === tuner && areas[0].options.isSuperset(of: [.mouseEnteredAndExited, .activeAlways]),
                      "\(moment): \(tuner.spec.label)'s hover region has one area, its tuner's, live in any window state")
            }
        }
    }

    private static func testPictographs(_ board: NSPasteboard) {
        let opened = build(board)
        show(opened)
        let c = opened.controller.controls
        let tiles = c.choices.flatMap(\.tiles)
        check(tiles.count == 10 && Set(tiles.map(\.picture.story)) == Set(ClipboardPictographStory.allCases), "ten pictures, one per story")
        check(tiles.allSatisfy { $0.picture.frame.size == ClipboardDesign.pictograph && abs($0.picture.frame.minY - ($0.label.frame.maxY + ClipboardDesign.Gap.caption)) < 0.01 },
              "each picture is 64 × 44 with its label 4 points under it")
        check(tiles.allSatisfy { !$0.picture.isPlaying }, "at rest nothing moves")
        check(c.choices.prefix(3).flatMap(\.tiles).allSatisfy { $0.picture.progress == 1 } && c.paletteButton.tiles[0].picture.progress == 1,
              "each choice rests on its telling frame; the Palette's picture, at home, on its end")
        var now: TimeInterval = 100
        let tile = c.opensOn.tiles[1], picture = tile.picture
        picture.clock = { now }
        picture.reducesMotion = { false }
        tile.hover(true)
        check(picture.isPlaying && picture.progress == 0 && picture.isHovered, "the pointer resting on Pause plays its story from the start")
        now += ClipboardDesign.Motion.story / 2
        picture.tick()
        check(abs(picture.progress - 0.5) < 0.01, "halfway through, the ring is filling")
        now += ClipboardDesign.Motion.story
        picture.tick()
        check(!picture.isPlaying && picture.progress == 1, "it plays once, then rests on its telling frame")
        tile.hover(false)
        tile.hover(true)
        check(picture.isPlaying, "a new visit plays it again")
        picture.reducesMotion = { true }
        tile.hover(false)
        tile.hover(true)
        check(!picture.isPlaying && picture.progress == 1, "under Reduce Motion it shows the telling frame and never moves")
        tile.hover(false)
        func ink(_ choices: ClipboardPictographChoices, _ index: Int) -> Data {
            let view = choices.tiles[index].picture
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            return rep.tiffRepresentation!
        }
        let stories = (0..<3).map { ink(c.edge, $0) } + (0..<3).map { ink(c.opensOn, $0) } + (0..<3).map { ink(c.sources, $0) }
        check(Set(stories).count == 9, "every telling frame differs from every other")
        c.edge.tiles[1].picture.show(0)
        let start = ink(c.edge, 1)
        c.edge.tiles[1].picture.show(1)
        check(start != ink(c.edge, 1), "a story's first frame differs from its telling frame")
        let chosen = ink(c.edge, 0)
        opened.settings.drawerAvailability = .hiddenTab
        check(ink(c.edge, 0) != chosen && c.edge.tiles[1].isChosen && c.edge.tiles[1].label.textColor == .labelColor && c.edge.tiles[0].label.textColor == .secondaryLabelColor,
              "the chosen picture wears the accent rim, its label the label colour")
        opened.settings.drawerAvailability = .visibleTab
    }

    private static func testLinktips(_ board: NSPasteboard) {
        let opened = build(board)
        show(opened)
        let window = opened.window, content = window.contentView!
        var pending: [(TimeInterval, () -> Void)] = []
        ClipboardInfoButton.after = { delay, work in pending.append((delay, work)) }
        defer { ClipboardInfoButton.after = { delay, work in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) } }
        func run() { let due = pending; pending = []; due.forEach { $0.1() } }
        let info = opened.controller.controls.infos.edge
        func layer() -> ClipboardLinktipLayer? { ClipboardLinktipLayer.layer(in: window) }
        func frames() -> [NSRect] { descendants(opened.document).map(inWindow) }
        let before = frames()
        info.pointer(inside: true)
        check(!info.isOpen && pending.map(\.0) == [ClipboardDesign.Linktip.opens], "the pointer resting on ⓘ asks for its linktip after 0.1 s")
        run()
        check(info.isOpen && layer() != nil && content.subviews.last === layer() && layer()!.label.stringValue == ClipboardSettingsText.Info.edge,
              "then it opens, on top of everything, holding the words the row left out")
        let bubble = layer()!.bubble.convert(layer()!.bubble.bounds, to: nil), anchor = inWindow(info)
        check(content.convert(content.bounds, to: nil).contains(bubble) && abs(anchor.minY - bubble.maxY - ClipboardDesign.Gap.caption * content.frame.width / content.bounds.width) < 0.5
              && bubble.width <= ClipboardDesign.Linktip.width * content.frame.width / content.bounds.width + 0.5,
              "it sits 4 points under its ⓘ, inside the window, no wider than 240 points (\(bubble), ⓘ \(anchor))")
        check(same(frames(), before) && layer()!.hitTest(NSPoint(x: bubble.midX, y: bubble.midY)) == nil, "opening it moves nothing and takes no press")
        info.pointer(inside: false)
        layer()!.mouseEntered(with: NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                            context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!)
        run()
        check(info.isOpen, "the pointer travelling onto the linktip keeps it open")
        layer()!.mouseExited(with: NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                          context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!)
        check(info.isOpen && pending.map(\.0) == [ClipboardDesign.Linktip.grace], "leaving both, it waits 0.15 s")
        run()
        check(!info.isOpen && layer() == nil, "then closes")
        let other = opened.controller.controls.infos.magnets
        window.makeFirstResponder(info)
        check(info.isOpen && pending.isEmpty, "keyboard focus on ⓘ opens it at once")
        window.makeFirstResponder(other)
        check(!info.isOpen && other.isOpen && ClipboardInfoButton.open === other, "one linktip at a time: focus moving on swaps them")
        var closed = false
        let observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { _ in closed = true }
        defer { NotificationCenter.default.removeObserver(observer) }
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                      characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        window.keyDown(with: escape)
        check(!other.isOpen && !closed, "Esc closes the linktip first; Settings stays")
        window.makeFirstResponder(nil)
        check(opened.controller.controls.infoButtons.allSatisfy { !$0.isOpen }, "nothing is left open")
    }

    private static func testPaletteReset(_ board: NSPasteboard) {
        let suite = ClipboardMaterializer.privateSuiteName("ClipEdge-settings-palette-")
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let opened = build(board)
        show(opened)
        var resets = 0
        opened.controller.palette = ClipboardPaletteHome(isHome: { ClipboardHistoryPlacement.isDefault(in: defaults) },
                                                         reset: { resets += 1; ClipboardHistoryPlacement.reset(in: defaults) }, defaults: defaults)
        let tile = opened.controller.controls.paletteButton.tiles[0], picture = tile.picture
        check(!tile.isEnabled && tile.alphaValue < 1 && picture.progress == 1 && tile.toolTip == ClipboardSettingsText.Why.atHome,
              "at its default size and place, the Palette's picture is dimmed and says so")
        ClipboardHistoryPlacement(frame: NSRect(x: 40, y: 40, width: 700, height: 400), visible: NSRect(x: 0, y: 0, width: 1400, height: 900),
                                  display: "fixture", size: .init(NSSize(width: 700, height: 400))).save(in: defaults)
        spin()
        check(tile.isEnabled && tile.alphaValue == 1 && picture.rest == 0 && picture.progress == 0,
              "moved or resized, the picture wakes, resting where the story starts: off-centre, its home dashed")
        var now: TimeInterval = 10
        picture.clock = { now }
        picture.reducesMotion = { false }
        _ = tile.accessibilityPerformPress()
        check(resets == 1 && ClipboardHistoryPlacement.isDefault(in: defaults) && !tile.isEnabled, "pressing it resets the Palette, and it dims")
        check(picture.isPlaying && picture.progress == 0 && picture.rest == 1, "and the picture plays the Palette easing home")
        now += ClipboardDesign.Motion.story
        picture.tick()
        check(!picture.isPlaying && picture.progress == 1, "ending at home")
        _ = tile.accessibilityPerformPress()
        check(resets == 1, "dimmed, it does nothing")
        ClipboardHistoryPlacement(frame: NSRect(x: 40, y: 40, width: 700, height: 400), visible: NSRect(x: 0, y: 0, width: 1400, height: 900),
                                  display: "fixture").save(in: defaults)
        spin()
        picture.reducesMotion = { true }
        _ = tile.accessibilityPerformPress()
        check(resets == 2 && !picture.isPlaying && picture.progress == 1, "under Reduce Motion the reset shows home at once")
        opened.controller.palette = .none
    }

    private static func testStillFrames(_ board: NSPasteboard) {
        let opened = build(board)
        show(opened)
        let window = opened.window, c = opened.controller.controls
        func frames() -> [NSRect] { descendants(opened.document).map(inWindow) }
        let atRest = frames(), windowAtRest = window.frame
        for tile in c.choices.flatMap(\.tiles) {
            tile.picture.reducesMotion = { true }
            tile.hover(true)
            check(same(frames(), atRest), "hovering \(tile.name) moves nothing")
            tile.hover(false)
        }
        for info in c.infoButtons {
            info.open()
            check(same(frames(), atRest), "\(info.topic)'s linktip moves nothing")
            info.close()
        }
        c.dismissalTuner.submit(1)
        check(same(frames(), atRest), "changing a value moves nothing")
        let tips = ClipboardShortcutTips.shared
        tips.show(tips.allTips(in: window), in: window)
        let shownTips = ClipboardShortcutTips.layer(in: window)?.tips.map(\.key.shown) ?? []
        check(shownTips.contains("⌥⌘R"), "⌘ held: Reset's ⌥⌘R tip floats over Settings (\(shownTips), sources \(tips.allTips(in: window).map(\.anchor.key.shown)))")
        check(same(frames(), atRest) && window.frame == windowAtRest, "and nothing moves")
        tips.show([], in: window)
    }

    private static func testDrawing(_ board: NSPasteboard) {
        let opened = build(board)
        show(opened)
        let content = opened.window.contentView!
        let tuner = opened.controller.motionTuners[0]
        change(tuner)
        func pixels() -> Data {
            content.layoutSubtreeIfNeeded()
            let rect = tuner.undoMagnet.convert(tuner.undoMagnet.bounds, to: content)
            let rep = content.bitmapImageRepForCachingDisplay(in: rect)!
            content.cacheDisplay(in: rect, to: rep)
            return rep.tiffRepresentation!
        }
        let hidden = pixels()
        opened.window.makeFirstResponder(tuner.keyView)
        check(!tuner.undoMagnet.isHidden && !tuner.undoMagnet.isHiddenOrHasHiddenAncestor && tuner.undoMagnet.alphaValue == 1, "the keyboard in the number shows its ↺")
        check(pixels() != hidden, "and Settings draws it where it sits")
        opened.window.makeFirstResponder(nil)
    }

    private static func testHover(_ board: NSPasteboard) {
        let opened = build(board)
        opened.settings.mode = .delayed
        show(opened)
        let window = opened.window, tuners = opened.tuners
        let track = tracker(window)!
        let corner = NSPoint(x: 2, y: 2)
        movePointer(to: corner, in: window, with: track)
        tuners.forEach(change)
        spin()
        check(shown(tuners).isEmpty, "with every field changed, nothing shows until the pointer comes")
        for tuner in tuners {
            tuner.scrollToVisible(tuner.bounds.insetBy(dx: 0, dy: -24))
            spin()
            movePointer(to: center(tuner.field), in: window, with: track)
            check(shown(tuners) == [tuner.spec.label] && !tuner.undoMagnet.isHidden, "the pointer on \(tuner.spec.label) shows its ↺, no one else's")
            let gap = NSPoint(x: inWindow(tuner.undoMagnet).midX, y: inWindow(tuner.field).maxY + ClipboardTuner.magnetGap / 2)
            movePointer(to: gap, in: window, with: track)
            check(shown(tuners) == [tuner.spec.label], "crossing the gap toward \(tuner.spec.label)'s ↺ keeps it")
        }
        movePointer(to: corner, in: window, with: track)
        check(shown(tuners).isEmpty, "the pointer leaving hides them")
        opened.settings.mode = .instant
        movePointer(to: center(tuners[0].field), in: window, with: track)
        check(tuners[0].history.canUndo && shown(tuners).isEmpty, "the dimmed hover delay shows none, though it has a step")
        opened.settings.mode = .delayed
        movePointer(to: nudged(center(tuners[0].field)), in: window, with: track)
        check(shown(tuners) == [tuners[0].spec.label], "in use again, it shows its own on the next move")
    }

    private static func testHandleTakesKeyboard(_ board: NSPasteboard) {
        let opened = build(board)
        show(opened)
        let window = opened.window, tuners = opened.tuners
        let track = tracker(window)!
        let typed = opened.controller.motionTuners[0], dragged = opened.controller.motionTuners[1]
        window.makeFirstResponder(typed.keyView)
        check(window.firstResponder is NSTextView, "a click into \(typed.spec.label)'s number gives it the keyboard")
        let handle = center(dragged.handle)
        movePointer(to: handle, in: window, with: track)
        func mouse(_ type: NSEvent.EventType, x: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: handle.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
        }
        let press = mouse(.leftMouseDown, x: handle.x)
        window.sendEvent(press)
        check(window.contentView!.hitTest(window.contentView!.superview!.convert(handle, from: nil)) === dragged.handle, "the press lands on \(dragged.spec.label)'s handle")
        dragged.handle.mouseDown(with: press)
        dragged.handle.mouseDragged(with: mouse(.leftMouseDragged, x: handle.x + 20))
        dragged.handle.mouseUp(with: mouse(.leftMouseUp, x: handle.x + 20))
        check(dragged.history.canUndo && opened.settings.drawerMotion(for: .closing).duration == dragged.value / 1000, "the drag changed \(dragged.spec.label)")
        check(!(window.firstResponder is NSTextView) && typed.entry.currentEditor() == nil, "pressing a handle left \(typed.spec.label)'s number")
        movePointer(to: center(dragged.field), in: window, with: track)
        check(shown(tuners) == [dragged.spec.label], "the field just dragged shows its ↺ under the pointer (\(shown(tuners)))")
        let commandZ = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: window.windowNumber,
                                        context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!
        check(window.performKeyEquivalent(with: commandZ) && !dragged.history.canUndo && dragged.value == dragged.spec.defaultValue, "and ⌘Z undoes the drag, as its ↺ ⌘Z says")

        window.makeFirstResponder(typed.keyView)
        let own = typed.field.convert(NSPoint(x: typed.field.bounds.maxX - 2, y: typed.field.bounds.midY), to: nil)
        window.sendEvent(NSEvent.mouseEvent(with: .leftMouseDown, location: own, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        check((window.firstResponder as? NSTextView)?.delegate === typed.entry, "a press on \(typed.spec.label)'s own field keeps its number")
        window.makeFirstResponder(nil)
    }

    private static func testReopenUnderPointer(_ board: NSPasteboard) {
        let opened = build(board)
        show(opened)
        let window = opened.window, tuners = opened.tuners
        let track = tracker(window)!
        let (tuner, other) = (opened.controller.motionTuners[0], opened.controller.motionTuners[1])
        change(tuner)
        movePointer(to: NSPoint(x: 2, y: 2), in: window, with: track)
        movePointer(to: center(tuner.field), in: window, with: track)
        check(shown(tuners) == [tuner.spec.label], "the pointer on \(tuner.spec.label) shows its ↺")
        opened.controller.close()
        check(shown(tuners).isEmpty, "closing Settings under the pointer leaves no magnet for the next opening")
        show(opened)
        check(shown(tuners).isEmpty, "opened again, nothing shows before the pointer moves")
        movePointer(to: nudged(center(tuner.field)), in: window, with: track)
        check(shown(tuners) == [tuner.spec.label], "the pointer's next move on \(tuner.spec.label) shows its ↺ again (\(shown(tuners)))")
        movePointer(to: center(other.field), in: window, with: track)
        check(shown(tuners).isEmpty, "and moving on to a field with nothing to undo hides it")
    }
}
