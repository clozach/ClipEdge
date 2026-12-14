import AppKit

@main enum MagnetAnnouncerTests {
    private static var assertions = 0
    private static var failures: [String] = []
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        if !condition() { failures.append(message) }
    }

    private static func state(_ store: ClipboardStore) -> String? { store.magnetAnnouncement["state"] as? String }
    private static func kind(_ store: ClipboardStore) -> String? { store.magnetAnnouncement["kind"] as? String }
    private static func count(_ store: ClipboardStore) -> Int? { store.magnetAnnouncement["changeCount"] as? Int }

    static func main() {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        for value in ["A", "B", "C"] {
            board.clearContents()
            board.setString(value, forType: .string)
            _ = store.saveNow()
        }
        store.cancelStaging()
        var changes = 0
        store.onHeldItemChange = { changes += 1 }

        check(state(store) == "released", "no magnet announces released")
        let middle = store.entries[1]
        store.selectForPaste(middle)
        check(state(store) == "held" && kind(store) == "pickedUp", "a pickup announces a held picked-up magnet")
        check(count(store) == board.changeCount, "the announcement names the clipboard the pickup wrote")
        check(changes > 0, "picking up reports the change")

        let before = changes
        store.consumeMagnet(atChangeCount: board.changeCount - 1)
        check(store.liftedEntryID == middle.id && changes == before, "a stale consume leaves the magnet held")
        store.consumeMagnet(atChangeCount: board.changeCount)
        check(store.liftedEntryID == nil && state(store) == "released", "a matching consume drops the magnet")
        check(board.string(forType: .string) == "B", "consuming keeps the sent item on the clipboard")
        check(store.entries.map(\.id).contains(middle.id), "consuming keeps the history entry")

        store.previewInCarousel(store.entries[2])
        check(kind(store) == "previewed", "a preview announces itself as a preview, not a pickup")
        store.cancelStaging()
        check(state(store) == "released", "closing the preview announces released")

        let names = ClipboardMagnetAnnouncer.Names(prefix: "magnet-announcer-test.\(UUID().uuidString)")
        let center = DistributedNotificationCenter.default()
        var heard: [[AnyHashable: Any]] = []
        let listener = center.addObserver(forName: names.announcement, object: nil, queue: .main) {
            heard.append($0.userInfo ?? [:])
        }
        var consumed: [Int] = []
        let announcer = ClipboardMagnetAnnouncer(
            center: center, names: names, state: { ["state": "held", "kind": "copied", "changeCount": 9] },
            consume: { consumed.append($0) })
        center.postNotificationName(names.query, object: nil, userInfo: nil, deliverImmediately: true)
        center.postNotificationName(names.consume, object: nil, userInfo: ["changeCount": 9], deliverImmediately: true)
        center.postNotificationName(names.consume, object: nil, userInfo: ["changeCount": "9"], deliverImmediately: true)
        let deadline = Date().addingTimeInterval(3)
        while (heard.isEmpty || consumed.isEmpty) && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        check(heard.first?["state"] as? String == "held" && heard.first?["changeCount"] as? Int == 9,
              "a query is answered with the current state")
        check(consumed == [9], "a consume request passes its clipboard on; a malformed one is ignored")
        withExtendedLifetime(announcer) {}
        center.removeObserver(listener)

        if failures.isEmpty {
            print("MagnetAnnouncerTests: \(assertions) assertions passed")
        } else {
            failures.forEach { print("FAIL: \($0)") }
            exit(1)
        }
    }
}
