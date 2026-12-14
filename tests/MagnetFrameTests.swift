import AppKit

@main enum MagnetFrameTests {
    static var assertions = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    static func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1e-9 }

    static let H: CGFloat = 1000
    static func js(_ left: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
        NSRect(x: left, y: H - top - height, width: width, height: height)
    }
    static func jsPoint(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: H - y) }
    static let target = js(100, 100, 200, 80)
    static func allOff() -> MagnetFrame {
        var f = MagnetFrame()
        f.corners = Dictionary(uniqueKeysWithValues: MagnetSlot.corners.map { ($0, false) })
        f.sides = Dictionary(uniqueKeysWithValues: MagnetSlot.edges.map { ($0, false) })
        return f
    }

    static func main() {
        testModel()
        testPointer()
        testStyles()
        testBuiltInEquivalence()
        testSolverUsesFrames()
        testStore()
        testEditor()
        print("PASS: \(assertions) magnet frame assertions; windows never ordered on screen, no clipboard contents")
    }

    static func testModel() {
        let f = MagnetFrames.defaultFrame()
        check(MagnetSlot.corners.allSatisfy(f.enabled) && MagnetSlot.edges.allSatisfy(f.enabled), "default frame enables all 4 corners and 12 edge thirds")
        check(f.order == MagnetSlot.defaultOrder && Set(MagnetSlot.defaultOrder).count == MagnetSlot.slotIDs.count && MagnetSlot.slotIDs.count == 16, "the default order holds each of the 16 slots once")

        check(MagnetFrames.parseFrame(nil) == f, "parseFrame(null) is the default frame")
        let parsed = MagnetFrames.parseFrame(["outset": "x", "reach": 12, "corners": ["tl": false, "tr": "no"], "sides": ["top-left": false]] as [String: Any])
        check(parsed.outset == 0 && parsed.reach == 12 && !parsed.enabled(.tl) && parsed.enabled(.tr) && !parsed.enabled(.topLeft) && parsed.enabled(.topRight),
              "parseFrame refuses junk and keeps valid fields")
        check(MagnetFrames.parseFrame(["reach": true]).reach == 0, "a boolean is not a number")
        let half = MagnetFrames.parseFrame(["sides": ["top-left": false, "right-bottom": false]])
        check(!half.enabled(.topLeft) && !half.enabled(.rightBottom) && half.enabled(.topCenter), "old half-side frames keep their choices; centre thirds start allowed")

        check(MagnetFrames.frameRect(target, outset: 10) == js(90, 90, 220, 100), "frameRect grows every side by the outset")
        check(MagnetFrames.frameRect(target, outset: -1000).height == 0 && MagnetFrames.outsetRange(target).lowerBound == -40, "and cannot invert")

        let rect = MagnetFrames.frameRect(target, outset: 0), range = MagnetFrames.reachRange(rect.height)
        let inner = MagnetFrames.cornerAnchor(rect, .tl, reach: range.lowerBound)
        check(near(inner.y, rect.midY) && near(inner.x - rect.minX, rect.maxY - inner.y), "reach runs inward to the vertical centre")
        let outer = MagnetFrames.cornerAnchor(rect, .br, reach: range.upperBound), corner = jsPoint(300, 180)
        check(near(hypot(outer.x - corner.x, outer.y - corner.y), rect.height) && near(outer.x - corner.x, corner.y - outer.y), "and outward one frame-height on the diagonal")
        check(MagnetFrames.cornerAnchor(rect, .br, reach: range.upperBound * 5) == outer, "reach is clamped")
        for c in MagnetSlot.corners {
            let p = MagnetFrames.cornerAnchor(rect, c, reach: 30), q = MagnetFrames.cornerPoint(rect, c)
            check(near(abs(p.x - q.x), abs(p.y - q.y)) && near(hypot(p.x - q.x, p.y - q.y), 30), "\(c) stays on its 45° diagonal")
        }

        let r = js(0, 0, 300, 90)
        func seg(_ e: MagnetSlot) -> [CGPoint] { let s = MagnetFrames.edgeSegment(r, e); return [s.0, s.1] }
        check(seg(.topLeft) == [jsPoint(0, 0), jsPoint(100, 0)] && seg(.topCenter) == [jsPoint(100, 0), jsPoint(200, 0)], "top thirds")
        check(seg(.bottomRight) == [jsPoint(200, 90), jsPoint(300, 90)] && seg(.leftMiddle) == [jsPoint(0, 30), jsPoint(0, 60)], "bottom and left thirds")
        check(MagnetSlot.bottomRight.anchor! == (.bottom, .end) && MagnetSlot.rightMiddle.anchor! == (.right, .center) && MagnetSlot.topCenter.anchor! == (.top, .center), "anchorOf")

        let size = NSSize(width: 60, height: 20)
        check(MagnetFrames.sideSlot(rect, .topCenter, size: size) == js(170, 71, 60, 20), "centre thirds centre the magnet")
        check(MagnetFrames.sideSlot(rect, .rightMiddle, size: size) == js(309, 130, 60, 20), "right-middle")
        check(MagnetFrames.sideSlot(rect, .bottomLeft, size: size) == js(100, 189, 60, 20), "end thirds align to their end")
        check(MagnetFrames.sideSlot(rect, .topRight, size: size) == js(240, 71, 60, 20) && MagnetFrames.sideSlot(rect, .leftBottom, size: size) == js(31, 160, 60, 20),
              "side slots keep the magnet gap outside the frame")
        check(MagnetFrames.cornerSlot(rect, .br, reach: 0, size: NSSize(width: 20, height: 20)) == js(290, 170, 20, 20), "a corner slot centres on its anchor")

        let o = MagnetFrames.parseOrder(["br", "nope", "br", "left-middle"])
        check(MagnetFrames.parseOrder(nil) == MagnetSlot.defaultOrder && o.prefix(2) == [.br, .leftMiddle] && o.count == 16, "parseOrder keeps valid unique ids first, then fills")
        check(MagnetFrames.promote(f, .bl).order.prefix(2) == [.bl, .topCenter], "promote")

        check(!MagnetFrames.togglePart(f, .circle(.tl)).enabled(.tl) && !MagnetFrames.togglePart(f, .side(.leftMiddle)).enabled(.leftMiddle), "togglePart flips one part")
        check(MagnetFrames.dragFrame(f, .side(.topLeft), dx: 50, dy: 7, target: target).outset == 7 && MagnetFrames.dragFrame(f, .side(.leftTop), dx: 12, dy: 0, target: target).outset == -12
              && MagnetFrames.dragFrame(f, .side(.bottomCenter), dx: 0, dy: -10, target: target).outset == 10 && MagnetFrames.dragFrame(f, .side(.rightMiddle), dx: 10, dy: 0, target: target).outset == 10,
              "dragging any edge third moves all four sides together")
        check(MagnetFrames.dragFrame(f, .circle(.br), dx: 10, dy: -10, target: target).reach == 14 && MagnetFrames.dragFrame(f, .circle(.tl), dx: 10, dy: -10, target: target).reach == -14
              && MagnetFrames.dragFrame(f, .circle(.tr), dx: 900, dy: 900, target: target).reach == 80 && MagnetFrames.dragFrame(f, .circle(.tr), dx: -900, dy: -900, target: target).reach == -57,
              "dragging any circle sets one shared reach, clamped")
        var far = f; far.reach = 80
        let shrunk = MagnetFrames.dragFrame(far, .side(.rightMiddle), dx: -20, dy: 0, target: target)
        check(shrunk.outset == -20 && shrunk.reach == 40, "shrinking the frame re-clamps reach")

        var two = allOff(); two.corners[.br] = true; two.sides[.leftTop] = true
        let slots = MagnetFrames.allowedSlots(rect, two, size: size, gap: 10)
        check(slots.map(\.id) == [.leftTop, .br] && slots[0].box == js(30, 100, 60, 20), "allowedSlots lists enabled slots in the frame's order")
        check(MagnetFrames.cornerSlot(rect, .br, reach: 0, size: NSSize(width: 24, height: 24)) == js(288, 168, 24, 24), "corner slot")
        check(MagnetFrames.allowedSlots(rect, allOff(), size: size).isEmpty && MagnetFrames.allowedSlots(rect, MagnetFrames.promote(two, .br), size: size, gap: 10).map(\.id) == [.br, .leftTop],
              "nothing allowed lists nothing; promote reorders")

        let view = js(0, 0, 1200, 800)
        check(MagnetFrames.placeMagnet(target, f, size: size, view: view)?.id == .topCenter, "placeMagnet takes the first allowed slot that fits")
        check(MagnetFrames.placeMagnet(js(100, 10, 200, 80), f, size: size, view: view)?.id == .bottomCenter, "one that leaves the view is skipped")
        check(MagnetFrames.placeMagnet(target, allOff(), size: size, view: view) == nil, "no allowed slot places nothing")
        check(MagnetFrames.placeMagnet(target, f, size: size, view: view, gap: -25)?.id == .tr, "a side slot that would cover the target is skipped; a corner may sit on it")
    }

    static func testPointer() {
        typealias P = MagnetFramePointer
        let a = MagnetFramePart.circle(.tl), b = MagnetFramePart.side(.topLeft)
        let hover = P.idle.next(.move(a, .zero))
        check(hover.state == .hover(a) && P.hover(a).next(.move(nil, .zero)).state == .idle && P.hover(a).next(.move(b, .zero)).state == .hover(b), "idle ↔ hover")
        let down = P.idle.next(.down(a, CGPoint(x: 5, y: 5)))
        check(down.effect == .begin(a) && P.idle.next(.down(nil, .zero)).state == .idle && P.idle.next(.down(nil, .zero)).effect == nil, "down on a part presses it; on nothing is ignored")
        check(down.state.next(.move(a, CGPoint(x: 6, y: 6))).state == down.state, "a tiny move stays pressed")
        check(down.state.next(.up).effect == .toggle(a) && down.state.next(.up).state == .hover(a), "release toggles")
        let drag = down.state.next(.move(nil, CGPoint(x: 15, y: 5)))
        check(drag.effect == .drag(a, dx: 10, dy: 0) && drag.state.next(.move(b, CGPoint(x: 25, y: 9))).effect == .drag(a, dx: 20, dy: 4), "past 3 points it drags")
        check(drag.state.next(.up).effect == .commit(a), "release commits")
        check(down.state.next(.cancel).effect == .revert && drag.state.next(.cancel).state == .idle && P.hover(a).next(.cancel).effect == nil, "cancel reverts a gesture")
        check(P.idle.next(.up).state == .idle && drag.state.next(.down(b, .zero)).state == drag.state, "ignored events")
    }

    static func testStyles() {
        typealias S = MagnetFrameStyling
        let a = MagnetFrameInstance(id: "a", type: "chip"), b = MagnetFrameInstance(id: "b", type: "chip"), c = MagnetFrameInstance(id: "c", type: "card")
        let base = MagnetFrames.defaultFrame()
        func with(_ change: (inout MagnetFrame) -> Void) -> MagnetFrame { var f = base; change(&f); return f }
        check(S.effectiveFrame(MagnetFrameStyles(), a) == base, "an instance with no overrides follows its type")
        let edited = with { $0.outset = 12; $0.corners[.tr] = false }
        let s1 = S.setInstanceFrame(MagnetFrameStyles(), a, edited)
        check(s1.overrides["a"] == MagnetFrameOverrides(outset: 12, corners: [.tr: false]) && s1.overrides["a"]!.names == ["outset", "tr"], "editing records only what differs")
        check(S.effectiveFrame(s1, a) == edited && S.effectiveFrame(s1, b) == base, "and only for that instance")
        check(S.setInstanceFrame(s1, a, base).overrides["a"] == nil, "editing back to the type clears the override")
        check(S.effectiveFrame(S.resetInstance(s1, a), a) == base, "reset drops an instance's overrides")
        var s = S.setInstanceFrame(MagnetFrameStyles(), a, with { $0.outset = 12; $0.reach = 4 })
        s = S.setInstanceFrame(s, b, with { $0.reach = 9 })
        s = S.setInstanceFrame(s, c, with { $0.reach = 9 })
        let r = S.redefineType(s, a, [a, b, c])
        check(r.types["chip"]?.outset == 12 && r.overrides["a"] == nil && S.effectiveFrame(r, b).outset == 12 && S.effectiveFrame(r, b).reach == 9, "redefining moves the others and keeps their own overrides")
        check(r.overrides["c"] == MagnetFrameOverrides(reach: 9) && S.effectiveFrame(r, c).outset == 0, "another type's instance is untouched")
        let pruned = S.redefineType(S.setInstanceFrame(S.setInstanceFrame(MagnetFrameStyles(), a, with { $0.outset = 12 }), b, with { $0.outset = 12 }), a, [a, b, c])
        check(pruned.overrides["b"] == nil, "redefining prunes an override that now matches")
        let junk = S.parseStyles(["types": ["chip": ["outset": 5]], "overrides": ["a": ["outset": 3, "corners": ["tr": "no", "bl": false], "junk": 1], "b": ["nope": 1]]] as [String: Any])
        check(junk.types["chip"]?.outset == 5 && junk.overrides == ["a": MagnetFrameOverrides(outset: 3, corners: [.bl: false])] && S.parseStyles(nil) == MagnetFrameStyles(),
              "parseStyles keeps valid parts and drops junk")
        check(S.parseStyles(S.encode(r)) == r, "styles survive a round trip through the kit's JSON shape")
        var five = base; five.order = [.topLeft, .topCenter, .topRight, .rightTop, .rightMiddle] + base.order.filter { ![.topLeft, .topCenter, .topRight, .rightTop, .rightMiddle].contains($0) }
        check(S.swapSlots(five, .topLeft, .rightTop).order.prefix(5) == [.rightTop, .topCenter, .topRight, .topLeft, .rightMiddle], "swap trades two places")
        var two = allOff(); two.corners[.tr] = true; two.corners[.br] = true
        check(S.nudgeSlot(two, two.ranked[1], by: -1).ranked.first == two.ranked[1] && S.nudgeSlot(two, two.ranked[0], by: -1) == two, "nudge moves among allowed slots only")
        let first = S.withFrame(MagnetFrameStyles(), edited, a)
        check(first.types["chip"] == edited && first.overrides.isEmpty, "the first edit of a kind defines its frame")
        check(S.withFrame(first, with { $0.outset = 3 }, a).overrides["a"]?.outset == 3, "later edits are this one's overrides")
        check(S.withoutFrame(first, a) == MagnetFrameStyles(), "0 returns the kind to built-in placement")
        check(S.Preset.cornerOnly.apply(base).ranked == [.br] && S.Preset.leftRight.apply(base).ranked.allSatisfy { [.left, .right].contains($0.anchor?.side) }
              && S.Preset.noCorners.apply(base).ranked.count == 12 && S.Preset.all.apply(allOff()).ranked.count == 16, "presets 1–4")
    }

    static func legacyCandidates(size: NSSize, control: NSRect, inside: NSRect?, gap: CGFloat) -> [(NSRect, ClipboardTipPlacement)] {
        let right = control.maxX - size.width, middle = control.midY - size.height / 2
        var list: [(NSRect, ClipboardTipPlacement)] = [
            (NSRect(x: right, y: control.maxY + gap, width: size.width, height: size.height), .above),
            (NSRect(x: right, y: control.minY - gap - size.height, width: size.width, height: size.height), .below)]
        if let inside { list.append((NSRect(x: inside.maxX - size.width, y: inside.midY - size.height / 2, width: size.width, height: size.height), .inside)) }
        list.append((NSRect(x: control.maxX + gap, y: middle, width: size.width, height: size.height), .trailing))
        list.append((NSRect(x: control.minX - gap - size.width, y: middle, width: size.width, height: size.height), .leading))
        return list
    }

    static func testBuiltInEquivalence() {
        var compared = 0
        for control in [NSRect(x: 100, y: 50, width: 60, height: 22), NSRect(x: 0, y: 0, width: 16, height: 16), NSRect(x: 12.5, y: 300.5, width: 233, height: 28), NSRect(x: -40, y: 7, width: 3, height: 90)] {
            for size in [NSSize(width: 30, height: 16), NSSize(width: 16, height: 16), NSSize(width: 61.5, height: 24)] {
                for gap: CGFloat in [3, 4.5, 0.75] {
                    for kind in ClipboardTipKind.allCases where kind != .tabs {
                        let inside: NSRect? = kind == .field ? control.insetBy(dx: 4, dy: 3) : nil
                        let now = ClipboardTipPlacement.candidates(size: size, control: control, inside: inside, gap: gap, kind: kind, frame: kind.builtIn)
                        let then = legacyCandidates(size: size, control: control, inside: inside, gap: gap)
                        check(now.map(\.frame) == then.map(\.0) && now.map(\.placement) == then.map(\.1), "\(kind)'s built-in frame reproduces the old places exactly (\(control), \(size), \(gap))")
                        compared += 1
                    }
                }
            }
        }
        check(ClipboardTipKind.field.builtIn.ranked == [.topRight, .bottomRight, .rightMiddle, .leftMiddle] && ClipboardTipKind.field.insideFollows == .bottomRight,
              "a field's inside place has no slot: it follows bottom-right")
        let controls = [NSRect(x: 0, y: 0, width: 40, height: 28), NSRect(x: 40, y: 0, width: 80, height: 28), NSRect(x: 120, y: 2, width: 33.5, height: 24)]
        let sizes = [NSSize(width: 30, height: 16), NSSize(width: 16, height: 16), NSSize(width: 22, height: 16)]
        let row = ClipboardTipPlacement.rowCandidates(sizes: sizes, controls: controls, gap: 3)
        let top: CGFloat = 28, bottom: CGFloat = 0
        let legacy = [zip(sizes, controls).map { NSRect(x: $1.midX - $0.width / 2, y: top + 3, width: $0.width, height: $0.height) },
                      zip(sizes, controls).map { NSRect(x: $1.midX - $0.width / 2, y: bottom - 3 - $0.height, width: $0.width, height: $0.height) }]
        check(row.map(\.frames) == legacy && row.map(\.placement) == [.slot(.topCenter), .slot(.bottomCenter)], "a tab bar's built-in frame reproduces the shared row (\(compared) single cases too)")
    }

    static func testSolverUsesFrames() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let button = ClipboardButton("Copy", shortcut: ClipboardKeyLabel(shown: "⌘C", spoken: "Command-C"))
        button.frame = NSRect(x: 150, y: 80, width: 60, height: 22)
        container.addSubview(button)
        let store = ClipboardTipFrameStore(defaults: nil)
        func placement() -> ClipboardTipPlacement? {
            let request = ClipboardTipSolver.requests([(view: button, anchor: button.shortcutTips[0])], in: container, frames: store)[0]
            return ClipboardTipSolver.options(for: request, room: container.bounds, obstacles: []).first?.placement
        }
        check(placement() == .above, "nothing edited: the tip sits above, as before")
        let instance = ClipboardTipInstance(kind: .button, key: "⌘C")
        store.save(MagnetFrameStyling.withFrame(store.styles, MagnetFrameStyling.Preset.cornerOnly.apply(ClipboardTipKind.button.builtIn), instance.styled, builtIn: ClipboardTipKind.button.builtIn))
        check(placement() == .slot(.br), "every button follows its kind's frame")
        var left = ClipboardTipKind.button.builtIn; left.order = [.leftMiddle] + left.order.filter { $0 != .leftMiddle }
        store.save(MagnetFrameStyling.withFrame(store.styles, left, instance.styled, builtIn: ClipboardTipKind.button.builtIn))
        check(placement() == .leading && store.styles.overrides[instance.id] != nil, "one control's override beats its kind")
        check(ClipboardTipInstance.styled(id: instance.id) == instance.styled, "an id names its kind")
    }

    static func testStore() {
        let suite = "ClipEdgeMagnetFrameTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ClipboardTipFrameStore(defaults: defaults)
        var styles = MagnetFrameStyles(); styles.types["button"] = MagnetFrameStyling.Preset.noCorners.apply(ClipboardTipKind.button.builtIn)
        store.save(styles)
        let json = defaults.data(forKey: ClipboardTipFrameStore.defaultsKey).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        check(json?["types"] != nil && json?["overrides"] != nil, "saved under ClipEdgeMagnetFrames in the kit's JSON shape")
        check(ClipboardTipFrameStore(defaults: defaults).styles == styles, "a new launch reads the same styles")
        store.save(MagnetFrameStyles())
        check(defaults.object(forKey: ClipboardTipFrameStore.defaultsKey) == nil, "nothing edited leaves nothing saved")
        defaults.set(Data("junk".utf8), forKey: ClipboardTipFrameStore.defaultsKey)
        check(ClipboardTipFrameStore(defaults: defaults).styles == MagnetFrameStyles(), "unreadable data falls back to built-in placement")
    }

    static func key(_ characters: String, code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    static func testEditor() {
        let suite = "ClipEdgeMagnetFrameEditorTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); ClipboardTipFrames.store = ClipboardTipFrameStore(defaults: nil) }
        ClipboardTipFrames.store = ClipboardTipFrameStore(defaults: defaults)
        let window = ClipboardWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        let copy = ClipboardButton("Copy", shortcut: ClipboardKeyLabel(shown: "⌘C", spoken: "Command-C"))
        let paste = ClipboardButton("Paste", shortcut: ClipboardKeyLabel(shown: "⌘V", spoken: "Command-V"))
        copy.frame = NSRect(x: 200, y: 200, width: 60, height: 22)
        paste.frame = NSRect(x: 300, y: 200, width: 60, height: 22)
        [copy, paste].forEach(window.contentView!.addSubview)
        ClipboardShortcutTips.shared.register(window)
        let editor = ClipboardFrameEditor.shared
        let instance = ClipboardTipInstance(kind: .button, key: "⌘C")

        check(!editor.handle(key("ƒ", code: 3, [.option]), in: window) && !editor.isOpen, "⌥F alone is not the editor's key")
        check(editor.handle(key("F", code: 3, [.shift, .option]), in: window) && editor.isOpen, "⇧⌥F opens the editor in a ClipEdge window")
        check(editor.target?.instance == instance && window.contentView!.subviews.last === editor.overlay, "it edits the first control with a tip, over everything")
        check(editor.claims(key("1", code: 18)), "while open, its keys come before the drawer's and the window's")
        let overlay = editor.overlay!
        overlay.layout()
        let g = overlay.geometry()!
        check(g.numbers.map(\.id) == [.topRight, .bottomRight, .rightMiddle, .leftMiddle], "it numbers the built-in places in order")
        check(g.part(at: g.numbers[0].center) == .number(.topRight) && g.part(at: g.circle(.tl)) == .circle(.tl), "a number and a circle are each a part")
        let (a, b) = MagnetFrames.edgeSegment(g.rect, .topLeft)
        check(g.part(at: CGPoint(x: (a.x + b.x) / 2, y: a.y)) == .side(.topLeft), "an edge third is a part")

        _ = editor.handle(key("2", code: 19), in: window)
        check(editor.frame.ranked == [.br] && editor.store.styles.types["button"] != nil, "2: corner only, defining the kind's frame")
        _ = editor.handle(key("z", code: 6, [.command]), in: window)
        check(editor.store.styles == MagnetFrameStyles(), "⌘Z undoes")
        _ = editor.handle(key("z", code: 6, [.command, .shift]), in: window)
        check(editor.frame.ranked == [.br], "⇧⌘Z redoes")
        _ = editor.handle(key("0", code: 29), in: window)
        check(editor.store.styles == MagnetFrameStyles(), "0: back to built-in placement")

        let edge = MagnetFrames.edgeSegment(g.rect, .rightMiddle), mid = CGPoint(x: edge.0.x, y: (edge.0.y + edge.1.y) / 2)
        overlay.feed(.down(.side(.rightMiddle), mid), at: mid)
        check(editor.handle(key("1", code: 18), in: window) && editor.store.styles == MagnetFrameStyles(), "keys wait while a part is pressed")
        overlay.feed(.move(nil, CGPoint(x: mid.x + 10, y: mid.y)), at: CGPoint(x: mid.x + 10, y: mid.y))
        overlay.feed(.up, at: CGPoint(x: mid.x + 10, y: mid.y))
        check(editor.frame.outset == 10, "dragging a side outward grows the frame")
        overlay.feed(.down(.circle(.tl), g.circle(.tl)), at: g.circle(.tl))
        overlay.feed(.up, at: g.circle(.tl))
        check(editor.store.styles.overrides[instance.id]?.corners[.tl] == true, "clicking an off part turns it on, as this one's override")
        check(editor.overrideNames == ["tl"], "the panel can name the override")

        let g2 = overlay.geometry()!, one = g2.numbers[0], two = g2.numbers[1]
        overlay.feed(.down(.number(one.id), one.center), at: one.center)
        overlay.feed(.move(nil, two.center), at: two.center)
        overlay.feed(.up, at: two.center)
        check(editor.frame.ranked.prefix(2) == [two.id, one.id], "dragging number 1 onto 2 swaps them")
        _ = editor.handle(key("X", code: 7, [.shift]), in: window)
        check(editor.store.styles.overrides[instance.id] == nil && editor.frame.outset == 10, "⇧X resets this one to its kind")
        _ = editor.handle(key("\t", code: 48), in: window)
        check(editor.target?.instance.key == "⌘V", "Tab moves to the next control")
        let tips = ClipboardShortcutTips.sources(in: window.contentView!).count
        check(tips > 2 && ClipboardFrameEditor.target(in: window, after: paste)?.instance.key == "⌘C", "the panel's own buttons are never the target")

        check(ClipboardTipFrameStore(defaults: defaults).styles == editor.store.styles, "every edit is saved")
        overlay.layout()
        let picture = overlay.bitmapImageRepForCachingDisplay(in: overlay.bounds)!
        overlay.cacheDisplay(in: overlay.bounds, to: picture)
        let drawn = (0..<picture.pixelsWide).contains { x in (picture.colorAt(x: x, y: picture.pixelsHigh / 4)?.alphaComponent ?? 0) > 0 }
        check(drawn && overlay.panel.frame.minY == 8 && overlay.panel.frame.maxY < copy.frame.minY && editor.overlay?.panel.heading.stringValue.hasPrefix("Buttons · ⌘V") == true,
              "the frame and its panel draw off screen; a control near the top puts the panel at the bottom")
        if let path = ProcessInfo.processInfo.environment["MAGNET_FRAME_RENDER"] { try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)) }
        check(editor.handle(key("\u{1b}", code: 53), in: window) && !editor.isOpen && overlay.superview == nil, "Esc closes the editor")
        check(!editor.claims(key("1", code: 18)), "closed, the editor claims nothing but its toggle")

        let recorder = ClipboardShortcutRecorder(frame: NSRect(x: 20, y: 20, width: 120, height: 22))
        var recorded: ClipboardShortcut?
        recorder.onRecord = { recorded = $0 }
        window.contentView!.addSubview(recorder)
        recorder.performClick(nil)
        let toggle = key("F", code: 3, [.shift, .option])
        check(recorder.isRecording && window.firstResponder === recorder && ClipboardFrameEditor.yields(in: window), "a recording shortcut recorder holds the keyboard")
        check(!editor.handle(toggle, in: window) && !editor.isOpen, "⇧⌥F passes through to a recording shortcut recorder")
        recorder.keyDown(with: toggle)
        check(recorded == ClipboardShortcut(keyCode: 3, modifiers: [.shift, .option]) && !recorder.isRecording, "so ⇧⌥F can be recorded as a global shortcut")
        check(!ClipboardFrameEditor.yields(in: window) && editor.handle(toggle, in: window) && editor.isOpen, "once recording ends, ⇧⌥F opens the editor again")
        editor.close()
    }
}
