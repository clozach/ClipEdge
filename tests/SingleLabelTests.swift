import AppKit
import ObjectiveC

@main enum SingleLabelTests {
    static var assertions = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        testButtonKeepsItsNameOutOfAppKit()
        testCheckerCatchesADoubledLabel()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        for words in ["Ash", "Beech"] { board.clearContents(); board.setString(words, forType: .string); _ = store.saveNow() }
        store.cancelStaging()
        defer { store.stop() }
        testDrawer(store)
        testPalette(store)
        testSettings(board)
        print("PASS: \(assertions) single label assertions; windows never ordered on screen")
    }

    static func drawsItself(_ object: AnyObject, _ selectors: [Selector]) -> Bool {
        let own: AnyClass = type(of: object)
        var system: AnyClass = own
        while !Bundle(for: system).bundlePath.hasPrefix("/System"), let parent = class_getSuperclass(system) { system = parent }
        return selectors.contains { selector in
            class_respondsToSelector(own, selector) && class_getMethodImplementation(own, selector) != class_getMethodImplementation(system, selector)
        }
    }
    static let viewDrawing = [#selector(NSView.draw(_:))]
    static let cellDrawing = [#selector(NSCell.draw(withFrame:in:)), #selector(NSCell.drawInterior(withFrame:in:)),
                              #selector(NSButtonCell.drawTitle(_:withFrame:in:)), #selector(NSButtonCell.drawImage(_:withFrame:in:)),
                              #selector(NSSegmentedCell.drawSegment(_:inFrame:with:))]

    static func systemText(_ control: NSControl) -> [String] {
        var found: [String] = []
        func note(_ what: String, _ value: String?) { if let value, !value.isEmpty { found.append("\(what) “\(value)”") } }
        if let button = control as? NSButton {
            note("title", button.title)
            note("attributedTitle", button.attributedTitle.string)
            note("alternateTitle", button.alternateTitle)
            if button.image != nil { found.append("image") }
            if button.alternateImage != nil { found.append("alternateImage") }
            note("cell title", button.cell?.title)
        } else if let tabs = control as? NSSegmentedControl {
            for segment in 0..<tabs.segmentCount {
                note("label \(segment)", tabs.label(forSegment: segment))
                if tabs.image(forSegment: segment) != nil { found.append("image \(segment)") }
            }
        } else if let field = control as? NSTextField {
            note("stringValue", field.stringValue)
            note("placeholder", field.placeholderString ?? field.placeholderAttributedString?.string)
        } else if control.cell != nil {
            note("stringValue", control.stringValue)
        }
        return found
    }

    static func doubled(in root: NSView) -> [String] {
        var all: [NSView] = [root]
        var index = 0
        while index < all.count { all += all[index].subviews; index += 1 }
        return all.compactMap { view -> String? in
            guard let control = view as? NSControl else { return nil }
            let custom = drawsItself(control, viewDrawing) || control.cell.map { drawsItself($0, cellDrawing) } == true
            let text = systemText(control)
            return custom && !text.isEmpty ? "\(type(of: control)) draws itself over AppKit's \(text.joined(separator: ", "))" : nil
        }
    }
    static func controls<T: NSView>(_ type: T.Type, in root: NSView) -> [T] {
        var all: [NSView] = [root]
        var index = 0
        while index < all.count { all += all[index].subviews; index += 1 }
        return all.compactMap { $0 as? T }
    }

    static func testButtonKeepsItsNameOutOfAppKit() {
        let picture = ClipboardIcons.symbol("gearshape", description: "Settings")
        let button = ClipboardButton("Copy", image: picture)
        check(button.name == "Copy" && button.picture === picture, "a button keeps its name and picture itself")
        check(button.title.isEmpty && button.attributedTitle.length == 0 && button.image == nil && button.cell?.title == "",
              "AppKit's own title, attributed title and image stay empty")
        button.title = "Paste"
        check(button.name == "Paste" && button.title.isEmpty && button.accessibilityLabel() == "Paste", "setting title names the button, not AppKit")
        button.attributedTitle = NSAttributedString(string: "Open")
        check(button.name == "Open" && button.attributedTitle.length == 0, "so does an attributed title")
        button.image = nil
        check(button.picture == nil && button.image == nil, "and image sets the picture")
        let pin = ClipboardPushpinButton()
        check(pin.title.isEmpty && pin.image == nil, "the pin starts without NSButton's “Button” title (\(pin.title))")
    }

    final class DoubledButton: NSButton {
        override func draw(_ dirtyRect: NSRect) { ("Copy" as NSString).draw(at: .zero, withAttributes: nil) }
    }
    final class DoubledCell: NSSegmentedCell {
        override func drawSegment(_ segment: Int, inFrame frame: NSRect, with controlView: NSView) {}
    }
    static func testCheckerCatchesADoubledLabel() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 40))
        let twice = DoubledButton(frame: .zero)
        twice.title = "Copy"
        let tabs = NSSegmentedControl(labels: ["All", "Text"], trackingMode: .selectOne, target: nil, action: nil)
        tabs.cell = DoubledCell()
        tabs.segmentCount = 2
        tabs.setLabel("All", forSegment: 0)
        let plain = NSButton(title: "Plain", target: nil, action: nil)
        [twice, tabs, plain, ClipboardButton("Copy")].forEach(root.addSubview)
        let found = doubled(in: root)
        check(found.count == 2 && found[0].hasPrefix("DoubledButton") && found[1].hasPrefix("NSSegmentedControl"),
              "the check catches a button and a segment cell drawn over their own labels, and passes AppKit's own (\(found))")
    }

    static func walk(_ root: NSView, _ name: String, expecting: [(String, (NSView) -> Int)]) {
        for (kind, count) in expecting { check(count(root) > 0, "\(name): the walk reaches \(kind)") }
        let found = doubled(in: root)
        check(found.isEmpty, "\(name): no control draws its own text over AppKit's (\(found))")
    }

    static func testDrawer(_ store: ClipboardStore) {
        let magnet = ClipboardMagnetController(panel: FixturePanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), commandClickEnabled: false)
        let drawer = ClipboardDrawerController(store: store, magnetController: magnet,
                                               panel: FixturePanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), defaults: nil)
        defer { drawer.stop() }
        drawer.show(on: NSScreen.main!)
        drawer.browser.layoutSubtreeIfNeeded()
        let root = drawer.browser.window!.contentView!
        walk(root, "drawer", expecting: [("ClipEdge buttons", { controls(ClipboardButton.self, in: $0).count }),
                                         ("the Select button", { controls(ClipboardSelectButton.self, in: $0).count }),
                                         ("the pins", { controls(ClipboardPushpinButton.self, in: $0).count }),
                                         ("the tabs", { controls(ClipboardTabBar.self, in: $0).count })])
    }

    static func testPalette(_ store: ClipboardStore) {
        let panel = FixturePanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 470), styleMask: [], backing: .buffered, defer: true)
        let materializer = ClipboardMaterializer(root: ClipboardMaterializer.defaultRoot.deletingLastPathComponent()
            .appendingPathComponent("ClipEdge-single-label-\(UUID().uuidString)"))
        defer { materializer.removeAll() }
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: ClipboardPreviewService(materializer: materializer), panel: panel)
        history.prepare = { nil }
        history.hotKeyPressed()
        defer { history.close() }
        history.view.layoutSubtreeIfNeeded()
        walk(panel.contentView!, "Palette", expecting: [("ClipEdge buttons", { controls(ClipboardButton.self, in: $0).count }),
                                                        ("the Publish control", { controls(ClipboardPublishControl.self, in: $0).count }),
                                                        ("the tabs", { controls(ClipboardTabBar.self, in: $0).count })])
    }

    static func testSettings(_ board: NSPasteboard) {
        let controller = ClipboardRevealSettingsController(settings: ClipboardRevealSettings(defaults: nil), pasteboard: board)
        walk(controller.window!.contentView!, "Settings", expecting: [("ClipEdge buttons", { controls(ClipboardButton.self, in: $0).count }),
                                                                      ("the shortcut recorders", { controls(ClipboardShortcutRecorder.self, in: $0).count })])
    }
}

private final class FixturePanel: NSPanel {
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
