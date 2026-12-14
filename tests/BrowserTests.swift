import AppKit

@main enum BrowserTests {
    static var assertions = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    static func entry(_ title: String, kind: ClipboardKind = .text) -> ClipboardEntry {
        ClipboardEntry(fingerprint: title, capturedAt: Date(timeIntervalSince1970: 1_780_000_000),
                       payloads: [ClipboardPayload(values: [(.string, Data(title.utf8))])],
                       title: title, detail: "Fixture", kind: kind, thumbnail: nil)
    }
    static func testKeyCaps() {
        let browser = ClipboardBrowserView(frame: NSRect(x: 0, y: 0, width: 380, height: 500))
        browser.layoutSubtreeIfNeeded()
        let tabs = browser.tabs, select = browser.selectButton
        check(type(of: tabs.cell!) == NSSegmentedCell.self && tabs.controlSize == .large && tabs.frame.height == 28,
              "the system draws the tabs' names on its own 28-point bar (\(tabs.frame.height))")
        let font = tabs.font!
        check((0..<4).allSatisfy { tabs.width(forSegment: $0) >= tabs.naturalWidth(of: $0) }
              && tabs.fittingSize.width <= tabs.frame.width && tabs.frame.maxX + 8 <= select.frame.minX,
              "every name fits whole at the drawer's width, ending 8 points short of Select (\(tabs.fittingSize.width) in \(tabs.frame.width))")
        check(tabs.shortcutTips.map(\.key.shown) == ["0", "1", "2", "3"] && tabs.hoverTips.isEmpty, "each tab's key is a tip, shown on hover or ⌘")
        check(abs(tabs.frame.midY - select.frame.midY) <= 0.5 && browser.search.frame.minY == tabs.frame.maxY + ClipboardDesign.Gap.separate, "Select sits level with the taller tabs; the search follows them 16 points below")
        check(select.name == "Select" && select.title.isEmpty && select.picture == nil && select.image == nil && select.accessibilityLabel() == "Select, S" && select.shortcutKey?.shown == "S"
              && select.keyedTitle == ClipboardKeymap.drawer.keyed("Select", .selecting), "Select shows its name alone; its key is its tip")
        let bare = ClipboardKeyedTitle(name: "Paste", key: nil)
        check(bare.plain == "Paste" && bare.spoken == "Paste" && bare.size(font: font).width == ceil(("Paste" as NSString).size(withAttributes: [.font: font]).width),
              "a name without a key here is the name alone, with no cap")
        check(ClipboardKeymap.window.keyed("Images", .tab(.images)).spoken == "Images, Command-2" && ClipboardKeyCap.size("1", beside: font).width == ClipboardKeyCap.size("1", beside: font).height
              && ClipboardKeyCap.size("⌘1", beside: font).width > ClipboardKeyCap.size("1", beside: font).width, "a one-character cap is square; a chord's is wider")
        for (theme, appearance, ground) in [("light", NSAppearance.Name.aqua, 0.89), ("dark", .darkAqua, 0.27)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let cap = ClipboardKeyCap.image("2", beside: font)
            let size = cap.size, scale = 2
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8,
                                       samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
                NSColor(white: ground, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
                cap.draw(in: NSRect(origin: .zero, size: size))
            }
            NSGraphicsContext.restoreGraphicsState()
            func white(_ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)!.usingColorSpace(.deviceGray)!.whiteComponent }
            let inside = white(5, rep.pixelsHigh / 2)
            let glyph = (0..<rep.pixelsWide).map { white($0, rep.pixelsHigh / 2) }
            check(inside < CGFloat(ground) - 0.05, "\(theme): the cap is darker than the gray it sits on (\(inside) on \(ground))")
            check(glyph.contains { abs($0 - inside) > 0.15 }, "\(theme): its key is drawn in it")
        }
        NSApp.appearance = nil
    }

    static func segmentedControls(in view: NSView) -> [NSSegmentedControl] {
        ((view as? NSSegmentedControl).map { [$0] } ?? []) + view.subviews.flatMap(segmentedControls(in:))
    }

    // Each segment's visible label is its plain name and only AppKit draws it: on macOS 26 a label drawn
    // a second time by a custom cell showed as two overlapping strings ("All" over "All, 0").
    static func testTabLabels(_ bar: ClipboardTabBar, keys: [String], spokenKeys: [String], _ place: String) {
        let names = ClipboardBrowserTab.allCases.map(\.title)
        let labels = (0..<bar.segmentCount).map { bar.label(forSegment: $0) ?? "" }
        check(labels == names && labels.allSatisfy { !$0.contains(",") && !$0.contains("⌘") && !$0.contains("Command") },
              "\(place): each tab's visible label is its name alone (\(labels))")
        check(bar.titles.map { $0.key?.shown ?? "" } == keys, "\(place): the keys stay as tips (\(bar.titles.map(\.plain)))")
        let segments = (bar.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
        let spoken = segments.map { $0.accessibilityLabel() ?? "" }
        check(spoken == zip(names, spokenKeys).map { "\($0), \($1)" } && segments.allSatisfy { $0.accessibilityRole() == .radioButton }
              && bar.accessibilityRole() == .radioGroup && bar.accessibilityLabel() == "Clipboard view",
              "\(place): VoiceOver still reads each tab's name, then its key, apart from the visible label (\(spoken))")
        var changes = 0
        let before = bar.onChange
        bar.onChange = { changes += 1 }
        check(segments.count == 4 && segments[2].accessibilityPerformPress() && bar.selectedSegment == 2 && changes == 1
              && segments[2].isAccessibilitySelected() && (segments[2].accessibilityValue() as? NSNumber) == 1
              && !segments[0].isAccessibilitySelected(), "\(place): VoiceOver's press chooses the tab, as a click does")
        bar.onChange = before
        _ = segments[0].accessibilityPerformPress()
    }

    static func frames(in view: NSView, except skipped: NSView) -> [NSRect] {
        view.subviews.filter { $0 !== skipped }.flatMap { [$0.frame] + frames(in: $0, except: skipped) }
    }

    static func sameFrames(_ a: [NSRect], _ b: [NSRect]) -> Bool {
        let tolerance: CGFloat = 0.001
        return a.count == b.count && zip(a, b).allSatisfy { x, y in
            [x.minX - y.minX, x.minY - y.minY, x.width - y.width, x.height - y.height].allSatisfy { abs($0) < tolerance }
        }
    }

    static func testVersionCorner() {
        check(ClipboardVersionCorner.version(["CFBundleShortVersionString": "2.3.5"]) == "2.3.5" && ClipboardVersionCorner.spoken("2.3.5") == "Version 2.3.5"
              && ClipboardVersionCorner.version(nil) == ClipboardVersionCorner.fixture, "the corner shows the bundle's short version, and says it as Version 2.3.5")
        let shown = ClipboardVersionCorner.make(identifier: "fixture.version", info: ["CFBundleShortVersionString": "2.3.5"])
        check(shown.stringValue == "2.3.5" && shown.accessibilityLabel() == "Version 2.3.5" && shown.font?.pointSize == ClipboardDesign.Text.version
              && ClipboardDesign.Text.version == 6 && shown.textColor == ClipboardDesign.Text.versionInk && shown.textColor == .secondaryLabelColor
              && !shown.isSelectable && !shown.isEditable && !shown.acceptsFirstResponder && shown.alignment == .right,
              "it is a 6-point secondary-gray label nobody can select or tab to")
        for text in [70.0, 100.0, 175.0] {
            let scale = CGFloat(text / 100 * ClipboardSizes.textBase)
            for width in [300.0, 380.0, 640.0] as [CGFloat] {
                let host = NSView(frame: NSRect(x: 0, y: 0, width: width * scale, height: 500 * scale))
                ClipboardZoom.apply(scale, to: host)
                let browser = ClipboardBrowserView(frame: host.bounds)
                host.addSubview(browser)
                browser.update(entries: ["Cedar", "Ash", "Birch"].map { entry($0) }, attachedID: nil)
                browser.layoutSubtreeIfNeeded()
                let label = browser.versionLabel, b = browser.bounds
                let radius = ClipboardDesign.Radius.drawer / scale
                let others = frames(in: browser, except: label)
                check(label.superview === browser && label.frame.maxX <= b.maxX - radius + 0.5 && label.frame.maxX <= b.maxX - ClipboardDesign.groupInset
                      && label.frame.minY >= b.maxY - ClipboardBrowserView.bottomStrip && label.frame.maxY <= b.maxY,
                      "text \(text)%, \(width) wide: the version sits in the empty bottom strip, ending where the corner starts to curve (\(label.frame) in \(b))")
                let controls = [browser.tabs, browser.selectButton, browser.search, browser.list.pinsButton, browser.canvas.enclosingScrollView!, browser.zoom] as [NSView]
                check(controls.allSatisfy { !$0.frame.intersects(label.frame) }, "text \(text)%, \(width) wide: it touches no button, tab, search or list")
                label.removeFromSuperview()
                browser.needsLayout = true
                browser.layoutSubtreeIfNeeded()
                let after = frames(in: browser, except: label)
                check(sameFrames(after, others), "text \(text)%, \(width) wide: nothing else moves or resizes for it")
            }
        }
    }

    static func testColorGrid() {
        let browser = ClipboardBrowserView(frame: NSRect(x: 0, y: 0, width: 390, height: 700))
        let palette = (0..<16).map { entry(String(format: "#9911%02X", $0)) }
        browser.update(entries: [entry("Palette notes")] + palette, attachedID: nil)
        browser.choose(.colors)
        func arrow(_ code: UInt16) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                         context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            browser.canvas.keyDown(with: event)
        }
        let tiles = browser.canvas.tiles
        let columns = browser.canvas.columns
        check(tiles.map(\.entry.id) == palette.map(\.id) && tiles.allSatisfy { $0.style == .color }, "only colors become swatches in the drawer")
        check(browser.zoom.isHidden && columns > 1 && tiles[0].frame.width == tiles[0].frame.height &&
              tiles[1].frame.minY == tiles[0].frame.minY && tiles[columns].frame.minY > tiles[0].frame.maxY,
              "the drawer's square swatches fill rows across its width")
        arrow(124); check(browser.canvas.selectedID == palette[1].id, "Right chooses the adjacent color")
        arrow(125); check(browser.canvas.selectedID == palette[columns + 1].id, "Down stays in the same column")
        arrow(123); check(browser.canvas.selectedID == palette[columns].id, "Left chooses the preceding color")
        arrow(126); check(browser.canvas.selectedID == palette[0].id, "Up stays in the same column")
        browser.setFrameSize(NSSize(width: 640, height: 700))
        browser.layoutSubtreeIfNeeded()
        check(browser.canvas.columns > columns, "widening the drawer fits more swatches across")
        arrow(125); check(browser.canvas.selectedID == palette[browser.canvas.columns].id, "Down follows the new column count")
        browser.search.stringValue = "#99110B"
        browser.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        check(browser.visibleEntries.map(\.id) == [palette[11].id] && browser.canvas.selectedID == palette[11].id,
              "search narrows the grid and selects its matching swatch")
        browser.search.stringValue = ""
        browser.update(entries: [entry("#FFFFFF00")], attachedID: nil)
        let actions = browser.canvas.tiles[0].subviews.compactMap { $0 as? NSButton }
        check(actions.count == 2, "a selected drawer swatch keeps its open and delete actions")
        for theme in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = NSAppearance(named: theme)!
            appearance.performAsCurrentDrawingAppearance {
                let expected = ClipboardColor.labelGray(on: .clear, over: ClipboardTile.swatchBackground(for: appearance)).usingColorSpace(.sRGB)!
                check(actions.allSatisfy { $0.contentTintColor?.usingColorSpace(.sRGB)?.redComponent == expected.redComponent },
                      "on a transparent swatch the action icons use the same contrasting gray as the label in \(theme)")
            }
        }
    }

    static func testPinControls() {
        let browser = ClipboardBrowserView(frame: NSRect(x: 0, y: 0, width: 390, height: 700))
        let items = ["Cedar", "Ash", "Birch"].map { entry($0) }
        let canvas = browser.canvas
        var picks = 0, moves: [(UUID, UUID, Bool)] = []
        canvas.onTogglePin = { item in item.pin = item.isPinned ? nil : .regular }
        canvas.onToggleUrgency = { item in item.pin = item.isUrgent ? .regular : .urgent(0) }
        canvas.onMoveUrgent = { moves.append(($0, $1, $2)) }
        browser.update(entries: items, attachedID: nil)
        let tile = canvas.tiles[0]
        tile.onPick = { picks += 1 }
        let controls = tile.pinControls!
        check(controls.isHidden, "ordinary tiles hide the pin until hovered")
        tile.setPinHover(true)
        controls.layoutSubtreeIfNeeded()
        let frame = controls.pin.frame
        check(!controls.isHidden && !controls.pin.active && controls.fire.isHidden &&
              abs(frame.midX - tile.bounds.midX) <= 1, "the outline appears at top center")
        controls.pin.performClick(nil)
        tile.refreshEntryPresentation()
        check(items[0].isPinned && controls.pin.active && frame == controls.pin.frame && picks == 0,
              "clicking the pin fills it in place without picking up its tile")
        canvas.pinsOnly = true
        tile.setPinHover(false)
        check(!controls.isHidden && controls.pin.stuck && controls.fire.isHidden,
              "in Pins only the resting pushpin is visible without its button or fire")
        controls.setPinHover(true)
        check(!controls.pin.stuck && !controls.fire.isHidden && frame == controls.pin.frame &&
              !controls.fire.frame.intersects(frame), "hovering the stuck pin reveals its button and a separate fire magnet")
        controls.fire.performClick(nil)
        tile.refreshEntryPresentation()
        check(items[0].isUrgent && controls.fire.active && picks == 0, "the fire toggles urgency without triggering a paste")
        items[1].pin = .urgent(1)
        items[2].pin = .regular
        let target = canvas.tiles[1].frame
        let before = ClipboardPinDrag.destination(at: NSPoint(x: target.midX, y: target.minY + 2), moving: items[0].id, in: canvas)
        let after = ClipboardPinDrag.destination(at: NSPoint(x: target.midX, y: target.maxY - 2), moving: items[0].id, in: canvas)
        check(before?.id == items[1].id && before?.after == false && after?.after == true,
              "a drop chooses the visible urgent neighbor by ID and the indicated edge")
        let regular = canvas.tiles[2].frame
        check(ClipboardPinDrag.destination(at: NSPoint(x: regular.midX, y: regular.midY), moving: items[0].id, in: canvas) == nil,
              "regular pins keep alphabetical order and cannot be drop targets")
        let info = PinDropFixture()
        defer { info.draggingPasteboard.releaseGlobally() }
        info.draggingSource = tile
        info.draggingLocation = canvas.convert(NSPoint(x: target.midX, y: target.maxY - 2), to: nil)
        check(canvas.draggingEntered(info).isEmpty && !canvas.performDragOperation(info),
              "the native destination rejects a drag that did not begin on this canvas")
        canvas.pinDrag.source = tile
        check(canvas.draggingEntered(info) == .move && canvas.draggingUpdated(info) == .move,
              "AppKit's drag entry and update accept this urgent tile and target")
        check(canvas.performDragOperation(info) && canvas.pinDrag.source == nil && moves.count == 1 &&
              moves[0].0 == items[0].id && moves[0].1 == items[1].id && moves[0].2,
              "the native drop commits the indicated ordering exactly once and ends the drag")
        let move = tile.accessibilityCustomActions()?.first { $0.name == "Move urgent pin later" }
        check(move?.handler?() == true && moves.count == 2 && moves.last?.0 == items[0].id && moves.last?.1 == items[1].id &&
              moves.last?.2 == true, "VoiceOver can move an urgent pin relative to the next visible urgent pin")
        controls.fire.performClick(nil)
        controls.pin.performClick(nil)
        check(!items[0].isPinned && picks == 0, "the same controls clear urgency and remove the pin")
    }

    static func main() {
        _ = NSApplication.shared
        let browser = ClipboardBrowserView(frame: NSRect(x: 0, y: 0, width: 390, height: 700))
        var moved = 0.0
        browser.canvas.pointer = { moved += 1; return NSPoint(x: moved, y: 0) }
        let a = entry("A"), b = entry("B", kind: .image), c = entry("C")
        let original = [a, b, c]
        browser.update(entries: original, attachedID: nil)
        let firstTiles = browser.canvas.tiles
        check(firstTiles.allSatisfy { $0.acceptsFirstMouse(for: nil) }, "all tile types accept an inactive-window first click")
        check(firstTiles.flatMap(\.subviews).compactMap { $0 as? NSButton }.allSatisfy { $0.acceptsFirstMouse(for: nil) }, "sibling Preview/delete buttons accept the first click")
        let firstFrames = firstTiles.map(\.frame)
        browser.canvas.choose(c.id, reveal: false)
        browser.update(entries: [c, a, b], attachedID: c.id)
        check(browser.canvas.tiles[0] === firstTiles[2], "promoted tile retains view identity")
        check(browser.canvas.tiles[1] === firstTiles[0] && browser.canvas.tiles[2] === firstTiles[1], "displaced rows retain view identity")
        check(browser.canvas.tiles.map(\.frame) == firstFrames, "hidden browser reaches final row positions immediately")
        check(browser.canvas.selectedID == c.id && browser.canvas.tiles[0].isAttached, "selection and attachment follow promoted row")
        check(browser.canvas.subviews.last === firstTiles[2], "promoted row paints above displaced siblings")

        c.searchIndex = .ready("OCR completion")
        browser.update(entries: [c, a, b], attachedID: c.id)
        check(browser.canvas.tiles[0] === firstTiles[2] && browser.canvas.tiles.map(\.frame) == firstFrames, "OCR refresh preserves identities and target geometry")
        c.capturedAt = c.capturedAt.addingTimeInterval(120)
        browser.update(entries: [c, a, b], attachedID: c.id)
        check(firstTiles[2].tooltipText.contains(c.fullDateTimeStamp), "recopy refreshes existing tile timestamp tooltip")
        let legend = ClipboardTileTooltip.legendText(.drawer, asker: nil)
        check(legend.contains("Paste held item ← ⌘click") && legend.contains("Keep holding ← click") && !legend.contains("⇧click"),
              "help legend matches Command-click paste")
        check(ClipboardTile(entry: entry("w"), style: .compact, keymap: .window).accessibilityHelp() == nil && ClipboardTile(entry: entry("d"), style: .row, keymap: .drawer).accessibilityHelp() == ClipboardTileTooltip.legendText(.drawer, asker: nil, spoken: true),
              "the ⌥⌘\\ window's rows carry no drawer key legend; the drawer's rows still do")

        var picked: UUID?, hovered: UUID?, deleted: UUID?, opened: UUID?, previewed: UUID?, finds = 0
        browser.perform = { action, entry in
            switch action {
            case .primary: picked = entry?.id
            case .delete: deleted = entry?.id
            case .open: opened = entry?.id
            case .quickLook: previewed = entry?.id
            case .find: finds += 1
            default: return false
            }
            return true
        }
        browser.onHover = { hovered = $0.id }
        firstTiles[2].onPick?(); firstTiles[2].onHover?(); firstTiles[2].onDelete?(); firstTiles[2].onOpen?()
        check([picked, hovered, deleted, opened].allSatisfy { $0 == c.id }, "reused tile callbacks remain attached to the right entry")
        for tile in firstTiles {
            tile.onHover?()
            check(browser.canvas.tiles.filter(\.isChosen).count == 1 && tile.isChosen, "hover has exactly one list-owned selection")
        }
        let hoverEvent = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                               windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
        firstTiles[0].mouseEntered(with: hoverEvent)
        let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                    context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
        browser.canvas.keyDown(with: space)
        check(previewed == a.id, "Space previews hovered tile without a click")
        firstTiles[1].mouseEntered(with: hoverEvent)
        firstTiles[1].onPick?()
        check(browser.canvas.tiles.filter(\.isChosen).count == 1 && firstTiles[1].isChosen, "missed mouse exit cannot leave duplicate purple selection")
        browser.update(entries: [c, a, b], attachedID: b.id)
        check(firstTiles[1].isAttached && browser.canvas.tiles.filter(\.isAttached).count == 1, "only picked-up slot becomes empty")
        check(browser.canvas.tiles.map(\.frame) == firstFrames, "pickup does not move its slot")

        browser.search.stringValue = "B"
        browser.update(entries: [c, a, b], attachedID: c.id)
        check(browser.canvas.tiles.count == 1 && browser.canvas.tiles[0] === firstTiles[1], "search retains matching tile")
        check(firstTiles[0].superview == nil && firstTiles[2].superview == nil, "filtered rows leave hierarchy")
        browser.search.stringValue = ""
        browser.update(entries: [c, a, b], attachedID: nil)
        check(browser.canvas.tiles[0] === firstTiles[2], "clearing filter reuses cached rows")
        browser.tabs.selectedSegment = ClipboardBrowserTab.images.rawValue
        browser.update(entries: [c, a, b], attachedID: nil)
        let imageTile = browser.canvas.tiles[0]
        check(imageTile !== firstTiles[1] && imageTile.imageOnly, "image mode uses separate tile presentation")
        browser.tabs.selectedSegment = 0
        browser.update(entries: [c, a, b], attachedID: nil)
        check(browser.canvas.tiles[2] === firstTiles[1], "returning to All restores its row view")
        browser.tabs.selectedSegment = ClipboardBrowserTab.images.rawValue
        browser.update(entries: [c, a, b], attachedID: nil)
        check(browser.canvas.tiles[0] === imageTile, "image mode view also survives switching tabs")
        browser.tabs.selectedSegment = 0
        browser.update(entries: [a, b], attachedID: nil)
        browser.update(entries: [c, a, b], attachedID: nil)
        check(browser.canvas.tiles[0] !== firstTiles[2], "removed history entries are evicted from cache")

        let ids = original.map(\.id)
        check(ClipboardBrowserView.promotedEntry(from: ids, to: [c.id, a.id, b.id]) == c.id, "move-to-front qualifies for animation")
        check(ClipboardBrowserView.promotedEntry(from: ids, to: ids) == nil, "same-order attachment and OCR updates do not animate")
        check(ClipboardBrowserView.promotedEntry(from: ids, to: [b.id, c.id]) == nil, "filtering does not animate as promotion")
        check(ClipboardBrowserView.promotedEntry(from: ids, to: [c.id, b.id, a.id]) == nil, "unrelated reorder does not animate as promotion")
        check(browser.tabs.segmentCount == 4 && browser.tabs.titles.map(\.plain) == ["All 0", "Text 1", "Images 2", "Colors 3"]
              && browser.tabs.toolTip(forSegment: 3) == "Colors ← 3", "Colors follows Images, each tab showing its key")
        testKeyCaps()
        testTabLabels(browser.tabs, keys: ["0", "1", "2", "3"], spokenKeys: ["0", "1", "2", "3"], "drawer")
        let palette = ClipboardBrowserList(keymap: .window, home: .search, tooltips: .none, indexing: .appendedToCount)
        testTabLabels(palette.tabs, keys: ["⌘0", "⌘1", "⌘2", "⌘3"], spokenKeys: ["Command-0", "Command-1", "Command-2", "Command-3"], "palette")
        check(segmentedControls(in: browser).allSatisfy { type(of: $0.cell!) == NSSegmentedCell.self } && type(of: palette.tabs.cell!) == NSSegmentedCell.self,
              "no segmented control in the drawer or palette draws its own segment text")
        testVersionCorner()
        testColorGrid()
        testPinControls()
        func captured(_ values: ClipboardWebCopies.Values) -> ClipboardEntry {
            let summary = ClipboardSummary.make(from: [ClipboardPayload(values: values)])
            return ClipboardEntry(fingerprint: UUID().uuidString, capturedAt: Date(), payloads: [ClipboardPayload(values: values)],
                                  title: summary.title, detail: summary.detail, kind: summary.kind, thumbnail: summary.thumbnail)
        }
        let link = entry("https://example.com", kind: .link), file = entry("file path", kind: .file)
        let opaque = captured([(NSPasteboard.PasteboardType("com.example.opaque"), Data([1]))])
        let rtf = captured(ClipboardWebCopies.rtf("Rich note"))
        let page = captured(ClipboardWebCopies.html(ClipboardWebCopies.plainHTML)), layers = captured(ClipboardWebCopies.figma())
        check(rtf.kind == .text && rtf.title == "Rich note", "rich text alone is text, titled by its words")
        browser.tabs.selectedSegment = ClipboardBrowserTab.text.rawValue
        browser.update(entries: [a, b, link, file, opaque, rtf, page, layers], attachedID: nil)
        check(browser.visibleEntries.map(\.id) == [a, link, rtf, page].map(\.id), "Text includes text/link/RTF/HTML-only; excludes images, files, app data and Figma layers")
        browser.tabs.selectedSegment = 3
        browser.update(entries: [a, b, link, file, opaque, rtf, page, layers], attachedID: nil)
        check(browser.visibleEntries.isEmpty && browser.list.countLine.empty.stringValue == "No matching items", "a history without colors shows the empty grid message")
        browser.tabs.selectedSegment = 0
        browser.update(entries: [a, b, link, file, opaque, rtf, page, layers], attachedID: nil)
        check(browser.visibleEntries.count == 8, "All lists everything, Figma layers included")
        browser.search.stringValue = "Fixture Board"
        browser.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        check(browser.visibleEntries.map(\.id) == [layers.id], "search finds Figma layers by their file's name")
        browser.search.stringValue = ""
        browser.tabs.selectedSegment = ClipboardBrowserTab.text.rawValue
        browser.update(entries: [a, b, link, file, opaque, rtf, page, layers], attachedID: nil)
        check(browser.columns == 1 && browser.zoom.isHidden && browser.canvas.tiles.allSatisfy { !$0.imageOnly }, "Text uses summary rows without image zoom")
        browser.search.stringValue = "Rich"
        browser.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        check(browser.visibleEntries.map(\.id) == [rtf.id], "Text search includes RTF content")
        let clearButton = (browser.search.cell as! NSSearchFieldCell).cancelButtonCell!
        NSApp.sendAction(clearButton.action!, to: clearButton.target, from: clearButton)
        check(browser.search.stringValue.isEmpty && browser.canvas.tiles.map(\.entry.id) == [a, link, rtf, page].map(\.id),
              "the search's clear button shows every card of the tab again (\(browser.canvas.tiles.count) shown)")
        func commandKey(_ character: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                             characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code)!
        }
        browser.canvas.keyDown(with: commandKey("f", 3, [.command]))
        check(finds == 1, "Command-F from the tiles asks for the search field")
        browser.canvas.keyDown(with: commandKey("/", 44, []))
        check(finds == 2, "and so does the slash alone, as in Gmail")
        browser.canvas.keyDown(with: commandKey("f", 3, []))
        check(finds == 2, "F alone no longer does")
        for (character, code, flags) in [("F", UInt16(3), NSEvent.ModifierFlags.shift), ("f", 3, [.command, .shift]), ("ƒ", 3, [.option]), ("f", 3, [.control]),
                                         ("!", 18, [.shift]), ("1", 18, [.command]), ("2", 19, [.control]), ("<", 43, [.shift]), (",", 43, [.command])] {
            check(ClipboardKeymap.drawer.action(for: commandKey(character, code, flags)) == nil, "\(flags) \(character) is no drawer key")
        }
        check(ClipboardKeymap.drawer.action(for: commandKey("™", 19, [.option])) == .copyFlavor(2), "⌥2 copies flavor 2, never a tab")
        check(ClipboardKeymap.drawer.action(for: commandKey(",", 43, [])) == .settings && ClipboardKeymap.drawer.action(for: commandKey("5", 23, [])) == nil
              && ClipboardKeymap.drawer.action(for: commandKey("4", 21, [])) == nil
              && ClipboardKeymap.drawer.action(for: commandKey("à", 29, [])) == .tab(.all), "\",\" is Settings, 4 and 5 are nothing, and the 0 key is All on any layout")
        for (character, code, flags, key) in [("а", UInt16(3), NSEvent.ModifierFlags.command, ClipboardBrowserAction.find), ("φ", 3, [.command], .find), ("/", 44, [], .find), ("/", 26, [.shift], .find),
                                              (",", 44, [.shift], .settings), (",", 22, [.shift], .settings)] {
            check(ClipboardKeymap.drawer.action(for: commandKey(character, code, flags)) == key, "\(flags) \(character) on key \(code) is \(key)")
        }
        check(ClipboardKeymap.drawer.action(for: commandKey("u", 3, [])) == nil, "Dvorak's u, on the F key's place, is no drawer key")
        check([82, 83, 84, 85].map { ClipboardKeymap.drawer.action(for: commandKey(String($0 - 82), UInt16($0), [])) } == ClipboardBrowserTab.allCases.map { .tab($0) },
              "the keypad's 0–3 choose the tabs")
        opened = nil
        browser.canvas.keyDown(with: commandKey("o", 31, [.option, .command]))
        browser.canvas.keyDown(with: commandKey("o", 31, [.control, .command]))
        check(opened == nil && ClipboardKeymap.drawer.action(for: commandKey("o", 31, [.shift, .command])) == nil, "⌥⌘O, ⌃⌘O and ⇧⌘O do not open Preview from the drawer's cards")
        browser.canvas.keyDown(with: commandKey("o", 31, [.command]))
        check(opened == browser.canvas.selected?.entry.id, "⌘O does")
        deleted = nil
        for (code, flags) in [(UInt16(51), NSEvent.ModifierFlags.option), (51, .shift), (51, .control), (51, [.shift, .command]), (117, .option), (117, .command)] {
            browser.canvas.keyDown(with: commandKey("\u{7F}", code, flags))
        }
        check(deleted == nil, "⌥⌫, ⇧⌫, ⌃⌫, ⇧⌘⌫, ⌥⌦ and ⌘⌦ do not delete from the drawer's cards")
        for (code, flags) in [(UInt16(51), NSEvent.ModifierFlags()), (117, []), (51, .command)] {
            deleted = nil
            browser.canvas.keyDown(with: commandKey("\u{7F}", code, flags))
            check(deleted == browser.canvas.selected?.entry.id, "\(code == 117 ? "⌦" : flags.isEmpty ? "⌫" : "⌘⌫") asks to delete the chosen card")
        }
        browser.search.stringValue = ""
        browser.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        for (character, code, tab) in [("2", UInt16(19), ClipboardBrowserTab.images), ("3", 20, .colors), ("1", 18, .text), ("0", 29, .all)] {
            browser.canvas.keyDown(with: commandKey(character, code, []))
            check(browser.currentTab == tab && browser.tabs.selectedSegment == tab.rawValue, "\(character) from the cards shows \(tab.title)")
        }
        check(ClipboardTileTooltip.groups(.drawer, asker: nil)[1].map { "\($0.0) ← \($0.1)" } == ["Search ← /", "Tabs ← 0–3", "Settings ← ,"], "the card's info lists the drawer's single keys")

        check(ClipboardTileTooltip.delay == 2, "a card's info waits 2 seconds of hovering")
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let card = NSRect(x: 1000, y: 500, width: 400, height: 90)
        let size = NSSize(width: 360, height: 300)
        let beside = NSRect(x: 632, y: 395, width: 360, height: 300)
        let placed = ClipboardTileTooltip.frame(fitting: size, card: card, screen: screen, beside: beside)
        check(placed == beside && !placed.intersects(card), "with room beside the drawer, the info opens there, level with the card")
        let narrow = ClipboardTileTooltip.frame(fitting: size, card: card, screen: screen,
                                                beside: NSRect(x: 0, y: 395, width: 200, height: 300))
        check(!narrow.intersects(card) && narrow.maxY <= card.minY && screen.contains(narrow), "without that room, the info opens just below the card")
        let low = NSRect(x: 1000, y: 40, width: 400, height: 90)
        let raised = ClipboardTileTooltip.frame(fitting: size, card: low, screen: screen, beside: nil)
        check(!raised.intersects(low) && raised.minY >= low.maxY && screen.contains(raised), "near the screen's bottom it opens above the card")
        let edge = NSRect(x: 1300, y: 500, width: 400, height: 90)
        let clamped = ClipboardTileTooltip.frame(fitting: size, card: edge, screen: screen, beside: nil)
        check(screen.contains(clamped) && !clamped.intersects(edge), "it stays on screen beside a card at the screen's edge")
        check(ClipboardCanvas(keymap: .drawer, home: .tiles).acceptsFirstResponder && !ClipboardCanvas(keymap: .window, home: .search).acceptsFirstResponder,
              "cards whose container keeps the keyboard on them take it; where its search keeps it, they refuse it")
        check(browser.canvas.acceptsFirstResponder && !ClipboardBrowserList(keymap: .window, home: .search, tooltips: .none, indexing: .appendedToCount).canvas.acceptsFirstResponder,
              "so the drawer's cards take the keyboard and the window's rows never do")
        let rows = ClipboardCanvas(keymap: .window, home: .search)
        rows.tiles = ["1", "2", "3"].map { ClipboardTile(entry: entry($0), style: .compact, keymap: .window) }
        rows.tiles.forEach(rows.addSubview)
        rows.reconcile(liftedID: nil)
        rows.choose(rows.tiles[2].entry.id)
        check(rows.step(.older, ends: .stop) && rows.selected === rows.tiles[2], "an arrow stops at the last row")
        check(rows.step(.older, ends: .wrap) && rows.selected === rows.tiles[0], "going round from the last row reaches the first")
        check(rows.step(.newer, ends: .wrap) && rows.selected === rows.tiles[2], "and back round to the last")
        check(rows.step(.newer) && rows.selected === rows.tiles[1], "a step stops at the ends unless told to go round")
        print("PASS: \(assertions) browser assertions")
    }
}

private final class PinDropFixture: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow? { nil }
    let draggingSourceOperationMask: NSDragOperation = .move
    var draggingLocation = NSPoint.zero
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any?
    let draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    let springLoadingHighlight: NSSpringLoadingHighlight = .none
    func slideDraggedImage(to screenPoint: NSPoint) {}
    override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
