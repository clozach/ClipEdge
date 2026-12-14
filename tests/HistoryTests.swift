import AppKit
import QuickLookUI

@main enum HistoryTests {
    private static var assertions = 0
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    private static func key(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], characters: String = "") -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    static func main() {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        ClipboardDemo.seed(store, board: board)
        for text in ["Trip: pack a notebook", "Trip: book a room"] {
            board.clearContents(); board.setString(text, forType: .string); _ = store.saveNow()
        }
        board.clearContents()
        let rich = NSPasteboardItem()
        rich.setString("Rich note", forType: .string)
        rich.setData(Data("{\\rtf1\\ansi\\b Rich note}".utf8), forType: .rtf)
        board.writeObjects([rich]); _ = store.saveNow()
        store.cancelStaging()
        check(store.entries.count == 7 && store.entries[0].title == "Rich note", "fixture has seven entries, newest first")

        var staging: [String] = []
        store.onStagingChange = { staging.append(String(describing: $0).components(separatedBy: "(")[0]) }
        let room = store.entries[1], picture = store.entries[4]
        check(store.makeCurrent(room) && store.entries[0] === room && board.string(forType: .string) == "Trip: book a room", "make current writes the clipboard and promotes")
        check(store.stagedEntryID == nil && staging.isEmpty, "make current holds nothing and shows no magnet")
        store.selectForPaste(store.entries[2])
        check(store.liftedEntryID != nil && store.makeCurrent(room) && store.stagedEntryID == nil && staging.last == "invalidated", "make current ends an existing pickup")
        let richEntry = store.entries.first { $0.title == "Rich note" }!
        check(store.makeCurrent(richEntry) && board.data(forType: .rtf) != nil, "rich entry is on the clipboard in full")
        let countBefore = store.entries.count
        guard let loan = store.beginPlainTextPaste() else { fatalError("FAIL: plain loan begins") }
        check(board.string(forType: .string) == "Rich note" && board.data(forType: .rtf) == nil, "lent clipboard holds plain text only")
        check(board.pasteboardItems?.first?.types.contains(transient) == true, "lent copy is marked transient for clipboard managers")
        _ = store.saveNow()
        check(store.entries.count == countBefore && store.entries[0] === richEntry, "the lent text never becomes a history entry")
        store.endPlainTextPaste(loan + 1)
        check(board.data(forType: .rtf) == nil, "another loan's token does not end this one")
        store.endPlainTextPaste(loan)
        check(board.data(forType: .rtf) != nil && board.pasteboardItems?.first?.types.contains(transient) == false, "ending the loan restores the full item")
        check(store.makeCurrent(picture) && store.beginPlainTextPaste() != nil, "a picture lends too")
        check(board.string(forType: .string) == picture.metadata.pasteText && picture.metadata.pasteText.contains(" × "), "a picture pastes its facts as plain text")
        board.clearContents(); board.setString("Copied meanwhile", forType: .string)
        store.endPlainTextPaste()
        _ = store.saveNow()
        check(board.string(forType: .string) == "Copied meanwhile" && store.entries[0].title == "Copied meanwhile", "a newer copy wins over the returning loan")
        store.cancelStaging()
        board.clearContents()
        let secret = NSPasteboardItem()
        secret.setString("hunter2", forType: .string); secret.setData(Data(), forType: concealed)
        board.writeObjects([secret]); _ = store.saveNow()
        check(!store.entries.contains { $0.title == "hunter2" }, "concealed copies stay out of history")
        let secretLoan = store.beginPlainTextPaste()
        check(secretLoan != nil && board.string(forType: .string) == "hunter2" && board.pasteboardItems?.first?.types.contains(concealed) == true,
              "an untracked clipboard lends its own text, still concealed, not an older entry")
        store.endPlainTextPaste()
        check(board.string(forType: .string) == "hunter2" && !store.entries.contains { $0.title == "hunter2" }, "the untracked clipboard returns untouched")
        board.clearContents(); _ = store.saveNow()
        let top = store.entries[0]
        check(store.beginPlainTextPaste() != nil && board.string(forType: .string) == top.plainTextForPaste, "an empty clipboard takes the top entry")
        store.endPlainTextPaste()
        staging = []

        var front: pid_t? = 500, posted: [pid_t] = [], failures = 0, now = 0.0
        var scheduled: [() -> Void] = []
        var environment = ClipboardPaster.Environment()
        environment.frontmost = { front }
        environment.postPaste = { posted.append($0); return true }
        environment.schedule = { _, action in scheduled.append(action) }
        environment.now = { now }
        environment.failed = { failures += 1 }
        func runScheduled() { while !scheduled.isEmpty { scheduled.removeFirst()() } }
        let paster = ClipboardPaster(store: store, environment: environment)
        var activations = 0
        let ahead = ClipboardPaster.Target(pid: 500) { activations += 1 }
        let behind = ClipboardPaster.Target(pid: 900) { activations += 1; front = 900 }
        let stuck = ClipboardPaster.Target(pid: 901) { activations += 1 }
        let notebook = store.entries.first { $0.title == "Trip: pack a notebook" }!
        paster.paste(notebook, into: ahead)
        check(posted.isEmpty && scheduled.count == 1 && activations == 0, "the app in front is not activated; paste waits for its window")
        runScheduled()
        check(posted == [500] && board.string(forType: .string) == "Trip: pack a notebook" && store.entries[0] === notebook, "Paste goes to the app in front with the entry on the clipboard")
        paster.paste(room, into: behind); runScheduled()
        check(activations == 1 && posted == [500, 900], "another app is brought forward first")
        paster.paste(notebook, into: stuck)
        for _ in 0..<5 { now += 0.5; let pending = scheduled; scheduled = []; pending.forEach { $0() } }
        check(posted.count == 2 && failures == 1 && board.string(forType: .string) == "Trip: pack a notebook", "an app that never comes forward gets no Paste; the entry stays on the clipboard")
        paster.paste(room, into: nil)
        check(failures == 2 && board.string(forType: .string) == "Trip: book a room", "with nowhere to paste the entry still becomes current")
        front = 500
        _ = store.makeCurrent(richEntry)
        paster.paste(richEntry, into: ahead, plain: true)
        scheduled.removeFirst()()
        check(posted.last == 500 && board.data(forType: .rtf) == nil && board.string(forType: .string) == "Rich note", "plain paste sends Paste while the clipboard holds text only")
        runScheduled()
        check(board.data(forType: .rtf) != nil, "the full item returns after the plain paste")
        posted = []; failures = 0

        let panel = HistoryTestPanel(contentRect: NSRect(x: 0, y: 0, width: 700, height: 440), styleMask: [], backing: .buffered, defer: true)
        let materializer = ClipboardMaterializer(root: ClipboardMaterializer.defaultRoot.deletingLastPathComponent().appendingPathComponent("ClipEdge-history-tests-\(UUID().uuidString)"))
        defer { materializer.removeAll() }
        let previews = ClipboardPreviewService(materializer: materializer)
        let history = ClipboardHistoryController(store: store, paster: paster, previewService: previews, panel: panel)
        var prepared = 0, opened: [UUID] = []
        history.prepare = { prepared += 1; return ahead }
        history.openInPreview = { entry, done in opened.append(entry.id); done(nil) }
        history.sendSources = ClipboardSendTo.Sources(
            openers: { _ in [URL(fileURLWithPath: "/Applications/Preview.app"), URL(fileURLWithPath: "/System/Applications/Preview.app")] },
            running: { [ClipboardSendTo.RunningApp(pid: 900, name: "Notes", url: nil), ClipboardSendTo.RunningApp(pid: 500, name: "Zed", url: nil)] },
            pasteTarget: { pid in ClipboardPaster.Target(pid: pid) { front = pid } })
        let canvas = history.view.canvas, sendTo = history.view.sendTo, search = history.view.search
        @discardableResult func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], _ characters: String = "") -> Bool {
            history.handleKey(key(code, modifiers, characters: characters))
        }
        func type(_ query: String) { search.stringValue = query; history.view.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification)) }
        var typingInSearch: Bool { (panel.firstResponder as? NSTextView)?.delegate === search }
        let order = { store.entries.map(\.id) }
        check(!history.isVisible && history.selectedEntry == nil, "window starts closed")
        history.hotKeyPressed()
        check(history.isVisible && prepared == 1 && panel.isVisible && typingInSearch, "first press opens the window with the keyboard in its search field")
        check(history.selectedEntry === store.entries[0] && canvas.tiles.count == store.entries.count, "the newest entry is preselected")
        check(!canvas.acceptsFirstResponder && history.view.tabs.refusesFirstResponder && history.view.footer.subviews.compactMap { $0 as? NSButton }.allSatisfy(\.refusesFirstResponder),
              "clicking the list, tabs or buttons leaves the keyboard in the search field")
        check(history.view.countText.hasPrefix("\(store.entries.count) of \(store.entries.count) items"), "the count says how many items show")
        check(canvas.tiles.allSatisfy { $0.style == .compact }, "rows are compact")
        check(history.view.card.entryID == store.entries[0].id && history.view.card.edgeText.contains("words"), "the card shows the selection with its facts along the edge")
        history.hotKeyPressed()
        check(history.selectedEntry === store.entries[1] && history.view.card.entryID == store.entries[1].id, "a second press selects the next older entry")
        press(125); check(history.selectedEntry === store.entries[2], "Down selects the older entry")
        press(124); check(history.selectedEntry === store.entries[3], "Right also moves down")
        press(126); check(history.selectedEntry === store.entries[2], "Up selects the newer entry")
        press(123); check(history.selectedEntry === store.entries[1], "Left also moves up")
        for _ in 0..<(store.entries.count - 1) { history.hotKeyPressed() }
        check(history.selectedEntry === store.entries[0], "repeated presses wrap from the oldest back to the newest")
        press(126); check(history.selectedEntry === store.entries[0], "Up stops at the newest entry")
        check(history.view.footer.items.map(\.title) == ["Paste ⏎", "Plain text ⌃⌘⏎", "Copy ⌘C", "Send to ⇥", "Open in Preview ⌘O", "Raw data ⌘I", "Delete ⌘⌫"], "every action button names its key")
        check(history.view.footer.hintText == "\(ClipboardShortcut.history.displayString) older", "the footer's hint names the older-item shortcut and explains no Esc")
        check(!press(0, [], "a") && !press(51) && !press(51, .option) && !press(123, .shift) && !press(124, .command), "letters, ⌫, ⌥⌫ and modified arrows go to the search field")
        check(press(48, .shift) && typingInSearch && !history.isSending, "⇧Tab does not move the keyboard out of the search field")

        canvas.choose(store.entries[4].id)
        type("trip")
        let trips = store.entries.filter { $0.title.hasPrefix("Trip") }
        check(canvas.tiles.map(\.entry.id) == trips.map(\.id) && trips.count == 2, "typing shows only the matching entries")
        check(history.selectedEntry === trips[0] && history.view.countText.contains("2 of \(store.entries.count) items") && history.view.countText.contains("“trip”"), "the newest match is selected and counted beside the active query")
        check(!history.view.footer.hintText.lowercased().contains("esc"), "with a search the hint still explains no Esc")
        press(125); check(history.selectedEntry === trips[1], "Down moves within the matches")
        press(126); check(history.selectedEntry === trips[0], "Up moves within the matches")
        check(!press(124) && history.selectedEntry === trips[0], "with text in the search, Right goes to the search field and the selection stays")
        press(125)
        check(!press(123) && history.selectedEntry === trips[1], "with text in the search, Left goes to the search field and the selection stays")
        history.hotKeyPressed(); check(history.selectedEntry === trips[0], "the shortcut wraps within the matches")
        type("")
        canvas.choose(store.entries[1].id)
        check(press(124) && history.selectedEntry === store.entries[2], "with the search emptied, Right moves down again")
        check(press(123) && history.selectedEntry === store.entries[1], "and Left moves up again")
        type("trip")
        type("no such words")
        check(canvas.tiles.isEmpty && history.view.emptyText == "No matches for “no such words”" && history.selectedEntry == nil, "empty results repeat their search")
        check(press(36) && history.isVisible && posted.isEmpty, "Return with nothing shown pastes nothing")
        press(53)
        check(history.isVisible && search.stringValue.isEmpty && canvas.tiles.count == store.entries.count, "Esc clears the search and keeps the window")
        check(history.selectedEntry === store.entries[0], "clearing the search selects the newest entry")

        let pictures = store.entries.filter(\.isImage)
        canvas.choose(pictures[1].id)
        check(press(19, .command, "2") && history.view.currentTab == .images, "⌘2 shows Images")
        check(canvas.tiles.map(\.entry.id) == pictures.map(\.id) && history.selectedEntry === pictures[1], "Images keeps the selected picture")
        check(press(18, .command, "1") && history.view.currentTab == .text && canvas.tiles.allSatisfy { !$0.entry.isImage }, "⌘1 shows Text")
        check(history.selectedEntry === canvas.tiles.first?.entry, "a tab without the selection selects its newest entry")
        type("trip"); check(canvas.tiles.count == 2, "search works within a tab")
        type("")
        history.view.tabs.selectedSegment = ClipboardBrowserTab.images.rawValue
        history.view.tabs.sendAction(history.view.tabs.action!, to: history.view.tabs.target)
        check(history.view.currentTab == .images && canvas.tiles.count == pictures.count, "clicking a tab does the same")
        press(29, .command, "0"); check(history.view.currentTab == .all && canvas.tiles.count == store.entries.count, "⌘0 shows everything again")
        history.close(); history.hotKeyPressed()
        check(history.view.currentTab == .all && search.stringValue.isEmpty && history.selectedEntry === store.entries[0], "each opening starts from All, no search, newest first")

        var pointer = NSPoint(x: 400, y: 300)
        history.view.canvas.pointer = { pointer }
        history.close(); history.hotKeyPressed()
        canvas.tiles[3].onHover?()
        check(history.selectedEntry === store.entries[0], "a row under the resting pointer does not replace the newest entry")
        history.hotKeyPressed(); canvas.tiles[5].onHover?()
        check(history.selectedEntry === store.entries[1], "stepping by keyboard is not undone by the row now under the pointer")
        press(125); canvas.tiles[5].onHover?()
        check(history.selectedEntry === store.entries[2], "arrow keys keep the selection under a still pointer")
        type("trip"); canvas.tiles[1].onHover?()
        check(history.selectedEntry === canvas.tiles[0].entry, "results that appear under a still pointer do not take the selection")
        type("")
        pointer.x += 3; canvas.tiles[5].onHover?()
        check(history.selectedEntry === store.entries[5], "once the pointer moves, hover selects")
        canvas.choose(store.entries[0].id)
        check(staging.isEmpty && store.stagedEntryID == nil, "browsing holds nothing and shows no magnet")

        press(125); press(125)
        let chosen = history.selectedEntry!
        let beforePaste = order()
        press(36)
        check(!history.isVisible && !panel.isVisible, "Return closes the window")
        runScheduled()
        check(posted == [500] && store.entries[0] === chosen && board.string(forType: .string) == chosen.plainText, "Return pastes the selection and moves it to the top")
        check(order() == [chosen.id] + beforePaste.filter { $0 != chosen.id }, "only the pasted entry moves")
        check(!press(36), "keys do nothing once the window is closed")

        history.hotKeyPressed()
        canvas.choose(richEntry.id)
        press(36, [.control, .command])
        scheduled.removeFirst()()
        check(!history.isVisible && posted.last == 500 && board.data(forType: .rtf) == nil && board.string(forType: .string) == "Rich note", "⌃⌘Return pastes text without its styling")
        runScheduled()
        check(board.data(forType: .rtf) != nil && store.entries[0] === richEntry, "afterwards the clipboard holds the full entry again")
        let reading = Date().addingTimeInterval(60)
        while picture.isReadingPictureWords, Date() < reading { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        history.hotKeyPressed()
        canvas.choose(picture.id)
        press(36, [.control, .command])
        scheduled.removeFirst()()
        check(!picture.isReadingPictureWords && board.string(forType: .string) == (picture.pictureWords ?? picture.metadata.pasteText),
              "⌃⌘Return on a picture pastes the words read in it, else its facts (\(board.string(forType: .string) ?? "nothing"))")
        runScheduled()
        check(board.string(forType: .string) == nil && store.entries[0] === picture, "the picture itself returns to the clipboard")
        history.hotKeyPressed()
        check(press(36, .command) && press(36, .option) && history.isVisible, "other Return chords do nothing")

        let clipboardBefore = board.pasteboardItems?.first?.types ?? []
        let orderBefore = order()
        press(126); press(125); press(125)
        let lifted = history.selectedEntry!
        staging = []
        let pastesBefore = posted.count
        check(press(8, .command, "c") && !history.isVisible, "⌘C closes the window")
        check(store.liftedEntryID == lifted.id && board.string(forType: .string) == lifted.plainText && staging == ["pickedUp"], "⌘C puts it on the clipboard, held by the cursor magnet")
        check(order() == orderBefore && posted.count == pastesBefore && scheduled.isEmpty, "⌘C pastes nothing and moves nothing yet")
        store.cancelStaging()
        check(store.liftedEntryID == nil && board.pasteboardItems?.first?.types == clipboardBefore && order() == orderBefore, "Esc in another app brings back the previous clipboard")
        history.hotKeyPressed(); press(125); press(125)
        let kept = history.selectedEntry!
        press(8, .command, "c"); store.commitStagedPaste()
        check(store.entries[0] === kept && store.liftedEntryID == nil, "pasting it moves it to the top")
        staging = []

        history.hotKeyPressed()
        canvas.choose(picture.id)
        check(press(31, .command, "o") && opened == [picture.id] && !history.isVisible, "⌘O opens the selected item in Preview and closes the window")

        posted = []
        history.hotKeyPressed()
        type("trip")
        let sendEntry = history.selectedEntry!
        check(sendEntry.kind != .image && sendEntry.fileURLs.isEmpty, "fixture selection is plain text")
        press(48)
        check(history.isSending && panel.firstResponder === sendTo && !sendTo.isHidden && !history.view.showsCard, "Tab opens Send to beside the selected row")
        check(!press(53) && history.isSending, "while choosing an app, the list's keys belong to Send to")
        check(sendTo.targets == [.paste(pid: 900, name: "Notes", app: nil), .paste(pid: 500, name: "Zed", app: nil)], "text can only be pasted into running apps")
        check(history.view.footer.items.map(\.title) == ["Send ⏎", "Back ←"], "Send to names its own keys")
        sendTo.keyDown(with: key(125)); check(sendTo.selected?.name == "Zed", "Down chooses the next app")
        sendTo.keyDown(with: key(125)); check(sendTo.selected?.name == "Zed", "Down stops at the last app")
        history.hotKeyPressed(); check(sendTo.selected?.name == "Notes", "the window's shortcut steps through apps and wraps")
        sendTo.keyDown(with: key(6, characters: "z")); check(sendTo.selected?.name == "Zed", "typing a name jumps to that app")
        sendTo.keyDown(with: key(123))
        check(!history.isSending && history.isVisible && typingInSearch && history.selectedEntry === sendEntry && history.view.showsCard, "Left goes back to the same selected row")
        check(search.stringValue == "trip" && search.currentEditor()?.selectedRange == NSRange(location: 4, length: 0), "the search is kept, with the caret at its end")
        press(48); sendTo.keyDown(with: key(53))
        check(!history.isSending && history.isVisible && history.selectedEntry === sendEntry, "Esc goes back without closing the window")
        press(48); sendTo.keyDown(with: key(36)); runScheduled()
        check(!history.isVisible && store.entries[0] === sendEntry && board.string(forType: .string) == sendEntry.plainText, "Return sends: the entry becomes current and the window closes")
        check(posted == [900] && front == 900, "Send to brings the chosen app forward, then pastes")

        history.hotKeyPressed()
        check(history.view.footer.items.count == 7, "reopening restores the browsing actions")
        canvas.choose(picture.id); press(48)
        check(sendTo.targets.count == 3 && sendTo.targets[0].isOpen && sendTo.targets[0].name == "Preview" && !sendTo.targets[1].isOpen, "a picture lists apps that open it first, one row per app")
        if case .open(_, let items) = sendTo.targets[0] { check(items.count == 1 && items[0].pathExtension == "tiff", "the picture is opened from a derived file") }
        sendTo.keyDown(with: key(53))

        canvas.choose(store.entries[2].id)
        let doomed = history.selectedEntry!, neighbour = store.entries[3]
        let countBeforeDelete = store.entries.count
        press(51, .command)
        check(canvas.armedID == doomed.id && store.entries.count == countBeforeDelete && canvas.selected?.isArmed == true, "first ⌘⌫ only arms the row")
        check(!history.view.footer.hintText.lowercased().contains("esc"), "while a delete waits the hint explains no Esc; the row asks with its keys")
        press(53)
        check(canvas.armedID == nil && history.isVisible && store.entries.count == countBeforeDelete, "Esc keeps the row and the window")
        press(51, .command); press(125)
        check(canvas.armedID == nil && store.entries.count == countBeforeDelete, "moving away keeps the row")
        canvas.choose(doomed.id); press(51, .command); press(0, [], "a")
        check(canvas.armedID == nil && store.entries.count == countBeforeDelete, "typing keeps the row")
        canvas.choose(doomed.id)
        press(51, .command); press(51, .command)
        check(!store.entries.contains { $0 === doomed } && store.entries.count == countBeforeDelete - 1, "second ⌘⌫ deletes the entry")
        check(history.selectedEntry === neighbour && canvas.tiles.count == store.entries.count, "the next row takes the selection")

        let held = history.selectedEntry!
        board.clearContents(); board.setString("Copied while open", forType: .string); _ = store.saveNow()
        check(canvas.tiles.first?.entry.title == "Copied while open" && history.selectedEntry === held, "a new copy joins the list without moving the selection")
        store.cancelStaging()
        press(53)
        check(!history.isVisible && !panel.isVisible, "Esc closes the window")
        history.show()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: panel)
        check(!history.isVisible, "clicking elsewhere closes the window")

        let small = NSRect(x: 100, y: 50, width: 500, height: 300)
        let fitted = ClipboardHistoryController.frame(in: small)
        check(small.contains(fitted) && fitted.width <= 500 - 16 && fitted.height <= 300 - 16, "the window never exceeds a small display")
        let large = ClipboardHistoryController.frame(in: NSRect(x: 0, y: 0, width: 1_800, height: 1_100))
        check(large.size == ClipboardHistoryController.preferredSize && abs(large.midX - 900) <= 1 && large.midY > 550, "on a large display it is centered, slightly above the middle")
        let both = URL(fileURLWithPath: "/Applications/Both.app"), onlyA = URL(fileURLWithPath: "/Applications/OnlyA.app")
        let a = URL(fileURLWithPath: "/tmp/a.pdf"), b = URL(fileURLWithPath: "/tmp/b.png")
        let sources = ClipboardSendTo.Sources(openers: { $0 == a ? [onlyA, both] : [both] }, running: { [] }, pasteTarget: { _ in nil })
        check(ClipboardSendTo.targets(opening: [a, b], sources: sources) == [.open(app: both, items: [a, b])], "several files list only apps that open all of them")
        check(ClipboardSendTo.targets(opening: [], sources: sources).isEmpty, "nothing to open and nothing running means no targets")
        let linkEntry = ClipboardEntry(fingerprint: "link", capturedAt: Date(), payloads: [ClipboardPayload(values: [(.string, Data("https://example.com/a".utf8))])],
                                       title: "https://example.com/a", detail: "example.com", kind: .link, thumbnail: nil)
        check(ClipboardSendTo.openItems(for: linkEntry, materializer: materializer) == [URL(string: "https://example.com/a")!], "a link is opened as its address")
        check(ClipboardSendTo.openItems(for: notebook, materializer: materializer).isEmpty, "plain text has nothing to open")

        let drawerPanel = HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        let popoverPanel = HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        let magnet = ClipboardMagnetController(panel: HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), commandClickEnabled: false)
        let drawer = ClipboardDrawerController(store: store, magnetController: magnet, panel: drawerPanel, defaults: nil,
                                               paster: paster, sendToPopover: ClipboardSendToPopover(panel: popoverPanel))
        defer { drawer.stop(); store.stop(); board.releaseGlobally() }
        drawer.sendSources = history.sendSources
        drawer.show(on: NSScreen.main!)
        let drawerCanvas = drawer.browser.canvas
        drawerPanel.makeFirstResponder(drawerCanvas)
        let tileEntry = drawerCanvas.selected!.entry
        drawerCanvas.keyDown(with: key(48))
        check(drawer.sendToPopover.isVisible && popoverPanel.firstResponder === drawer.sendToPopover.view, "Tab on a drawer tile opens Send to with the keyboard")
        check(!drawer.allowsAutomaticHiding && drawer.contains(NSPoint(x: popoverPanel.frame.midX, y: popoverPanel.frame.midY)), "the drawer stays open while Send to is showing")
        check(NSScreen.main!.visibleFrame.contains(popoverPanel.frame) && !popoverPanel.frame.intersects(drawer.bodyFrame!), "Send to sits beside the drawer, inside the display")
        drawer.sendToPopover.view.keyDown(with: key(123))
        check(!drawer.sendToPopover.isVisible && drawer.isVisible && drawerPanel.firstResponder === drawerCanvas && drawerCanvas.selected?.entry === tileEntry, "Left goes back to the same tile")
        drawerCanvas.keyDown(with: key(48)); drawer.sendToPopover.view.keyDown(with: key(53))
        check(!drawer.sendToPopover.isVisible && drawer.isVisible && drawer.allowsAutomaticHiding, "Esc goes back and the drawer closes normally again")
        drawerCanvas.keyDown(with: key(48))
        posted = []; front = 900
        drawer.sendToPopover.view.keyDown(with: key(36)); runScheduled()
        check(!drawer.isVisible && !drawer.sendToPopover.isVisible && posted == [900] && store.entries[0] === tileEntry, "Return sends from the drawer and closes it")
        drawer.show(on: NSScreen.main!)
        var deleteRequests: [UUID] = []
        let drawerPerform = drawer.browser.perform
        drawer.browser.perform = { action, entry in
            guard action == .delete, let entry else { return drawerPerform(action, entry) }
            deleteRequests.append(entry.id); return true
        }
        drawerPanel.makeFirstResponder(drawerCanvas)
        let selectedTile = drawerCanvas.selected!.entry.id
        drawerCanvas.keyDown(with: key(51, .command)); drawerCanvas.keyDown(with: key(51))
        check(deleteRequests == [selectedTile, selectedTile], "⌘⌫ and ⌫ both ask to delete the selected tile")
        check(!drawer.handleDrawerKey(key(48)) && ClipboardTileTooltip.legendText(.drawer, asker: nil).contains("Send to ← Tab") && ClipboardTileTooltip.legendText(.drawer, asker: nil).contains("Delete ← ⌫ or ⌘⌫"), "the tile help lists Send to and both delete keys")
        let confirm = NSButton(title: "Delete Permanently", target: nil, action: nil)
        ClipboardDrawerController.acceptCommandDelete(confirm)
        check(confirm.performKeyEquivalent(with: key(51, .command, characters: "\u{7F}")) && !confirm.performKeyEquivalent(with: key(51, characters: "\u{7F}")) && !confirm.performKeyEquivalent(with: key(36, characters: "\r")),
              "the delete alert accepts a second ⌘⌫, and nothing plainer")

        let tile = drawerCanvas.tiles.first { $0.entry.kind == .text }!
        check(tile.tooltipDetails.contains("words") && tile.tooltipDetails.contains(tile.entry.fullDateTimeStamp) && tile.tooltipText.hasPrefix(tile.tooltipSummary), "tile help carries facts and the full date")
        let anchor = ClipboardDrawerPreviewAnchor(drawer: NSRect(x: 0, y: 100, width: 380, height: 700), screen: NSRect(x: 0, y: 0, width: 1_440, height: 900), edge: .left)
        let beside = anchor.frame(fitting: NSSize(width: 260, height: 300), centeredAtY: 880)
        check(beside.minX == 388 && beside.size == NSSize(width: 260, height: 300) && beside.maxY <= 892, "a companion beside the drawer follows its row and stays on the display")
        check(anchor.frame == anchor.frame(fitting: ClipboardDrawerPreviewAnchor.preferredSize), "the large preview keeps its own placement")

        drawer.hide(animated: false)
        history.hotKeyPressed()
        let total = store.entries.count
        check(ClipboardKeymap.window.action(for: key(51, [.shift, .command])) == nil && ClipboardKeymap.window.bindings.allSatisfy { $0.label?.shown != "⇧⌘⌫" },
              "⇧⌘⌫ is no longer one of the window's keys")
        press(51, .command)
        check(!press(51, [.shift, .command]) && canvas.armedID == nil && store.entries.count == total && history.isVisible && history.view.showsCard,
              "⇧⌘⌫ deletes nothing and asks nothing; like any other key it lets go of a waiting row delete")
        check(!history.view.subviews.contains { (($0 as? ClipboardButton)?.name ?? ($0 as? NSButton)?.title)?.hasPrefix("Delete all") == true }
              && !history.view.footer.items.contains { $0.title.contains("all") }, "no Delete all button, in the header or the footer")
        drawer.confirmDeletion = { _, _ in true }
        drawer.confirmClear()
        check(store.entries.isEmpty && history.isVisible && history.view.emptyText == "Copy something to begin" && history.view.countText.hasPrefix("0 of 0 items"),
              "the menu's Clear History deletes everything; the open window says so")
        check(press(36) && press(8, .command, "c") && history.isVisible && store.liftedEntryID == nil, "Return and ⌘C on an empty history do nothing")
        openingChecks()
        deletionChecks()
        armedRowChecks()
        searchReportChecks()
        paletteQuickLookChecks()
        positionChecks()
        searchUndoChecks()
        keyboardReturnChecks()
        magnetChecks()
        webCopyChecks()
        check(ClipboardKeymap.window.action(for: key(3, [.command], characters: "f")) == .find, "Command-F is the window's search key")
        check(ClipboardKeymap.window.action(for: key(3, [.command, .shift], characters: "f")) == nil, "Shift-Command-F is left alone")
        print("PASS: \(assertions) history-window/paste/send-to/opening assertions; named board, injected delivery, no input injection")
    }

    private static func keyboardReturnChecks() {
        let closing = HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        let behind = ClipboardWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        let question = UpdateConsentPanel { _ in }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        check(behind.canBecomeKey && question.canBecomeKey, "ClipEdge windows normally accept the keyboard")
        ClipboardWindow.orderOutReturningKeyboard(closing)
        check(!behind.canBecomeKey && !question.canBecomeKey && ClipboardWindow.mayBecomeKey(closing),
              "while one closes, no other ClipEdge window, the update question included, can take the keyboard")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        check(behind.canBecomeKey && question.canBecomeKey, "the next moment, every window accepts the keyboard again")
        let notKey = ClipboardWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        ClipboardWindow.orderOutReturningKeyboard(notKey)
        check(behind.canBecomeKey, "a window that no longer holds the keyboard (a click elsewhere closed it) gates nothing")
    }

    private static func magnetChecks() {
        let settings = ClipboardRevealSettings(defaults: nil)
        check(settings.magnetsEnabled && ClipboardMagnetSource.allCases.allSatisfy(settings.showsMagnet(for:)), "every magnet starts on")
        settings.magnetSources.remove(.copy)
        check(!settings.showsMagnet(for: .copy) && settings.showsMagnet(for: .drawer), "one source turns off alone")
        settings.magnetsEnabled = false
        check(ClipboardMagnetSource.allCases.allSatisfy { !settings.showsMagnet(for: $0) }, "the switch turns every magnet off")
        settings.magnetsEnabled = true
        check(settings.showsMagnet(for: .window) && !settings.showsMagnet(for: .copy), "turning the switch back on keeps the per-source choices")

        let suite = ClipboardMaterializer.privateSuiteName("ClipEdge-magnet-tests-")
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = ClipboardRevealSettings(defaults: defaults)
        saved.magnetsEnabled = false; saved.magnetSources = [.window]
        let reread = ClipboardRevealSettings(defaults: defaults)
        check(!reread.magnetsEnabled && reread.magnetSources == [.window], "the switch and the choices survive a relaunch")
        saved.magnetSources = []
        check(ClipboardRevealSettings(defaults: defaults).magnetSources.isEmpty, "every choice off stays off after a relaunch")
        defaults.set(["window", "someday"], forKey: "ClipEdgeMagnetSources")
        check(ClipboardRevealSettings(defaults: defaults).magnetSources == [.window], "a saved choice this version doesn't know is skipped")

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        store.attachesCopiesToCursor = { settings.showsMagnet(for: .copy) }
        board.clearContents(); board.setString("Copied with the copy magnet off", forType: .string); _ = store.saveNow()
        check(store.entries.first?.title == "Copied with the copy magnet off" && store.stagedEntryID == nil,
              "with On copy off, a copy joins the history without riding the cursor")
        settings.magnetSources.insert(.copy)
        board.clearContents(); board.setString("Copied with it on", forType: .string); _ = store.saveNow()
        check(store.stagedEntryID == store.entries.first?.id && store.heldMagnetSource == .copy, "with On copy on, the copy rides the cursor as before")
        store.cancelStaging()

        let panel = HistoryTestPanel(contentRect: NSRect(x: 0, y: 0, width: 700, height: 440), styleMask: [], backing: .buffered, defer: true)
        let materializer = ClipboardMaterializer(root: ClipboardMaterializer.defaultRoot.deletingLastPathComponent().appendingPathComponent("ClipEdge-magnet-tests-\(UUID().uuidString)"))
        defer { materializer.removeAll() }
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: ClipboardPreviewService(materializer: materializer), panel: panel)
        history.prepare = { nil }
        history.pickupMagnet = { settings.showsMagnet(for: .window) }
        settings.magnetSources.remove(.window)
        history.hotKeyPressed(); _ = history.handleKey(key(125))
        let older = history.selectedEntry!
        _ = history.handleKey(key(8, .command, characters: "c"))
        check(!history.isVisible && store.stagedEntryID == nil && store.entries.first === older && board.string(forType: .string) == older.plainTextForPaste,
              "with From the window off, ⌘C puts the entry on the clipboard and at the top, holding nothing")
        settings.magnetSources.insert(.window)
        history.hotKeyPressed(); _ = history.handleKey(key(125))
        let next = history.selectedEntry!
        _ = history.handleKey(key(8, .command, characters: "c"))
        check(store.stagedEntryID == next.id && store.heldMagnetSource == .window, "with From the window on, ⌘C holds the entry on the cursor as before")
        store.cancelStaging()

        let controller = ClipboardRevealSettingsController(settings: settings, screenFrame: { NSRect(x: 0, y: 0, width: 2_000, height: 4_000) })
        let content = controller.window!.contentView!
        let c = controller.controls
        let master = c.magnetSwitch, sources = c.sources
        let chosen = ClipboardMagnetSource.allCases.map(settings.magnetSources.contains)
        check(master.state == .on && sources.tiles.allSatisfy(\.isEnabled) && sources.tiles.map(\.isChosen) == chosen,
              "with magnets on, the three pictures are live, each chosen as saved")
        check(master.nextKeyView === sources && sources.nextKeyView === c.infos.magnets && c.infos.magnets.nextKeyView === c.updateKeys[0]
              && c.updateKeys[1].nextKeyView === c.edge, "the keyboard goes from the switch to the three pictures, then on, and wraps to the top")
        content.layoutSubtreeIfNeeded()
        let tall = controller.window!.frame.height, placed = sources.convert(sources.bounds, to: content)
        master.state = .off; _ = master.sendAction(master.action, to: master.target)
        check(!settings.magnetsEnabled && sources.tiles.allSatisfy { !$0.isEnabled && !$0.isHiddenOrHasHiddenAncestor && $0.alphaValue < 1 },
              "turning the switch off dims the three pictures, keeping them in view")
        check(controller.window!.frame.height == tall && sources.convert(sources.bounds, to: content) == placed, "nothing moves and the window keeps its size")
        check(!sources.canBecomeKeyView, "with the switch off, the keyboard skips the dimmed pictures")
        master.state = .on; _ = master.sendAction(master.action, to: master.target)
        check(sources.tiles.map(\.isChosen) == chosen, "turning it back on keeps each picture's choice")
        let window = settings.showsMagnet(for: .window)
        _ = sources.tiles[1].accessibilityPerformPress()
        check(settings.showsMagnet(for: .drawer) == !chosen[1] && settings.showsMagnet(for: .window) == window && sources.tiles[1].isChosen == !chosen[1],
              "each picture writes through on its own")
        _ = sources.tiles[1].accessibilityPerformPress()
        check(settings.showsMagnet(for: .drawer) == chosen[1] && sources.tiles[1].isChosen == chosen[1], "and another press turns it back")
        for view in [master, sources] as [NSView] {
            let frame = view.convert(view.bounds, to: content)
            check(frame.width > 0 && content.bounds.contains(frame), "each magnet control sits inside the window")
        }
    }

    private static func webCopyChecks() {
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        let layersValues = ClipboardWebCopies.figma()
        for values in [layersValues, ClipboardWebCopies.html(ClipboardWebCopies.plainHTML)] {
            board.clearContents(); board.writeObjects([ClipboardWebCopies.item(values)]); _ = store.saveNow()
        }
        store.cancelStaging()
        let page = store.entries[0], layers = store.entries[1]
        guard case .figma(let copy) = layers.kind else { fatalError("FAIL: the window's fixture holds Figma layers") }
        var posted: [pid_t] = [], scheduled: [() -> Void] = []
        var environment = ClipboardPaster.Environment()
        environment.frontmost = { 500 }
        environment.postPaste = { posted.append($0); return true }
        environment.schedule = { _, action in scheduled.append(action) }
        environment.failed = { fatalError("FAIL: a web copy's paste was refused") }
        let panel = HistoryTestPanel(contentRect: NSRect(x: 0, y: 0, width: 700, height: 440), styleMask: [], backing: .buffered, defer: true)
        let materializer = ClipboardMaterializer(root: ClipboardMaterializer.defaultRoot.deletingLastPathComponent().appendingPathComponent("ClipEdge-web-history-\(UUID().uuidString)"))
        defer { materializer.removeAll() }
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: environment),
                                                 previewService: ClipboardPreviewService(materializer: materializer), panel: panel)
        let ahead = ClipboardPaster.Target(pid: 500) {}
        history.prepare = { ahead }
        let browser = URL(fileURLWithPath: "/Applications/Fixture Browser.app")
        history.sendSources = ClipboardSendTo.Sources(openers: { $0 == copy.link ? [browser] : [] },
                                                      running: { [ClipboardSendTo.RunningApp(pid: 900, name: "Notes", url: nil)] }, pasteTarget: { _ in nil })
        let press = { (code: UInt16, modifiers: NSEvent.ModifierFlags) in _ = history.handleKey(key(code, modifiers)) }

        history.hotKeyPressed()
        history.view.canvas.choose(layers.id)
        check(history.view.card.entryID == layers.id && history.view.card.bodyText.contains(copy.explanation) && history.view.card.linkText == copy.link.absoluteString,
              "the card explains Figma layers and shows their link")
        check(history.view.card.bodyText.hasSuffix("⌃⌘⏎ pastes the link."), "the card names the key that pastes this row's link here")
        press(36, [.control, .command])
        scheduled.removeFirst()()
        check(posted == [500] && board.string(forType: .string) == copy.link.absoluteString && board.data(forType: .html) == nil, "⌃⌘⏎ pastes the link to the layers")
        while !scheduled.isEmpty { scheduled.removeFirst()() }
        check(board.data(forType: .html) == layersValues.first { $0.type == .html }?.data, "afterwards the layers are back on the clipboard for Figma")

        history.hotKeyPressed()
        history.view.canvas.choose(page.id)
        press(36, [.control, .command])
        scheduled.removeFirst()()
        check(board.string(forType: .string) == "ClipEdge fixture & HTML-only copy", "⌃⌘⏎ pastes an HTML-only copy's words")
        while !scheduled.isEmpty { scheduled.removeFirst()() }

        history.hotKeyPressed()
        history.view.canvas.choose(layers.id)
        press(48, [])
        check(history.view.sendTo.targets == [.open(app: browser, items: [copy.link]), .paste(pid: 900, name: "Notes", app: nil)],
              "Send to opens the layers' link in a browser first, then offers paste rows")
        history.view.sendTo.keyDown(with: key(53))
        history.view.canvas.choose(page.id)
        press(48, [])
        check(history.view.sendTo.targets == [.paste(pid: 900, name: "Notes", app: nil)], "an HTML-only copy can only be pasted")
        history.view.sendTo.keyDown(with: key(53))
        history.close()
    }

    private static func openingChecks() {
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        func copy(_ text: String) { board.clearContents(); board.setString(text, forType: .string); _ = store.saveNow(); store.cancelStaging() }
        ClipboardDemo.seed(store, board: board)
        ["Trip: pack a notebook", "Trip: book a room"].forEach(copy)
        let panel = HistoryTestPanel(contentRect: NSRect(x: 0, y: 0, width: 700, height: 440), styleMask: [], backing: .buffered, defer: true)
        let materializer = ClipboardMaterializer(root: ClipboardMaterializer.defaultRoot.deletingLastPathComponent().appendingPathComponent("ClipEdge-opening-tests-\(UUID().uuidString)"))
        defer { materializer.removeAll() }
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: ClipboardPreviewService(materializer: materializer), panel: panel)
        history.prepare = { nil }
        history.openInPreview = { _, done in done(nil) }
        let search = history.view.search
        func type(_ query: String) { search.stringValue = query; history.view.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification)) }
        var selectedText: NSRange? { (panel.firstResponder as? NSTextView)?.selectedRange() }
        func opensFresh() -> Bool {
            search.stringValue.isEmpty && history.view.currentTab == .all && history.visibleEntries.count == store.entries.count &&
            history.selectedEntry === store.entries[0] && selectedText == NSRange(location: 0, length: 0)
        }

        history.hotKeyPressed()
        _ = history.handleKey(key(18, .command, characters: "1"))
        type("trip")
        _ = history.handleKey(key(125))
        let trip = history.selectedEntry!
        check(history.view.currentTab == .text && trip.title == "Trip: pack a notebook", "a search in Text chooses an older match")
        _ = history.handleKey(key(31, .command, characters: "o"))
        check(!history.isVisible, "opening the match closes the window")
        copy("Harbor: ferry times")
        history.hotKeyPressed()
        check(opensFresh() && store.entries[0].title == "Harbor: ferry times",
              "reopening starts on All with an empty search, the new copy shown and chosen")

        type("trip")
        history.close()
        copy("Harbor: last ferry")
        history.hotKeyPressed()
        check(opensFresh() && store.entries[0].title == "Harbor: last ferry", "a search left when the window closed is gone at the next opening")

        type("ferry")
        _ = history.handleKey(key(125))
        _ = history.handleKey(key(8, .command, characters: "c"))
        store.cancelStaging()
        history.hotKeyPressed()
        check(opensFresh(), "after ⌘C the window still opens fresh")
        _ = history.handleKey(key(3, .command, characters: "f"))
        check(selectedText == NSRange(location: 0, length: 0), "⌘F on an empty search selects nothing")
        type("ferry")
        _ = history.handleKey(key(3, .command, characters: "f"))
        check(selectedText == NSRange(location: 0, length: 5), "⌘F still selects a typed search, so typing replaces it")
        history.close()
    }
}

extension HistoryTests {
    static func deletionChecks() {
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        for text in ["Alder", "Birch", "Cedar", "Dogwood", "Elm", "Fir"] {
            board.clearContents(); board.setString(text, forType: .string); _ = store.saveNow(); store.cancelStaging()
        }
        let magnet = ClipboardMagnetController(panel: HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), commandClickEnabled: false)
        let drawerPanel = HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        let drawer = ClipboardDrawerController(store: store, magnetController: magnet, panel: drawerPanel, defaults: nil)
        defer { drawer.stop() }
        var asked = 0, questions: [String] = []
        drawer.confirmDeletion = { question, _ in asked += 1; questions.append(question); return true }
        drawer.show(on: NSScreen.main!)
        let cards = drawer.browser.canvas
        drawerPanel.makeFirstResponder(cards)
        let doomed = store.entries[2], next = store.entries[3]
        cards.choose(doomed.id)
        cards.keyDown(with: key(51, .command))
        check(asked == 1 && !store.entries.contains { $0 === doomed }, "the drawer asks once, then deletes the chosen card")
        check(cards.selected?.entry === next, "the drawer chooses the card that moved into the deleted one's place (\(cards.selected?.entry.title ?? "none"))")
        let last = store.entries.last!
        cards.choose(last.id)
        cards.keyDown(with: key(51, .command))
        check(cards.selected?.entry === store.entries.last, "after the last card, the one now last is chosen")
        drawer.hide(animated: false)

        let panel = HistoryTestPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 470), styleMask: [], backing: .buffered, defer: true)
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: drawer.previewService, panel: panel)
        history.prepare = { nil }
        history.hotKeyPressed()
        let rows = history.view.canvas
        let gone = store.entries[1], after = store.entries[2]
        rows.choose(gone.id)
        _ = history.handleKey(key(51, .command)); _ = history.handleKey(key(51, .command))
        check(!store.entries.contains { $0 === gone } && rows.selected?.entry === after, "the window chooses the row that moved into the deleted one's place")
        _ = history.handleKey(key(51, .command))
        let armedRow = rows.selected!, armed = armedRow.accessibilityLabel() ?? ""
        check(questions.first == "Delete permanently?" && armed == "\(armedRow.entry.title). Delete permanently? Command-Delete again deletes",
              "the drawer and the window ask the same about one item, and VoiceOver hears which item and the keys in words (\(questions.first ?? "none") / \(armed))")
        _ = history.handleKey(key(53))
        check(armedRow.accessibilityLabel() == "\(armedRow.entry.title), copied \(armedRow.entry.fullDateTimeStamp)", "Esc gives the row its own label back")
        let total = store.entries.count
        history.close()
        drawer.show(on: NSScreen.main!)
        drawer.confirmDeletion = { question, _ in questions.append(question); return false }
        drawer.confirmClear()
        check(questions.last == "Delete all \(total) clipboard items?" && store.entries.count == total,
              "the menu's Clear History asks about everything with its count, keeping everything when told to")
        drawer.hide(animated: false)
        unsavedDeletionChecks()
    }

    static func armedRowChecks() {
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        for text in ["Alder", "Birch", "Cedar", "Dogwood"] {
            board.clearContents(); board.setString(text, forType: .string); _ = store.saveNow(); store.cancelStaging()
        }
        let panel = HistoryTestPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 470), styleMask: [], backing: .buffered, defer: true)
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: ClipboardPreviewService(), panel: panel)
        history.prepare = { nil }
        let rows = history.view.canvas
        var pointer = NSPoint(x: 10, y: 10)
        rows.pointer = { pointer }
        func hover(_ index: Int) { pointer.x += 5; rows.tiles[index].onHover?() }
        func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) { _ = history.handleKey(key(code, modifiers)) }
        func tab(_ tab: ClipboardBrowserTab) {
            history.view.tabs.selectedSegment = tab.rawValue
            history.view.tabs.sendAction(history.view.tabs.action!, to: history.view.tabs.target)
        }
        func waiting() -> Bool { rows.tiles.contains(where: \.isArmed) }
        history.hotKeyPressed()
        let asked = rows.tiles[1].entry, other = rows.tiles[2].entry
        rows.choose(asked.id)
        press(51, .command)
        check(rows.armedID == asked.id && rows.tiles[1].isArmed && waiting(), "the first ⌘⌫ asks about the chosen row")
        hover(2)
        check(rows.selected?.entry === other && rows.armedID == nil && !rows.tiles[1].isArmed && !waiting(),
              "the pointer choosing another row lets go of the question")
        hover(1)
        check(rows.armedID == nil && !rows.tiles[1].isArmed && !waiting(), "and coming back finds nothing waiting")
        press(51, .command)
        check(store.entries.contains { $0 === asked } && rows.armedID == asked.id && waiting(), "so ⌘⌫ there asks again, deleting nothing")
        press(125)
        check(rows.selected?.entry === other && rows.armedID == nil && !waiting(), "an arrow choosing another row lets go of it too")
        press(126); press(51, .command)
        check(store.entries.contains { $0 === asked } && rows.armedID == asked.id, "and back with an arrow, ⌘⌫ asks again")
        tab(.images)
        check(rows.tiles.isEmpty && rows.armedID == nil && !waiting(), "a tab that hides the row lets go of it")
        tab(.all)
        check(rows.armedID == nil && !rows.tiles.contains { $0.isArmed } && !waiting(), "and showing it again finds nothing waiting")
        rows.choose(asked.id)
        press(51, .command); press(51, .command)
        check(!store.entries.contains { $0 === asked } && rows.armedID == nil && !waiting(), "two ⌘⌫ on the same row delete it")
        history.close()

        let magnet = ClipboardMagnetController(panel: HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), commandClickEnabled: false)
        let drawerPanel = HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        let drawer = ClipboardDrawerController(store: store, magnetController: magnet, panel: drawerPanel, defaults: nil)
        defer { drawer.stop() }
        let cards = drawer.browser.canvas
        cards.pointer = { pointer }
        drawer.show(on: NSScreen.main!)
        drawerPanel.makeFirstResponder(cards)
        var asks = 0
        drawer.confirmDeletion = { _, _ in asks += 1; return false }
        let kept = cards.tiles[0].entry
        cards.choose(kept.id)
        cards.keyDown(with: key(51, .command))
        pointer.x += 5; cards.tiles[1].onHover?()
        pointer.x += 5; cards.tiles[0].onHover?()
        cards.keyDown(with: key(51, .command))
        check(asks == 2 && store.entries.contains { $0 === kept }, "the drawer asks each time; a kept card waits on nothing")
        let named = cards.tiles[0].entry, hovered = cards.tiles[1].entry
        drawer.confirmDeletion = { _, _ in pointer.x += 5; cards.tiles[1].onHover?(); return true }
        cards.keyDown(with: key(51, .command))
        check(!store.entries.contains { $0 === named } && store.entries.contains { $0 === hovered },
              "the drawer deletes the card it asked about, not one the pointer chose while it asked")
        drawer.hide(animated: false)
    }

    static func searchReportChecks() {
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        for text in ["Ash", "Xylem", "Box", "Oxeye"] {
            board.clearContents(); board.setString(text, forType: .string); _ = store.saveNow(); store.cancelStaging()
        }
        func typeLetter(_ letter: String, in window: NSWindow) {
            (window.firstResponder as? NSTextView)?.insertText(letter, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        let magnet = ClipboardMagnetController(panel: HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), commandClickEnabled: false)
        let drawerPanel = HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        let drawer = ClipboardDrawerController(store: store, magnetController: magnet, panel: drawerPanel, defaults: nil)
        defer { drawer.stop() }
        drawer.show(on: NSScreen.main!)
        let drawerList = drawer.browser.list
        var drawerChanges = 0
        let drawerShows = drawerList.onFilterChange
        drawerList.onFilterChange = { drawerChanges += 1; drawerShows($0) }
        drawerList.focusSearch(selectingAll: true)
        typeLetter("x", in: drawerPanel)
        runLoopPass()
        check(drawerChanges == 1 && drawerList.visibleEntries.count == 3, "one letter typed in the drawer's search filters its list once (\(drawerChanges))")
        drawerList.search.stringValue = ""
        drawerList.search.sendAction(drawerList.search.action, to: drawerList.search.target)
        runLoopPass()
        check(drawerChanges == 2 && drawerList.visibleEntries.count == 4, "the clear button, which sends only the action, still shows everything again")
        drawer.hide(animated: false)

        let panel = HistoryTestPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 470), styleMask: [], backing: .buffered, defer: true)
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: drawer.previewService, panel: panel)
        history.prepare = { nil }
        history.hotKeyPressed()
        let list = history.view.list
        var changes = 0
        let shows = list.onFilterChange
        list.onFilterChange = { changes += 1; shows($0) }
        typeLetter("x", in: panel)
        let matches = list.visibleEntries
        check(matches.map(\.title) == ["Oxeye", "Box", "Xylem"] && history.selectedEntry === matches[0], "a letter in the window's search chooses its newest match")
        _ = history.handleKey(key(125))
        runLoopPass()
        check(changes == 1 && history.selectedEntry === matches[1], "it filters once, so an arrow pressed just after keeps its row (\(changes) filters, \(history.selectedEntry?.title ?? "none") chosen)")
        _ = history.handleKey(key(53))
        changes = 0
        typeLetter("x", in: panel)
        runLoopPass()
        check(changes == 1 && list.visibleEntries.count == 3, "after Esc empties the search, the same letter typed again filters again, once")
        _ = history.handleKey(key(18, .command, characters: "1"))
        check(list.tab == .text && list.search.stringValue.isEmpty && list.search.currentEditor()?.string == "", "switching tabs clears the live field editor")
        typeLetter("zz", in: panel)
        list.tabs.sendAction(list.tabs.action, to: list.tabs.target)
        check(list.search.stringValue == "zz" && history.view.emptyText == "No matches for “zz”", "reselecting the active tab keeps its search")
        list.tabs.selectedSegment = ClipboardBrowserTab.all.rawValue
        list.tabs.sendAction(list.tabs.action, to: list.tabs.target)
        typeLetter("zz", in: panel)
        check(list.search.stringValue == "zz" && list.countLine.count.accessibilityLabel()?.contains("“zz”") == true,
              "typing after a tab click starts a new query and exposes it to VoiceOver")
        drawerList.search.stringValue = "zz"
        drawerList.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        check(!drawerList.countLine.queryNote.isHidden && drawerList.countLine.queryNote.stringValue.contains("“zz”"), "the drawer names an active query beside its results count")
        drawerList.choose(.text)
        check(drawerList.search.stringValue.isEmpty && drawerList.countLine.queryNote.isHidden, "a drawer tab switch clears both the search and its label")
        history.close()
    }

    static func paletteQuickLookChecks() {
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ClipEdge-palette-quicklook-\(UUID())")
        let materializer = ClipboardMaterializer(root: root)
        defer { store.stop(); board.releaseGlobally(); materializer.removeAll() }
        ClipboardDemo.seed(store, board: board)
        let originalOrder = store.entries.map(\.id)
        let originalChange = board.changeCount
        let originalText = board.string(forType: .string)
        var stagingChanges = 0, fallbackCalls = 0
        store.onStagingChange = { _ in stagingChanges += 1 }
        let panel = HistoryTestPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 470), styleMask: [], backing: .buffered, defer: true)
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
            previewService: ClipboardPreviewService(materializer: materializer), panel: panel)
        history.prepare = { nil }
        defer { history.close() }
        func preview() { history.quickLook(or: { fallbackCalls += 1 }) }
        func press(_ code: UInt16) { _ = history.handleKey(key(code)) }
        func query(_ text: String) {
            history.view.search.stringValue = text
            history.view.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        }
        history.show()
        let newest = store.entries[0]
        check(newest.kind != .image && history.selectedEntry === newest, "Quick Look fixture starts on newest text above several images")
        preview()
        check(history.quickLookPreview.entryID == newest.id && fallbackCalls == 0, "visible Palette previews its selected newest text without fallback")
        check(panel.delegate === history.quickLookPreview, "the Palette offers a responder to control the native preview")
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: panel)
        check(history.isVisible && history.quickLookPreview.entryID == newest.id, "a pending keyboard transfer keeps both windows alive")
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        check(history.isVisible && history.quickLookPreview.entryID == newest.id, "focus returning to the Palette cancels dismissal")
        preview()
        check(history.quickLookPreview.entryID == nil && history.isVisible, "repeating Quick Look closes its panel and keeps Palette open")
        preview()
        check(history.quickLookPreview.entryID == newest.id, "a third Quick Look press reopens the same selection")
        press(53)
        check(history.quickLookPreview.entryID == nil && history.isVisible, "Esc closes Quick Look before Palette")
        history.view.list.choose(.images)
        let images = history.view.list.visibleEntries
        check(images.count == 3 && images.allSatisfy { $0.kind == .image }, "Images fixture has three pictures and excludes newer text")
        history.view.canvas.choose(images[1].id)
        preview()
        check(history.quickLookPreview.entryID == images[1].id, "Quick Look starts on the selected image rather than the clipboard's newest text")
        preview()
        check(history.quickLookPreview.entryID == nil && history.selectedEntry === images[1], "a repeated press on Images dismisses without advancing")
        preview()
        check(history.quickLookPreview.entryID == images[1].id, "reopening on Images never cycles into text")
        history.quickLookShortcut = { ClipboardShortcut(keyCode: 49, modifiers: [.option])! }
        check(!history.handleKey(key(49, [.option], characters: " ")) && history.quickLookPreview.entryID == images[1].id,
              "a remapped shortcut reaches the hot key once without an early dismissal")
        history.quickLookShortcut = { .defaultQuickLook }
        let previewPanel = history.quickLookPreview.panel
        check(previewPanel is QLPreviewPanel && previewPanel.becomesKeyOnlyIfNeeded && !previewPanel.isVisible,
              "the preview is Apple's shared Quick Look panel, takes the keyboard only for its own controls and stays off screen in tests")
        check(history.isVisible, "the Palette stays open beside Apple's panel")
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: previewPanel)
        check(history.quickLookPreview.entryID == nil, "closing the panel with its own button ends the preview")
        preview()
        check(history.quickLookPreview.entryID == images[1].id, "Quick Look reopens after its panel was closed by hand")
        press(125)
        check(history.quickLookPreview.entryID == images[2].id && history.selectedEntry === images[2], "Down advances both Quick Look and Palette within Images")
        press(126)
        check(history.quickLookPreview.entryID == images[1].id, "Up returns to the preceding visible image")
        press(124)
        check(history.quickLookPreview.entryID == images[2].id, "Right advances within Images")
        press(123)
        check(history.quickLookPreview.entryID == images[1].id, "Left returns within Images")
        images[0].searchIndex = .ready("FixtureJade")
        query("FixtureJade")
        check(history.view.list.visibleEntries.map(\.id) == [images[0].id], "image search isolates one fixture image")
        check(history.quickLookPreview.entryID == images[0].id, "filtering replaces a hidden preview with the visible match")
        for arrow: UInt16 in [123, 124, 125, 126] {
            press(arrow)
            check(history.quickLookPreview.entryID == images[0].id && history.selectedEntry === images[0], "arrow \(arrow) stays inside the single search match")
        }
        query("no-such-fixture-image")
        check(history.view.list.visibleEntries.isEmpty && history.quickLookPreview.entryID == nil, "empty search results close Quick Look")
        preview()
        check(history.quickLookPreview.entryID == nil && fallbackCalls == 0, "Quick Look on empty visible results does not fall back to hidden history")
        history.close()
        preview()
        check(fallbackCalls == 1 && history.quickLookPreview.entryID == nil, "hidden Palette delegates Quick Look exactly once")
        check(board.changeCount == originalChange && board.string(forType: .string) == originalText,
              "Quick Look browsing leaves the named clipboard unchanged")
        check(store.entries.map(\.id) == originalOrder && store.stagedEntryID == nil && stagingChanges == 0,
              "Quick Look browsing never promotes, picks up or stages an entry")

    }

    static func positionChecks() {
        let suite = "ClipEdgeTests.historyPosition.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        let screen = NSScreen.main!
        let service = ClipboardPreviewService()
        func window() -> (HistoryTestPanel, ClipboardHistoryController) {
            let panel = HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
            let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                previewService: service, panel: panel, positionDefaults: defaults)
            history.prepare = { nil }
            history.show()
            history.view.layoutSubtreeIfNeeded()
            return (panel, history)
        }
        let (panel, history) = window()
        let view = history.view
        let search = view.convert(NSPoint(x: view.search.frame.midX, y: view.search.frame.midY), to: nil)
        let chrome = view.convert(NSPoint(x: 5, y: 8), to: nil)
        check(view.hitTest(chrome) === view.dragArea && view.hitTest(search) !== view.dragArea, "only exposed header chrome starts a drag")
        check(ClipboardHistoryPlacement.saved(in: defaults) == nil, "ordinary openings do not pin the window to a display")
        let target = NSPoint(x: screen.visibleFrame.minX + 16, y: screen.visibleFrame.minY + 16)
        view.dragArea.willDrag?()
        panel.setFrameOrigin(target)
        NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: panel)
        history.close()
        check(ClipboardHistoryPlacement.saved(in: defaults) != nil, "a moved window writes its position")
        history.show()
        check(history.frame.origin == target, "reopening restores the last dragged position")
        history.close()
        let (_, next) = window()
        check(next.frame.origin == target, "another controller restores the saved position")
        next.close()
        let visible = NSRect(x: -1280, y: 100, width: 1280, height: 740)
        let smaller = NSRect(x: 0, y: 0, width: 830, height: 510)
        let edge = ClipboardHistoryPlacement(frame: NSRect(x: 9999, y: -9999, width: 800, height: 470), visible: visible, display: "disconnected")
        check(edge.origin(for: NSSize(width: 800, height: 470), in: smaller) == NSPoint(x: 22, y: 8),
              "after a resolution change the saved position stays within the visible frame")
        edge.save(in: defaults)
        let (_, recovered) = window()
        check(recovered.frame == ClipboardHistoryController.frame(in: screen.visibleFrame, scale: ClipboardSizes.standard.textScale),
              "a disconnected display falls back to centered on the current screen, at the default text size (\(recovered.frame))")
        recovered.close()
    }

    static func unsavedDeletionChecks() {
        let blocker = FileManager.default.temporaryDirectory.appendingPathComponent("ClipEdge-unsaveable-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: blocker.path, contents: Data())
        defer { try? FileManager.default.removeItem(at: blocker) }
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: blocker.appendingPathComponent("history.plist"))
        defer { store.stop(); board.releaseGlobally() }
        for text in ["Ash", "Beech", "Chestnut", "Date"] {
            board.clearContents(); board.setString(text, forType: .string); _ = store.saveNow(); store.cancelStaging()
        }
        var errors: [String] = []
        let magnet = ClipboardMagnetController(panel: HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), commandClickEnabled: false)
        let drawerPanel = HistoryTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        let drawer = ClipboardDrawerController(store: store, magnetController: magnet, panel: drawerPanel, defaults: nil)
        defer { drawer.stop() }
        drawer.confirmDeletion = { _, _ in true }
        drawer.onError = { errors.append($0.localizedDescription) }
        drawer.show(on: NSScreen.main!)
        drawerPanel.makeFirstResponder(drawer.browser.canvas)
        drawer.browser.canvas.keyDown(with: key(51, .command))
        check(errors == [ClipEdgeError.cannotDelete.localizedDescription], "the drawer says a deletion could not be saved (\(errors))")
        drawer.hide(animated: false)

        let panel = HistoryTestPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 470), styleMask: [], backing: .buffered, defer: true)
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: drawer.previewService, panel: panel)
        history.prepare = { nil }
        history.onError = { errors.append($0.localizedDescription) }
        history.hotKeyPressed()
        _ = history.handleKey(key(51, .command)); _ = history.handleKey(key(51, .command))
        check(errors.count == 2 && errors[1] == errors[0], "and so does the window, with the same words, not only a beep (\(errors))")
        for text in ["Elder", "Fig"] { board.clearContents(); board.setString(text, forType: .string); _ = store.saveNow(); store.cancelStaging() }
        drawer.confirmClear()
        check(errors.count == 3 && Set(errors).count == 1 && store.entries.isEmpty, "the menu's Clear History says so too when it cannot be saved (\(errors.count))")
        history.close()
    }

    static func searchUndoChecks() {
        let marker = "CLIPEDGE_TEST_PREVIEW_ROOT", previous = ProcessInfo.processInfo.environment[marker]
        let root = ClipboardMaterializer.defaultRoot.deletingLastPathComponent().appendingPathComponent("ClipEdge-search-undo-\(UUID().uuidString)")
        setenv(marker, root.path, 1)
        defer {
            if let previous { setenv(marker, previous, 1) } else { unsetenv(marker) }
            try? FileManager.default.removeItem(at: root)
        }
        runLoopPass()
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        for text in ["Forest walk", "Ocean swim"] { board.clearContents(); board.setString(text, forType: .string); _ = store.saveNow(); store.cancelStaging() }
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: ClipboardPreviewService(materializer: ClipboardMaterializer(root: root.appendingPathComponent("previews"))))
        history.prepare = { nil }
        guard let panel = history.view.window else { fatalError("FAIL: the window holds its view") }
        history.hotKeyPressed()
        (panel.firstResponder as? NSTextView)?.insertText("walk", replacementRange: NSRange(location: NSNotFound, length: 0))
        runLoopPass()
        check(history.view.search.stringValue == "walk" && panel.undoManager?.canUndo == true, "typing in the search can be undone while the window is open")
        _ = history.handleKey(key(48))
        check(history.isSending, "Tab moves the keyboard to Send to, leaving the typing behind")
        history.close()
        history.hotKeyPressed()
        check(history.view.search.stringValue.isEmpty && panel.undoManager?.canUndo == false, "reopening leaves no undo that would bring back an old search")
        check(panel.performKeyEquivalent(with: key(6, .command, characters: "z")) && history.view.search.stringValue.isEmpty, "⌘Z then leaves the empty search as it is")
        (panel.firstResponder as? NSTextView)?.insertText("swim", replacementRange: NSRange(location: NSNotFound, length: 0))
        runLoopPass()
        check(history.view.search.stringValue == "swim" && panel.undoManager?.canUndo == true, "typing again can be undone")
        let cardText = history.view.card.subviews.compactMap { $0 as? NSTextField }.first { $0.isSelectable && !$0.isHidden }!
        panel.makeFirstResponder(cardText)
        _ = history.handleKey(key(53))
        check(history.isVisible && history.view.search.stringValue.isEmpty && panel.undoManager?.canUndo == false,
              "Esc empties the search and leaves no undo that would bring its typing back (undo left: \(panel.undoManager?.canUndo == true))")
        history.close()
    }

    static func runLoopPass() {
        RunLoop.current.add(Timer(timeInterval: 0.01, repeats: false) { _ in }, forMode: .default)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
}

private final class HistoryTestPanel: NSPanel {
    private var fixtureVisible = false
    override var isVisible: Bool { fixtureVisible }
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override func orderFrontRegardless() { fixtureVisible = true }
    override func makeKeyAndOrderFront(_ sender: Any?) { fixtureVisible = true }
    override func orderOut(_ sender: Any?) { fixtureVisible = false }
    override func makeKey() {}
    override func resignKey() {}
}
