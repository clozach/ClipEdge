import AppKit

@main enum HoverTests {
    static var assertions = 0, failures = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard !condition() else { return }
        #if BEFORE
        failures += 1
        print("FAIL: \(message)")
        #else
        fatalError("FAIL: \(message)")
        #endif
    }

    static func main() {
        _ = NSApplication.shared
        #if !BEFORE
        transitionChecks()
        #endif
        let drawer = ClipboardBrowserView(frame: NSRect(x: 0, y: 0, width: 390, height: 700))
        drawer.update(entries: rows("Note"), attachedID: nil)
        scroll("drawer list", drawer, canvas: drawer.canvas)
        let grid = ClipboardBrowserView(frame: NSRect(x: 0, y: 0, width: 390, height: 700))
        grid.update(entries: rows("Picture", kind: .image), attachedID: nil)
        grid.choose(.images)
        scroll("Images grid", grid, canvas: grid.canvas)
        let window = ClipboardHistoryView(frame: NSRect(x: 0, y: 0, width: 800, height: 470))
        window.update(entries: rows("Line"))
        scroll("window list", window, canvas: window.canvas)
        let pinned = ClipboardBrowserView(frame: NSRect(x: 0, y: 0, width: 390, height: 700))
        let entries = rows("Pinned")
        entries.forEach { $0.pin = .regular }
        pinned.canvas.pinsOnly = true
        pinned.update(entries: entries, attachedID: nil)
        pinsOnly(pinned)
        guard failures == 0 else { print("\(failures) of \(assertions) hover assertions failed"); exit(1) }
        print("PASS: \(assertions) hover assertions; windows never ordered on screen, a made-up pointer")
    }

    static func rows(_ name: String, kind: ClipboardKind = .text) -> [ClipboardEntry] {
        (0..<30).map { index in
            let title = String(format: "%@ %02d", name, index)
            return ClipboardEntry(fingerprint: title, capturedAt: Date(timeIntervalSince1970: 1_780_000_000 - Double(index) * 60),
                                  payloads: [ClipboardPayload(values: [(.string, Data(title.utf8))])],
                                  title: title, detail: "Fixture", kind: kind, thumbnail: nil)
        }
    }

    struct Rig {
        let window: ShownWindow
        let canvas: ClipboardCanvas
        var pointer: NSPoint { window.pointer }
        func move(_ point: NSPoint) { window.pointer = point }
        var shown: [String] { canvas.tiles.filter { canvas.isAttached($0) && $0.pinControls?.isHidden == false }.map(\.entry.title) }
        var reaching: [String] { canvas.tiles.filter { canvas.isAttached($0) && $0.pinControls?.fire.isHidden == false }.map(\.entry.title) }
        func screen(_ tile: ClipboardTile, y: CGFloat? = nil) -> NSPoint {
            window.convertPoint(toScreen: tile.convert(NSPoint(x: tile.bounds.midX, y: y ?? tile.bounds.midY), to: nil))
        }
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.enterExitEvent(with: type, location: window.convertPoint(fromScreen: pointer), modifierFlags: [], timestamp: 0,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
        }
        func scroll(by rows: Int) {
            let clip = canvas.enclosingScrollView!.contentView
            let step = canvas.tiles[canvas.columns].frame.minY - canvas.tiles[0].frame.minY
            clip.scroll(to: NSPoint(x: 0, y: clip.bounds.minY + step * CGFloat(rows)))
            canvas.enclosingScrollView!.reflectScrolledClipView(clip)
            canvas.tiles.forEach { $0.updateTrackingAreas(); $0.pinControls?.updateTrackingAreas() }
        }
        func tile(under point: NSPoint) -> ClipboardTile {
            let local = canvas.convert(window.convertPoint(fromScreen: point), from: nil)
            return canvas.tiles.first { $0.frame.contains(local) }!
        }
    }

    static func makeRig(_ view: NSView, canvas: ClipboardCanvas) -> Rig {
        let window = ShownWindow(contentRect: NSRect(origin: NSPoint(x: 140, y: 90), size: view.frame.size), styleMask: [.borderless],
                                 backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        canvas.pointer = { [unowned window] in window.pointer }
        return Rig(window: window, canvas: canvas)
    }

    static func scroll(_ surface: String, _ view: NSView, canvas: ClipboardCanvas) {
        let rig = makeRig(view, canvas: canvas)
        let first = canvas.tiles[0]
        rig.move(rig.screen(first))
        first.mouseEntered(with: rig.event(.mouseEntered))
        check(rig.shown == [first.entry.title], "\(surface): hovering a row shows its pin (\(rig.shown))")
        rig.scroll(by: 3)
        let second = rig.tile(under: rig.pointer)
        check(second !== first, "\(surface): three rows scrolled under the still pointer")
        second.mouseEntered(with: rig.event(.mouseEntered))
        check(rig.shown.count == 1, "\(surface): after scrolling under the pointer one row shows a pin, not \(rig.shown.count) (\(rig.shown))")
        check(rig.shown == [second.entry.title], "\(surface): the pin is on the row under the pointer (\(rig.shown))")
        rig.scroll(by: 2)
        let third = rig.tile(under: rig.pointer)
        check(rig.shown == [third.entry.title], "\(surface): scrolling under a still pointer moves the pin to the row now under it (\(rig.shown))")
        let above = canvas.enclosingScrollView!.convert(NSPoint(x: 20, y: -6), to: nil)
        rig.move(rig.window.convertPoint(toScreen: above))
        third.mouseExited(with: rig.event(.mouseExited))
        canvas.mouseExited(with: rig.event(.mouseExited))
        check(rig.shown.isEmpty, "\(surface): leaving the list hides every pin (\(rig.shown))")
    }

    static func pinsOnly(_ view: ClipboardBrowserView) {
        let rig = makeRig(view, canvas: view.canvas)
        let first = view.canvas.tiles[0]
        check(rig.shown.count == view.canvas.tiles.filter(view.canvas.isAttached).count && rig.reaching.isEmpty,
              "Pins only: every pinned row shows its resting pushpin and no 🔥")
        rig.move(rig.screen(first, y: 12))
        first.mouseEntered(with: rig.event(.mouseEntered))
        first.pinControls!.setPinHover(true)
        check(rig.reaching == [first.entry.title], "Pins only: the pin under the pointer opens its button and 🔥 (\(rig.reaching))")
        rig.scroll(by: 3)
        let second = rig.tile(under: rig.pointer)
        second.mouseEntered(with: rig.event(.mouseEntered))
        second.pinControls!.setPinHover(true)
        check(rig.reaching.count == 1, "Pins only: after scrolling one pin shows its 🔥, not \(rig.reaching.count) (\(rig.reaching))")
        check(first.pinControls!.pin.stuck, "Pins only: the pin the pointer left rests again")
    }

    #if !BEFORE
    static func transitionChecks() {
        let a = UUID(), b = UUID()
        let moves: [(ClipboardHover, ClipboardHover.Spot, ClipboardHover)] = [
            (.none, .outside, .none), (.row(a), .outside, .none), (.pin(a), .outside, .none),
            (.none, .row(a), .row(a)), (.row(a), .row(b), .row(b)), (.pin(a), .row(a), .row(a)),
            (.row(a), .pin(a), .pin(a)), (.row(a), .pin(b), .pin(b)),
            (.pin(a), .pinBranch(a), .pin(a)), (.row(a), .pinBranch(a), .row(a)), (.pin(a), .pinBranch(b), .row(b)),
        ]
        for (from, spot, to) in moves {
            check(from.moved(to: spot) == to, "\(from) moved to \(spot) is \(to) (\(from.moved(to: spot)))")
        }
        let forced: [(ClipboardHover, ClipboardHover)] = [
            (ClipboardHover.row(a).forcingRow(b, true), .row(b)), (ClipboardHover.pin(a).forcingRow(a, true), .pin(a)),
            (ClipboardHover.pin(a).forcingRow(a, false), .none), (ClipboardHover.row(b).forcingRow(a, false), .row(b)),
            (ClipboardHover.row(b).forcingPin(a, true), .pin(a)), (ClipboardHover.pin(a).forcingPin(a, false), .row(a)),
            (ClipboardHover.pin(b).forcingPin(a, false), .pin(b)),
        ]
        check(forced.allSatisfy { $0.0 == $0.1 }, "a row or pin set by hand replaces the one hover, and leaving only clears its own")
        check(ClipboardHover.pin(a).row == a && ClipboardHover.row(b).row == b && ClipboardHover.none.row == nil, "a pin's hover is also its row's")
    }
    #endif
}

final class ShownWindow: NSWindow {
    var pointer = NSPoint.zero
    override var isVisible: Bool { true }
    override var occlusionState: NSWindow.OcclusionState { .visible }
}
