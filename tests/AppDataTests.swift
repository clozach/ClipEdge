import AppKit
import PDFKit

@main enum AppDataTests {
    private static var assertions = 0
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    private typealias Values = ClipboardWebCopies.Values
    private static func entry(_ values: Values) -> ClipboardEntry {
        let summary = ClipboardSummary.make(from: [ClipboardPayload(values: values)])
        return ClipboardEntry(fingerprint: UUID().uuidString, capturedAt: Date(), payloads: [ClipboardPayload(values: values)],
                              title: summary.title, detail: summary.detail, kind: summary.kind, thumbnail: summary.thumbnail)
    }
    private static func appData(_ entry: ClipboardEntry) -> ClipboardAppData? {
        if case .appData(let data) = entry.kind { return data }; return nil
    }
    private static func type(_ name: String) -> NSPasteboard.PasteboardType { NSPasteboard.PasteboardType(name) }
    private static func key(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], _ characters: String = "") -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }
    private static let bmp: Data = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 48, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.representation(using: .bmp, properties: [:])!
    }()
    private static let only = ClipboardWebCopies.appDataOnly
    private static let pictured = ClipboardWebCopies.appDataWithPicture
    private static let iWork = ClipboardWebCopies.iWorkWithPicture
    private static func pdfChecks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let values = try ClipboardWebCopies.finderPDF(in: folder)
        let book = PDFDocument()
        for i in 0..<100 { book.insert(PDFPage(), at: i) }
        let grid = ClipboardPDFGrid(book)
        grid.frame = NSRect(x: 0, y: 0, width: 326, height: 230)
        grid.layoutSubtreeIfNeeded()
        check(grid.thumbnails.count == 6, "only two rows of a long PDF are loaded at first")
        grid.select(99, highlight: nil)
        check(grid.thumbnails[99]?.state == .on && grid.thumbnails[0] == nil, "navigation scrolls to the partial last row")
        grid.frame.size = NSSize(width: 282, height: 171)
        grid.layoutSubtreeIfNeeded()
        check(grid.thumbnails[99]?.state == .on && grid.thumbnails.count <= 9, "resizing keeps the current thumbnail in view")
        grid.select(0, highlight: nil)
        check(grid.thumbnails[0]?.state == .on && grid.thumbnails[99] == nil, "going back reveals the first page")
        let file = entry(values)
        let card = ClipboardHistoryCard(frame: NSRect(x: 0, y: 0, width: 468, height: 344))
        card.show(file)
        card.layoutSubtreeIfNeeded()
        check(card.subviews.contains { $0.subviews.contains { $0 is NSSearchField } }, "Finder PDF opens in the Palette card")
        let reader = card.reader!
        let controls = reader.subviews.map(\.frame)
        check(!reader.grid.isHidden && reader.pdf.isHidden && reader.toggleView.name == "Enlarge", "new PDFs open as a contact sheet")
        check(reader.grid.thumbnails.count == 3 && reader.grid.thumbnails[0]?.state == .on, "first thumbnail is selected")
        reader.grid.thumbnails[2]?.performClick(nil)
        check(reader.grid.isHidden && !reader.pdf.isHidden && reader.toggleView.name == "Grid" &&
              reader.page.stringValue == "Page 3 of 3", "clicking a thumbnail reads that page")
        card.show(file)
        check(reader.grid.isHidden && reader === card.reader, "refresh retains enlarged mode")
        reader.toggleView.performClick(nil)
        check(!reader.grid.isHidden && reader.grid.thumbnails[2]?.state == .on, "Grid retains the selection")
        reader.previousPage.performClick(nil)
        reader.previousPage.performClick(nil)
        check(reader.subviews.map(\.frame) == controls, "switching modes keeps controls fixed")
        check(reader.page.stringValue == "Page 1 of 3" && !reader.previousPage.isEnabled, "first page stops at the beginning")
        reader.nextPage.performClick(nil)
        card.show(file)
        check(reader === card.reader && reader.page.stringValue == "Page 2 of 3", "metadata refresh keeps the page")
        reader.nextPage.performClick(nil)
        check(!reader.nextPage.isEnabled && reader.previousPage.isEnabled, "last page stops at the end")
        reader.previousPage.performClick(nil)
        check(reader.pdf.currentPage?.string?.contains("Tide pools") == true, "the previous sheet renders")
        func query(_ text: String) { reader.search.stringValue = text; reader.find() }
        func waitForCount(_ expected: String) {
            let deadline = Date().addingTimeInterval(3)
            while reader.count.stringValue != expected && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
            check(reader.count.stringValue == expected, "expected \(expected), got \(reader.count.stringValue)")
        }
        query("h"); query("ha"); query("HARBOR")
        waitForCount("1 / 2")
        check(reader.page.stringValue == "Page 1 of 3" && reader.pdf.highlight?.string == "Harbor", "latest query wins across pages")
        check(reader.grid.matchingPages == [0, 2] && !reader.grid.isHidden, "search marks matching sheets without changing mode")
        reader.toggleView.performClick(nil)
        check(reader.pdf.highlight?.string == "Harbor" && reader.grid.isHidden, "enlarging retains the active result")
        reader.previousHit.performClick(nil)
        reader.toggleView.performClick(nil)
        check(reader.grid.thumbnails[2]?.state == .on, "Grid follows the last search result")
        check(reader.page.stringValue == "Page 3 of 3" && reader.count.stringValue == "2 / 2", "previous wraps to last match")
        reader.nextHit.performClick(nil)
        check(reader.page.stringValue == "Page 1 of 3", "next wraps to first match")
        reader.nextPage.performClick(nil)
        check(reader.pdf.highlight == nil && reader.count.stringValue == "– / 2", "a nonmatching page has no active result")
        reader.nextHit.performClick(nil)
        check(reader.page.stringValue == "Page 3 of 3" && reader.pdf.highlight?.string == "Harbor", "find resumes from the chosen page")
        query("zzzzz")
        waitForCount("No results")
        check(!reader.nextHit.isEnabled && reader.pdf.highlight == nil, "no stale result after a miss")
        query("tide"); query("")
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        check(reader.count.stringValue.isEmpty && reader.pdf.highlight == nil, "clearing cancels an in-flight query")
        reader.layoutSubtreeIfNeeded()
        check(controls == reader.subviews.map(\.frame), "controls stay in place")
        card.frame.size = NSSize(width: 310, height: 220)
        card.layoutSubtreeIfNeeded()
        check(reader.search.frame.width >= 122 && reader.pdf.frame.height > 0 && !reader.search.frame.intersects(reader.nextPage.frame), "narrow layout fits")
        card.show(entry(values + values))
        check(card.reader == nil, "multiple files retain their normal card")
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        board.clearContents()
        board.writeObjects([ClipboardWebCopies.item(values)])
        _ = store.saveNow()
        let stamp = board.changeCount
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
            previewService: ClipboardPreviewService(materializer: ClipboardMaterializer(root: folder.appendingPathComponent("preview"))))
        history.prepare = { nil }
        history.show()
        guard let live = history.view.card.reader else { fatalError("PDF card missing, saved \(store.entries.count), selected \(String(describing: history.selectedEntry?.kind))") }
        check(history.handleKey(key(121)) && live.page.stringValue == "Page 2 of 3", "Page Down stays in this PDF")
        check(history.handleKey(key(14, [.command, .shift], "E")) && live.grid.isHidden, "keyboard enlarges the selected sheet")
        check(history.handleKey(key(53)) && !live.grid.isHidden && history.isVisible && live.grid.thumbnails[1]?.state == .on,
              "Escape returns to the grid without dismissing history")
        check(history.handleKey(key(116)) && live.page.stringValue == "Page 1 of 3", "Page Up goes back")
        check(history.handleKey(key(3, [.command, .shift], "F")) && live.editing, "focus Find in PDF")
        check(!history.handleKey(key(51)) && !history.handleKey(key(125)), "editing keys bypass history")
        check(history.handleKey(key(36)) && history.isVisible && board.changeCount == stamp, "Return never pastes while finding")
        check(history.handleKey(key(3, .command, "f")) && !live.editing && history.view.search.currentEditor() != nil, "return to history search")
        history.close()
        check(history.view.card.reader == nil, "closing releases the document")
        try Data("broken".utf8).write(to: file.fileURLs[0])
        card.show(file)
        check(card.reader == nil && card.bodyText == file.title, "invalid PDF falls back to the file name")
        card.show(nil)
        try FileManager.default.removeItem(at: file.fileURLs[0])
        card.show(file)
        check(card.reader == nil, "missing file keeps its card")
    }

    static func main() throws {
        _ = NSApplication.shared
        try pdfChecks()
        tableChecks()
        namingChecks()
        recognitionChecks()
        tabChecks()
        windowChecks()
        drawerChecks()
        try surfaceChecks()
        storeChecks()
        timingChecks()
        print("PASS: \(assertions) app-data and Colors-tab assertions; made-up copies, named boards")
    }

    private static func tableChecks() {
        typealias Role = ClipboardAppData.Role
        for known in ["public.utf8-plain-text", "public.utf16-external-plain-text", "public.rtf", "com.apple.flat-rtfd", "public.html", "com.apple.webarchive",
                      "public.png", "public.tiff", "public.jpeg", "com.compuserve.gif", "com.adobe.pdf", "public.heic", "com.microsoft.bmp", "public.file-url",
                      "public.url", "public.vcard", "com.apple.finder.node", "com.apple.icns", "CorePasteboardFlavorType 0x6675726C", "NSFilenamesPboardType",
                      "net.daringfireball.markdown", "com.apple.property-list", "com.apple.ical.ics"] {
            check(ClipboardAppData.role(of: known) == .known, "\(known) is a format ClipEdge reads")
        }
        for bookkeeping in ["org.chromium.source-url", "org.chromium.internal.source-rfh-token", "org.chromium.web-custom-data", "org.nspasteboard.source",
                            "org.mozilla.custom-clipdata", "org.mozilla.file-urls",
                            "org.nspasteboard.TransientType", "com.apple.WebKit.custom-pasteboard-data", "com.apple.linkpresentation.metadata",
                            "com.apple.pasteboard.promised-file-url", "com.apple.pasteboard.promised-file-content-type", "com.apple.NSFilePromiseItemMetaData",
                            "NeXT smart paste pasteboard type", "dyn.ah62d4rv4gu8yc6durvwwaznwmuuha2pxsvw0e55bsmwca7d3sbwu"] {
            check(ClipboardAppData.role(of: bookkeeping) == .bookkeeping, "\(bookkeeping) is a pasteboard's bookkeeping")
        }
        for app in ["com.apple.iWork.pasteboard", "com.apple.iWork.TSPNativeData", "com.apple.notes.richtext", "com.bohemiancoding.sketch.clipboard",
                    "com.adobe.photoshop", "com.figma.layers", "com.clipedge.fixture.sketchlike", "com.tinycast.internal", "com.microsoft.Art--GVML-ClipFormat", "Opaque",
                    "com.apple.iwork.keynote.key", "com.microsoft.word.doc"] {
            check(ClipboardAppData.role(of: app) == .app, "\(app) is an app's own format")
        }
        check(ClipboardAppData(types: ["public.utf8-plain-text", "public.html", "org.chromium.source-url"]) == nil, "known and bookkeeping formats alone are not app data")
        check(ClipboardAppData(types: ["public.utf8-plain-text", "public.html", "org.mozilla.custom-clipdata"]) == nil, "text copied in Firefox, with its note of the page's custom types, is not app data")
        check(ClipboardAppData(types: ["public.utf8-plain-text", "net.daringfireball.markdown"]) == nil, "a declared text or document format beside text is not app data")
        check(ClipboardAppData(types: ["com.apple.photos.pasteboard", "com.apple.NSFilePromiseItemMetaData"])?.name == "Photos", "a file promise's note never names a copy; the app's own format does")
        check(ClipboardAppData(types: ["com.apple.WebKit.custom-pasteboard-data", "com.apple.linkpresentation.metadata"]) == nil, "bookkeeping alone is not app data")
        check(ClipboardAppData(types: []) == nil, "no formats, no app data")
        let notes = ClipboardAppData(types: ["com.apple.notes.richtext", "org.nspasteboard.source", "public.rtf", "public.utf8-plain-text"])
        check(notes?.name == "Notes" && notes?.formats == ["com.apple.notes.richtext", "public.rtf", "public.utf8-plain-text"],
              "app data lists every format but the bookkeeping, in the item's order (\(notes?.formats ?? []))")
        check(notes?.title == "Notes data" && notes?.formatsFact == "3 formats" && notes?.facts == ["Notes data", "3 formats"], "its title names the app; its facts count the formats")
        check(ClipboardAppData(types: ["com.clipedge.fixture.sketchlike"])?.formatsFact == "1 format", "one format reads in the singular")
        check(ClipboardAppData.explanation == "Pastes back into the app it came from, exactly as copied.", "the explanation as written")
    }

    private static func namingChecks() {
        let names: [(String, String)] = [
            ("com.apple.iWork.pasteboard", "iWork"), ("com.apple.iWork.TSPNativeData", "iWork"), ("com.apple.notes.richtext", "Notes"),
            ("com.bohemiancoding.sketch.clipboard", "Sketch"), ("com.adobe.photoshop", "Photoshop"), ("com.figma.layers", "Layers"), ("com.figma.clipboard", "Figma"),
            ("com.clipedge.fixture.sketchlike", "Fixture"), ("com.apple.cocoa.pasteboard.color", "Cocoa"),
            ("com.microsoft.Art--GVML-ClipFormat", "Microsoft"), ("com.tinycast.internal", "Tinycast"), ("org.clipedge.fixture-opaque", "Clipedge"),
            ("com.example.pasteboard", "Example"), ("com.example.123", "Example"),
            ("Opaque", "App"), ("com.---.9x", "App"), ("com.9lives", "App")
        ]
        for (type, name) in names { check(ClipboardAppData.name(forType: type) == name, "\(type) is named \(name) (got \(ClipboardAppData.name(forType: type)))") }
        check(ClipboardAppData(types: ["com.apple.notes.richtext", "com.apple.iWork.pasteboard"])?.name == "Notes", "several app formats: the first names the copy")
    }

    private static func recognitionChecks() {
        let alone = entry(only)
        guard let data = appData(alone) else { fatalError("FAIL: an app's own format alone is app data") }
        check(alone.title == "Fixture data" && alone.detail == "1 format" && data.formats == ["com.clipedge.fixture.sketchlike"], "titled by its app, counted by its formats (\(alone.title) · \(alone.detail))")
        check(alone.appData == data && alone.metadata.facts == ["1 format"] && alone.edgeText == "1 format", "the entry carries the same app data; its facts count the formats")
        check(alone.thumbnail == nil && alone.kind.iconName == "shippingbox" && NSImage(systemSymbolName: alone.kind.iconName, accessibilityDescription: nil) != nil,
              "app data without a picture shows a box symbol, available on this macOS")
        check(alone.readableText == nil && alone.swatchColor == nil && !alone.isImage, "it has no text to show and no picture")
        check(alone.plainTextForPaste == "Fixture data\ncom.clipedge.fixture.sketchlike", "a plain-text paste gives its name and formats, never a beep")
        check(alone.matches("Fixture data") && alone.matches("app data") && alone.matches("sketchlike"), "search finds it by name, 'app data' and format")

        let picture = entry(pictured)
        check(picture.kind == .image && picture.thumbnail != nil && picture.title == "Image" && picture.isImage, "app data with a PNG is a picture, thumbnail and all")
        check(picture.appData?.name == "Fixture" && picture.appData?.formats == ["com.clipedge.fixture.sketchlike", "public.png"], "and still carries its app data")
        check(picture.metadata.facts == ["96 × 64", ByteCountFormatter.string(fromByteCount: Int64(ClipboardWebCopies.picture.png.count), countStyle: .file), "PNG", "Fixture data", "2 formats"],
              "its facts: the picture's, then the app's name and format count (\(picture.metadata.facts))")
        check(picture.plainTextForPaste == picture.metadata.line && picture.plainTextForPaste.contains("Fixture data · 2 formats"), "⌃⌘V pastes its facts, as a picture's")
        check(picture.matches("Fixture") && picture.matches("sketchlike"), "search finds a picture by its app data")
        let keynote = entry(iWork)
        check(keynote.kind == .image && keynote.appData?.name == "iWork" && keynote.metadata.facts.suffix(3) == ["TIFF", "iWork data", "2 formats"],
              "an iWork-style copy with a TIFF is that picture, named iWork (\(keynote.metadata.facts))")

        let bookkeeping = entry(ClipboardWebCopies.bookkeepingOnly)
        check(bookkeeping.kind == .other && bookkeeping.appData == nil && bookkeeping.title == "Clipboard item", "a browser's and the pasteboard's notes alone are an unknown item, never app data")
        check(bookkeeping.metadata.facts.isEmpty && bookkeeping.metadata.site == "example.com" && bookkeeping.plainTextForPaste.isEmpty, "it keeps only the site it came from, and pastes nothing")
        check(entry([(.html, Data("<span style=\"color:red\"></span>".utf8))]).kind == .other, "HTML that strips to nothing stays an unknown item")
        let blankWithApp = entry([(.html, Data("<span></span>".utf8)), (ClipboardWebCopies.sketchLike, Data([1]))])
        check(appData(blankWithApp) != nil, "HTML that strips to nothing beside an app's format is that app's data")

        let bitmap = entry([(type("com.microsoft.bmp"), bmp)])
        check(bitmap.kind == .image && bitmap.thumbnail != nil && bitmap.metadata.facts == ["48 × 32", ByteCountFormatter.string(fromByteCount: Int64(bmp.count), countStyle: .file), "BMP"] && bitmap.appData == nil,
              "a BMP is a picture with its own facts, not an unknown item (\(bitmap.metadata.facts))")
        check(entry([(type("com.clipedge.fixture.notapicture"), bmp)]).kind != .image, "a format that is not an image is not decoded as one")
        check(entry([(.png, Data([1, 2, 3])), (ClipboardWebCopies.sketchLike, Data([1]))]).kind != .image, "a picture that does not decode is not a picture")

        let note = entry([(.string, Data("Fixture note from an app".utf8)), (type("com.apple.notes.richtext"), Data([1]))])
        check(note.kind == .text && note.appData?.name == "Notes" && note.metadata.facts == ["5 words", "24 characters", "Notes data", "2 formats"],
              "text from an app keeps its counts and names the app after them (\(note.metadata.facts))")
        check(note.plainTextForPaste == "Fixture note from an app" && note.matches("Notes data"), "its words paste; search finds it by the app")
        let layers = entry(ClipboardWebCopies.figma())
        check(appData(layers) == nil && layers.appData == nil, "Figma layers from a browser carry only known and bookkeeping formats")
        check(entry(ClipboardWebCopies.html(ClipboardWebCopies.plainHTML)).appData == nil && entry(ClipboardWebCopies.chatReply).appData == nil, "web copies are not app data")
    }

    private static func tabChecks() {
        typealias Tab = ClipboardBrowserTab
        check(Tab.allCases.map(\.title) == ["All", "Text", "Images", "Colors"] && Tab.colors.rawValue == 3, "four tabs, Colors last")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ClipEdge-app-data-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("note.txt")
        try? Data("note".utf8).write(to: file)
        let cases: [(String, ClipboardEntry, Set<Tab>)] = [
            ("text", entry([(.string, Data("Fixture words".utf8))]), [.all, .text]),
            ("a color", entry([(.string, Data("#abc".utf8))]), [.all, .text, .colors]),
            ("a link", entry([(.string, Data("https://example.com/fixture".utf8))]), [.all, .text]),
            ("HTML-only text", entry(ClipboardWebCopies.html(ClipboardWebCopies.plainHTML)), [.all, .text]),
            ("rich text", entry(ClipboardWebCopies.rtf("Fixture rich")), [.all, .text]),
            ("a picture", entry([(.png, ClipboardWebCopies.picture.png)]), [.all, .images]),
            ("a BMP picture", entry([(type("com.microsoft.bmp"), bmp)]), [.all, .images]),
            ("a Finder item", entry([(.fileURL, Data(file.absoluteString.utf8))]), [.all]),
            ("Figma layers", entry(ClipboardWebCopies.figma()), [.all]),
            ("a Figma cut", entry(ClipboardWebCopies.figma(nodes: "")), [.all]),
            ("a Figma text layer", entry(ClipboardWebCopies.figma(text: "Fixture caption")), [.all, .text]),
            ("app data", entry(only), [.all]),
            ("app data with a picture", entry(pictured), [.all, .images]),
            ("an iWork-style picture", entry(iWork), [.all, .images]),
            ("text from an app", entry([(.string, Data("Fixture note".utf8)), (type("com.apple.notes.richtext"), Data([1]))]), [.all, .text]),
            ("text copied in Firefox", entry([(.html, Data("<p>Fixture words</p>".utf8)), (type("org.mozilla.custom-clipdata"), Data([0, 1, 2])), (.string, Data("Fixture words".utf8))]), [.all, .text]),
            ("bookkeeping only", entry(ClipboardWebCopies.bookkeepingOnly), [.all]),
            ("HTML with nothing to read", entry([(.html, Data("<span></span>".utf8))]), [.all])
        ]
        for (name, entry, tabs) in cases {
            let shown = Set(Tab.allCases.filter { $0.includes(entry) })
            check(shown == tabs, "\(name) is listed under \(tabs.map(\.title).sorted()), not \(shown.map(\.title).sorted())")
        }
        let all = cases.map { $0.1 }
        check(Tab.all.visible(all, query: "sketchlike").map(\.title) == ["Fixture data", "Image"] && Tab.all.visible(all, query: "Notes data").map(\.title) == ["Fixture note"],
              "search within All finds app data by format and by name, with or without a picture or text")
        check(Tab.images.visible(all, query: "iWork").count == 1 && Tab.text.visible(all, query: "iWork").isEmpty, "search stays within its tab")
    }

    private static func windowChecks() {
        check(ClipboardKeymap.window.action(for: key(20, .command, "3")) == .tab(.colors), "⌘3 (by key position) chooses Colors")
        check(ClipboardKeymap.window.action(for: key(29, .command, "0")) == .tab(.all) && ClipboardKeymap.window.action(for: key(18, .command, "1")) == .tab(.text), "⌘0 and ⌘1 choose theirs")
        check(ClipboardKeymap.window.action(for: key(20, [.command, .shift], "3")) == nil && ClipboardKeymap.window.action(for: key(21, .command, "4")) == nil, "⇧⌘3 and ⌘4 are not tabs")
        let view = ClipboardHistoryView(frame: NSRect(origin: .zero, size: ClipboardHistoryController.preferredSize))
        check(view.tabs.segmentCount == 4 && view.tabs.titles.map(\.plain) == ["All ⌘0", "Text ⌘1", "Images ⌘2", "Colors ⌘3"], "the window's tabs carry their keys")
        let candidate = PublishCandidate(id: "fixture", version: "2.3.1", fingerprint: String(repeating: "a", count: 64),
                                         archiveSHA256: String(repeating: "b", count: 64), changes: "Fixture", previousVersion: "2.3")
        view.publishControl.apply(PublishState.ready(candidate, PublishDifference(latestVersion: "2.3", detail: "Fixture")).presentation)
        view.layoutSubtreeIfNeeded()
        check(view.tabs.frame.maxX + 8 <= view.publishControl.frame.minX && (0..<4).allSatisfy { view.tabs.width(forSegment: $0) >= view.tabs.naturalWidth(of: $0) },
              "four labelled segments fit between the list and Publish at its widest, at the window's size, each sized to its whole label (\(view.tabs.frame.maxX) < \(view.publishControl.frame.minX))")
        let placeholder = view.search.placeholderHint.plain, room = (view.search.cell as! NSSearchFieldCell).searchTextRect(forBounds: view.search.bounds).width
        check(placeholder == "Search clipboard and image text" && view.search.shortcutTips.map(\.key.shown) == ["⌘F"]
              && (view.search.placeholderAttributedString?.size().width ?? .infinity) <= room,
              "the window's search shows its words whole at the window's size, its key ⌘F as a tip (\(room) points)")

        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        func copy(_ values: Values) { board.clearContents(); board.writeObjects([ClipboardWebCopies.item(values)]); _ = store.saveNow() }
        copy([(.string, Data("Fixture words".utf8))]); copy([(.png, ClipboardWebCopies.picture.png)]); copy(only); copy(ClipboardWebCopies.figma()); copy(pictured)
        store.cancelStaging()
        let panel = WindowTestPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 470), styleMask: [], backing: .buffered, defer: true)
        let materializer = ClipboardMaterializer(root: ClipboardMaterializer.defaultRoot.deletingLastPathComponent().appendingPathComponent("ClipEdge-app-data-window-\(UUID().uuidString)"))
        defer { materializer.removeAll(); store.stop(); board.releaseGlobally() }
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: ClipboardPreviewService(materializer: materializer), panel: panel)
        history.prepare = { nil }
        let canvas = history.view.canvas
        @discardableResult func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], _ characters: String = "") -> Bool {
            history.handleKey(key(code, modifiers, characters))
        }
        history.hotKeyPressed()
        let picture = store.entries[0], data = store.entries[2], plain = store.entries[3], words = store.entries[4]
        check(history.isVisible && canvas.tiles.count == 5, "the window opens on All with every entry")
        check(history.view.card.entryID == picture.id && history.view.card.bodyText == picture.appData!.summary && history.view.card.imageFrame != nil,
              "the card shows the picture with the app's name and where it pastes beneath")
        press(125); press(125)
        check(history.selectedEntry === data && history.view.card.bodyText.contains("Fixture data") && history.view.card.formatsText == "com.clipedge.fixture.sketchlike",
              "arrows reach the app data; its card lists its format")
        check(press(19, .command, "2") && history.view.currentTab == .images && canvas.tiles.map(\.entry.id) == [picture, plain].map(\.id) && history.selectedEntry === picture,
              "⌘2 shows both pictures, app data included, and selects its newest since the app data left")
        check(press(18, .command, "1") && canvas.tiles.map(\.entry.id) == [words.id], "⌘1 shows the words alone")
        check(press(20, .command, "3") && history.view.currentTab == .colors && canvas.tiles.isEmpty
              && history.view.showsColorGridAlone && history.view.flip.isHidden, "⌘3 opens a full-width empty grid when no color has been copied")
        for index in 0..<18 { copy([(.string, Data(String(format: "#3456%02X", index).utf8))]) }
        store.cancelStaging()
        let colors = Array(store.entries.prefix(18))
        check(canvas.tiles.map(\.entry.id) == colors.map(\.id) && canvas.tiles.allSatisfy { $0.style == .color },
              "new color copies fill the open grid, newest first")
        check(history.view.countText.hasPrefix("18 of 23 items") && canvas.enclosingScrollView!.frame.width == history.view.bounds.width - 16,
              "the count names the color matches and the swatches span both previous panes")
        let columns = canvas.columns
        check(columns > 1 && columns < colors.count && canvas.tiles[columns].frame.minY > canvas.tiles[0].frame.maxY
              && canvas.tiles[columns].frame.minX == canvas.tiles[0].frame.minX, "the next row begins directly below the first swatch")
        canvas.chooseByKey(colors[0].id)
        press(124); check(history.selectedEntry === colors[1], "Right moves one swatch")
        press(125); check(history.selectedEntry === colors[columns + 1], "Down moves one visible row at the same column")
        press(123); check(history.selectedEntry === colors[columns], "Left moves within the new row")
        press(123); check(history.selectedEntry === colors[columns], "Left stops at the left edge")
        press(126); check(history.selectedEntry === colors[0], "Up returns to the row above")
        canvas.chooseByKey(colors[columns - 1].id)
        press(124); check(history.selectedEntry === colors[columns - 1], "Right stops at the right edge")
        canvas.chooseByKey(colors.last!.id)
        press(125); check(history.selectedEntry === colors.last!, "Down stops on the last row")
        history.hotKeyPressed()
        check(history.selectedEntry === colors[0], "the history shortcut still cycles from the last swatch to the first")
        press(34, .command, "i")
        history.view.layoutSubtreeIfNeeded()
        check(history.view.showsRawData && canvas.columns < columns, "Raw data temporarily makes room alongside the selected color")
        press(53); history.view.layoutSubtreeIfNeeded()
        check(history.view.showsColorGridAlone && canvas.columns == columns && history.selectedEntry === colors[0],
              "Esc restores the full grid and its selection")
        history.view.search.stringValue = "#345610"; history.view.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        check(canvas.tiles.map(\.entry.title) == ["#345610"], "the search field filters the color grid")
        press(53)
        check(history.view.currentTab == .colors && canvas.tiles.count == colors.count, "Esc clears the search and keeps Colors")
        press(29, .command, "0")
        check(canvas.columns == 1 && history.view.showsCard && canvas.tiles.allSatisfy { $0.style == .compact }, "All restores the list and preview")
        history.view.tabs.selectedSegment = 3
        history.view.tabs.sendAction(history.view.tabs.action!, to: history.view.tabs.target)
        check(history.view.currentTab == .colors && history.selectedEntry === colors[0], "clicking Colors keeps the selected swatch")
        let button = history.view.list.pinsButton
        let boardVersion = board.changeCount
        for color in colors.prefix(3) {
            canvas.chooseByKey(color.id)
            check(press(35, [.option, .command], "p") && color.isPinned, "the pin shortcut saves the chosen swatch")
        }
        history.view.layoutSubtreeIfNeeded()
        let center = history.view.convert(NSPoint(x: button.frame.midX, y: button.frame.midY), to: history.view.superview)
        check(history.view.hitTest(center) === button, "Pins only can receive a click below the tab strip")
        button.performClick(nil)
        let alpha = Array(colors.prefix(3).reversed())
        check(canvas.pinsOnly && button.state == .on && canvas.tiles.map(\.entry.id) == alpha.map(\.id),
              "clicking Pins only filters Colors and alphabetizes the pins")
        for color in [alpha[1], alpha[0]] {
            canvas.chooseByKey(color.id)
            check(press(35, [.control, .command], "p") && color.isUrgent, "the fire shortcut promotes the chosen pin")
        }
        canvas.onMoveUrgent(alpha[1].id, alpha[0].id, false)
        check(canvas.tiles.map(\.entry.id) == [alpha[1], alpha[0], alpha[2]].map(\.id),
              "a drop reorders the urgent group immediately while the regular pin stays below")
        canvas.chooseByKey(alpha[0].id)
        check(press(35, [.command, .option], "p") && !alpha[0].isPinned
              && canvas.tiles.map(\.entry.id) == [alpha[1], alpha[2]].map(\.id),
              "unpinning removes the chosen swatch from Pins only immediately")
        press(19, .command, "2")
        check(canvas.pinsOnly && canvas.tiles.isEmpty && history.view.list.countLine.empty.stringValue == "No pinned items in Images",
              "switching to Images keeps Pins only and explains the empty result")
        check(press(35, .command, "p") && !canvas.pinsOnly && button.state == .off && canvas.tiles.count == 2,
              "Command-P restores all pictures and updates the button")
        press(20, .command, "3")
        check(canvas.tiles.map(\.entry.id) == colors.map(\.id) && board.changeCount == boardVersion,
              "pin edits preserve chronological history and leave the pasteboard alone")
        canvas.chooseByKey(colors.last!.id)
        press(8, .command, "c")
        check(!history.isVisible && board.string(forType: .string) == colors.last!.readableText, "⌘C picks up the selected original literal")
        history.close(); history.hotKeyPressed()
        check(history.view.currentTab == .all, "each opening starts from All")
        history.close()
    }

    private static func drawerChecks() {
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        func copy(_ values: Values) -> ClipboardEntry {
            board.clearContents(); board.writeObjects([ClipboardWebCopies.item(values)]); _ = store.saveNow(); store.cancelStaging()
            return store.entries[0]
        }
        func text(_ words: String) -> ClipboardEntry { copy([(.string, Data(words.utf8))]) }
        _ = text("Forest walk"); _ = copy([(.png, ClipboardWebCopies.picture.png)]); _ = copy(only); _ = copy(ClipboardWebCopies.figma())
        let sky = text("#8CD"), moss = text("a0b174")
        let magnet = ClipboardMagnetController(panel: DrawerTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), commandClickEnabled: false)
        let drawer = ClipboardDrawerController(store: store, magnetController: magnet,
                                               panel: DrawerTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), defaults: nil)
        defer { drawer.stop(); store.stop(); board.releaseGlobally() }
        let browser = drawer.browser
        check(browser.tabs.segmentCount == 4 && browser.tabs.titles.map(\.plain) == ["All 0", "Text 1", "Images 2", "Colors 3"], "the drawer's tab control has Colors after Images")
        func choose(_ tab: ClipboardBrowserTab) {
            browser.tabs.selectedSegment = tab.rawValue
            browser.tabs.sendAction(browser.tabs.action!, to: browser.tabs.target)
        }
        drawer.show(on: NSScreen.main!)
        browser.layoutSubtreeIfNeeded()
        check(browser.tabs.frame.width >= browser.tabs.fittingSize.width, "four segments fit the drawer's tab control (\(browser.tabs.frame.width) for \(browser.tabs.fittingSize.width))")
        choose(.colors)
        check(browser.visibleEntries.map(\.id) == [moss.id, sky.id] && browser.zoom.isHidden && browser.columns > 1,
              "Colors tiles show the two copied colors newest first, without the image zoom")
        func keyPress(_ code: UInt16) -> Bool {
            drawer.handleDrawerKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                    characters: code == 49 ? " " : "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
        }
        check(keyPress(49) && store.stagedEntryID == moss.id && store.carouselPosition?.count == 2, "Space opens Quick Look within Colors")
        check(keyPress(124) && store.stagedEntryID == sky.id && keyPress(124) && store.stagedEntryID == moss.id, "Quick Look arrows wrap within Colors' results")
        check(keyPress(49) && store.stagedEntryID == nil, "a second Space closes it")

        check(drawer.handleDrawerKey(key(35, [.option, .command], "p")) && moss.isPinned,
              "Option-Command-P pins the selected drawer swatch")
        browser.list.pinsButton.performClick(nil)
        check(browser.canvas.pinsOnly && browser.visibleEntries.map(\.id) == [moss.id],
              "the drawer button limits this color grid to its pin")
        check(keyPress(49) && store.stagedEntryID == moss.id && store.carouselPosition?.count == 1,
              "Quick Look starts with the pinned subset")
        check(drawer.handleDrawerKey(key(35, .command, "p")) && !browser.canvas.pinsOnly,
              "Command-P also switches mode while drawer Quick Look is active")
        check(keyPress(124) && store.stagedEntryID == sky.id,
              "Quick Look follows the reopened color set after changing pin mode")
        _ = keyPress(49)
        func reopen(copying copies: () -> ClipboardEntry) -> ClipboardEntry {
            drawer.hide(animated: false)
            let last = copies()
            drawer.show(on: NSScreen.main!)
            return last
        }
        func opened(on tab: ClipboardBrowserTab, choosing entry: ClipboardEntry, _ message: String) {
            check(browser.currentTab == tab && browser.search.stringValue.isEmpty && browser.canvas.selectedID == entry.id, message)
        }
        choose(.colors)
        browser.list.pinsButton.performClick(nil)
        opened(on: .colors, choosing: reopen { text("rgba(32, 64, 96, 0.5)") }, "a color copied while closed reopens Colors and selects the new swatch")
        check(!browser.canvas.pinsOnly, "a fresh unpinned color is visible when the drawer reopens")
        opened(on: .all, choosing: reopen { copy(iWork) }, "on Colors, app data with a picture copied while closed opens on All")
        choose(.colors)
        opened(on: .all, choosing: reopen { copy(ClipboardWebCopies.figma(nodes: "4:1|6|0|0")) }, "on Colors, Figma layers reopen on All")
        choose(.colors)
        opened(on: .all, choosing: reopen { text("Ocean swim") }, "on Colors, ordinary text reopens on All")
        choose(.images)
        opened(on: .images, choosing: reopen { copy(pictured) }, "on Images, app data with a picture keeps Images")
        opened(on: .all, choosing: reopen { copy([(ClipboardWebCopies.sketchLike, Data([7]))]) }, "on Images, app data without one opens on All")
        choose(.text)
        opened(on: .all, choosing: reopen { copy([(ClipboardWebCopies.sketchLike, Data([8]))]) }, "on Text, app data opens on All")
        choose(.text)
        opened(on: .text, choosing: reopen { copy([(.string, Data("Fixture note".utf8)), (type("com.apple.notes.richtext"), Data([1]))]) }, "on Text, text from an app keeps Text")
        choose(.colors)
        _ = reopen { store.entries[0] }
        check(browser.currentTab == .colors, "on Colors with nothing copied since closing, Colors stays")
    }

    private static func surfaceChecks() throws {
        let alone = entry(only), picture = entry(pictured), data = alone.appData!
        let card = ClipboardHistoryCard(frame: NSRect(x: 0, y: 0, width: 420, height: 380))
        card.show(alone); card.layoutSubtreeIfNeeded()
        check(card.bodyText == data.summary && (card.imageFrame?.height ?? 999) <= 56 && card.linkText == nil && card.noteText == nil,
              "the card shows the symbol at its size, the title and the explanation")
        check(card.formatsText == "com.clipedge.fixture.sketchlike" && card.edgeText.contains("1 format"), "then the format, with the count along the edge")
        guard let frames = card.formatsFrame else { fatalError("FAIL: the formats show") }
        check(frames.visible.height >= frames.whole.height && frames.visible.minY > (card.imageFrame?.maxY ?? 0) && frames.visible.maxY <= 380 - 14,
              "one format shows whole, below the words and above the edge")
        let many = entry([(ClipboardWebCopies.sketchLike, Data([1]))] + (0..<40).map { (type("com.clipedge.fixture.format\($0)"), Data([2])) })
        card.show(many); card.layoutSubtreeIfNeeded()
        guard let long = card.formatsFrame else { fatalError("FAIL: a long list shows") }
        check(card.formatsText == many.appData!.formatList && card.formatsText!.components(separatedBy: "\n").count == 41 && long.whole.height > long.visible.height
              && long.visible.maxY <= 380 - 14 && card.bodyText.contains(ClipboardAppData.explanation) && card.formatsScrolledTo == .zero,
              "forty-one formats are all there, scrolling within the card from its first line, none cut short; the words above keep whole (scrolled to \(card.formatsScrolledTo.map(NSStringFromPoint) ?? "nil"))")
        card.show(picture); card.layoutSubtreeIfNeeded()
        check(card.bodyText == picture.appData!.summary && card.imageFrame != nil && card.formatsText == nil && card.edgeText.contains("Fixture data · 2 formats"),
              "a picture's card shows the picture, then the app's name and explanation, its facts along the edge")
        check(card.accessibilityLabel() == "Image. \(picture.appData!.summary) \(card.edgeText)", "a picture with app data is named with the app's note")
        card.show(entry([(.png, ClipboardWebCopies.picture.png)])); card.layoutSubtreeIfNeeded()
        check(card.bodyText.isEmpty && card.accessibilityLabel() == "Image. \(card.edgeText)", "a plain picture still needs no caption, and is named once")
        let words = entry([(.string, Data("Fixture words".utf8))])
        card.show(words); card.layoutSubtreeIfNeeded()
        check(card.accessibilityLabel() == "\(words.title). \(card.edgeText)", "a text copy's card is named by its title once, then its facts")

        let materializer = ClipboardMaterializer(root: ClipboardMaterializer.defaultRoot.deletingLastPathComponent().appendingPathComponent("ClipEdge-app-data-\(UUID().uuidString)"))
        defer { materializer.removeAll() }
        let quick = try materializer.urls(for: alone)
        let quickText = (try? String(contentsOf: quick[0], encoding: .utf8)) ?? ""
        check(quick.count == 1 && quick[0].lastPathComponent == "Fixture data.txt", "Quick Look gets a text card named for the app")
        for part in [data.title, "1 format", ClipboardAppData.explanation, "com.clipedge.fixture.sketchlike"] { check(quickText.contains(part), "Quick Look shows \(part)") }
        let page = try materializer.urls(for: alone, forPreviewApp: true)
        func squeezed(_ text: String) -> String { text.filter { !$0.isWhitespace } }
        check(page[0].lastPathComponent == "Fixture data.pdf" && squeezed(PDFDocument(url: page[0])?.string ?? "") == squeezed(quickText), "⌘O opens the same words as a page")
        let pictureFiles = try materializer.urls(for: picture)
        check(pictureFiles[0].lastPathComponent == "Clipboard.png", "a picture with app data previews as the picture")
        let bitmap = entry([(type("com.microsoft.bmp"), bmp)])
        let bitmapQuick = try materializer.urls(for: bitmap), bitmapPage = try materializer.urls(for: bitmap, forPreviewApp: true)
        check(bitmapQuick[0].lastPathComponent == "Clipboard.bmp" && bitmapPage[0].pathExtension == "bmp", "a picture in another format previews under its own extension")
        check(ClipboardSendTo.openItems(for: alone, materializer: materializer).isEmpty, "Send to › Open in has nothing to open; Paste into still lists apps")
        check(ClipboardSendTo.openItems(for: picture, materializer: materializer).count == 1, "a picture with app data opens as its picture")

        let tile = ClipboardTile(entry: alone, style: .row, keymap: .drawer)
        check(tile.tooltipSummary == data.summary && tile.tooltipDetails.hasPrefix("com.clipedge.fixture.sketchlike\n1 format\n"), "the info explains the data and leads its details with the format")
        let pictureTile = ClipboardTile(entry: picture, style: .row, keymap: .drawer)
        check(pictureTile.tooltipSummary == "Image\n\(ClipboardAppData.explanation)" && pictureTile.tooltipDetails.hasPrefix("com.clipedge.fixture.sketchlike\npublic.png\n"),
              "a picture's info says where it pastes and lists its formats")
        let info = ClipboardTileTooltip.content(for: ClipboardTile(entry: many, style: .row, keymap: .drawer).tooltipSummary, details: ClipboardTile(entry: many, style: .row, keymap: .drawer).tooltipDetails, keymap: .drawer, asker: nil)
        let facts = descendants(info).compactMap { $0 as? NSTextField }.first { $0.stringValue.contains("fixture.format39") }
        check(facts != nil && facts?.cell?.truncatesLastVisibleLine != true && (facts?.maximumNumberOfLines ?? 1) == 0, "the info wraps every format in full")

        for budget in [350.0, 700.0] as [CGFloat] {
            let held = ClipboardAttachmentView.makeHeldPreview(for: alone, maximumAttachmentPixels: budget, holdingGlyphHeight: 25)
            held.view.layoutSubtreeIfNeeded()
            let labels = descendants(held.view).compactMap { $0 as? NSTextField }
            let note = labels.first { $0.stringValue == ClipboardAppData.explanation } ?? labels.first { $0.stringValue == ClipboardAppData.shortNote }
            check(labels.contains { $0.stringValue == data.title } && note != nil, "the held magnet (\(budget) px) shows the title and the explanation or its short note")
            if let note {
                let needed = note.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: note.frame.width, height: 10_000)).height
                check(note.frame.height + 1 >= needed, "the note is not cut short (\(note.frame.height) of \(needed))")
            }
        }
        let pictureHeld = ClipboardAttachmentView.makeHeldPreview(for: picture, maximumAttachmentPixels: 700, holdingGlyphHeight: 25)
        pictureHeld.view.layoutSubtreeIfNeeded()
        check(descendants(pictureHeld.view).contains { $0 is NSImageView } && descendants(pictureHeld.view).compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("Fixture data") },
              "a picture's magnet shows the picture with the app named in its facts")
        let narrow = ClipboardAttachmentView.makeHeldPreview(for: entry(iWork), maximumAttachmentPixels: 350, holdingGlyphHeight: 25)
        narrow.view.layoutSubtreeIfNeeded()
        let magnetFacts = descendants(narrow.view).compactMap { $0 as? NSTextField }.first { $0.stringValue.contains("iWork data") }!
        let style = magnetFacts.attributedStringValue.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        check(style?.lineBreakMode == .byWordWrapping, "the magnet's facts wrap between words")
        let storage = NSTextStorage(attributedString: magnetFacts.attributedStringValue)
        let manager = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: magnetFacts.frame.width - 4, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container); storage.addLayoutManager(manager)
        var lines: [String] = []
        manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) { _, _, _, glyphs, _ in
            lines.append((storage.string as NSString).substring(with: manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)))
        }
        check(lines.count >= 2 && lines.dropLast().allSatisfy { $0.last?.isWhitespace == true }, "laid out at its width, every line ends between words (\(lines))")
    }

    private static func storeChecks() {
        let board = NSPasteboard.withUniqueName()
        let folder = ClipboardMaterializer.defaultRoot.deletingLastPathComponent().appendingPathComponent("ClipEdge-app-data-store-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder); board.releaseGlobally() }
        let history = folder.appendingPathComponent("History.plist")
        let store = ClipboardStore(pasteboard: board, persistenceURL: history)
        for values in [only, pictured, iWork, ClipboardWebCopies.bookkeepingOnly] {
            board.clearContents(); board.writeObjects([ClipboardWebCopies.item(values)]); _ = store.saveNow()
        }
        store.cancelStaging()
        let bookkeeping = store.entries[0], keynote = store.entries[1], picture = store.entries[2], alone = store.entries[3]
        check(appData(alone) != nil && picture.isImage && keynote.appData?.name == "iWork" && bookkeeping.kind == .other, "copies made on the clipboard are recognized")
        board.clearContents(); board.setString("something else", forType: .string)
        for (entry, values) in [(alone, only), (picture, pictured), (keynote, iWork)] {
            check(store.makeCurrent(entry), "\(entry.title) can be made current")
            check(board.pasteboardItems?.count == 1 && values.allSatisfy { board.data(forType: $0.type) == $0.data } && Set(board.pasteboardItems![0].types) == Set(values.map(\.type)),
                  "every format of \(entry.title) returns byte for byte, so its app gets it back")
        }
        check(store.makeCurrent(alone) && store.beginPlainTextPaste() != nil && board.string(forType: .string) == "Fixture data\ncom.clipedge.fixture.sketchlike",
              "⌃⌘V lends app data's name and formats")
        store.endPlainTextPaste()
        check(board.data(forType: ClipboardWebCopies.sketchLike) == only[0].data && board.string(forType: .string) == nil, "the app data returns whole after the plain paste")
        check(store.makeCurrent(picture) && store.beginPlainTextPaste() != nil && board.string(forType: .string) == picture.metadata.line, "a picture with app data lends its facts")
        store.endPlainTextPaste()
        check(store.makeCurrent(bookkeeping) && store.beginPlainTextPaste() == nil, "a copy with nothing to read lends nothing")
        store.cancelStaging()
        _ = store.saveNow()
        store.stop()

        let reopenedBoard = NSPasteboard.withUniqueName()
        let reopened = ClipboardStore(pasteboard: reopenedBoard, persistenceURL: history)
        reopened.start()
        defer { reopened.stop(); reopenedBoard.releaseGlobally() }
        check(reopened.entries.contains { appData($0)?.name == "Fixture" } && reopened.entries.filter { $0.isImage && $0.appData != nil }.count == 2,
              "saved app data is recognized again at the next launch")

        let demoBoard = NSPasteboard.withUniqueName()
        let demo = ClipboardStore(pasteboard: demoBoard, persistenceURL: nil)
        defer { demo.stop(); demoBoard.releaseGlobally() }
        ClipboardDemo.seed(demo, board: demoBoard)
        ClipboardDemo.seedWebCopies(demo, board: demoBoard)
        let added = demo.entries.prefix(ClipboardWebCopies.demo.count)
        check(added.filter { appData($0) != nil }.count == 1 && added.filter { $0.isImage && $0.appData != nil }.count == 2 && added.filter { $0.kind == .other }.count == 3,
              "the demo shows app data alone, two pictures with app data and a bookkeeping-only item")
    }

    private static func timingChecks() {
        let fifty = (0..<50).map { index -> Values in
            [(ClipboardWebCopies.sketchLike, Data(repeating: UInt8(index), count: 1 << 20)), (type("com.clipedge.fixture.second\(index)"), Data([1])),
             (NSPasteboard.PasteboardType("org.nspasteboard.source"), Data([2]))]
        }
        let started = ProcessInfo.processInfo.systemUptime
        let kinds = fifty.map { ClipboardSummary.make(from: [ClipboardPayload(values: $0)]).kind }
        let seconds = ProcessInfo.processInfo.systemUptime - started
        check(kinds.allSatisfy { if case .appData = $0 { return true }; return false } && seconds < 1, "fifty saved app-data copies of 1 MB summarize at launch in under a second (\(seconds) s)")
        let pictures = (0..<50).map { _ in iWork }
        let pictureStart = ProcessInfo.processInfo.systemUptime
        let pictureKinds = pictures.map { ClipboardSummary.make(from: [ClipboardPayload(values: $0)]).kind }
        let pictureSeconds = ProcessInfo.processInfo.systemUptime - pictureStart
        check(pictureKinds.allSatisfy { $0 == .image } && pictureSeconds < 1, "fifty iWork-style pictures summarize in under a second (\(pictureSeconds) s)")
    }

    private static func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
}

private final class WindowTestPanel: NSPanel {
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

private final class DrawerTestPanel: NSPanel {
    private var fixtureVisible = false
    override var isVisible: Bool { fixtureVisible }
    override var isKeyWindow: Bool { true }
    override func orderFrontRegardless() { fixtureVisible = true }
    override func orderOut(_ sender: Any?) { fixtureVisible = false }
    override func makeKey() {}
    override func resignKey() {}
}
