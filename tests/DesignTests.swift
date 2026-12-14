import AppKit

@main enum DesignTests {
    static var assertions = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    static func key(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], _ characters: String = "", repeating: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: repeating, keyCode: code)!
    }
    static func resolved(_ color: NSColor, _ appearance: NSAppearance.Name) -> NSColor {
        var resolved = color
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance { resolved = color.usingColorSpace(.deviceRGB)! }
        return resolved
    }
    final class Target: NSObject {
        var presses = 0
        @objc func pressed() { presses += 1 }
    }

    static func main() {
        _ = NSApplication.shared
        testNumbers()
        testGeometry()
        testStates()
        testKeyboardAndVoiceOver()
        testCommandNeedsLetGo()
        print("PASS: \(assertions) design assertions; buttons drawn off screen, made-up key events")
    }

    static func testNumbers() {
        check([ClipboardDesign.Gap.label, ClipboardDesign.Gap.tip, ClipboardDesign.Gap.caption, ClipboardDesign.Gap.related, ClipboardDesign.Gap.separate] == [2, 3, 4, 8, 16],
              "three relationships, three gaps: attached 2–4, related 8, separate 16")
        check(ClipboardDesign.Height.control == 22 && ClipboardDesign.Height.tip == 16 && ClipboardDesign.Height.tabBar == 28, "controls 22, tips 16, tabs 28")
        check(ClipboardDesign.Radius.concentric(outer: 10, inset: 4) == 6 && ClipboardDesign.Radius.concentric(outer: 10, inset: 12) == 4,
              "corners are concentric, never under 4")
        check(ClipboardDesign.Padding.button == ClipboardDesign.Radius.control, "a button's content runs to where its corners begin to curve")
        check(ClipboardDesign.Motion.commandHold == 0.4, "⌘ is held 0.4 s before every tip shows")
    }

    static func testGeometry() {
        for name in ["Copy", "Go", "Open in Preview", "🤖"] {
            let button = ClipboardButton(name)
            let words = ceil((name as NSString).size(withAttributes: [.font: button.font!]).width)
            check(button.intrinsicContentSize == NSSize(width: words + 12, height: 22), "\(name): 6 points either side of its words, 22 tall, no minimum width (\(button.intrinsicContentSize))")
            button.sizeToFit()
            check(button.frame.size == button.intrinsicContentSize, "\(name): sizeToFit takes that size")
        }
        let icon = ClipboardButton("", image: ClipboardIcons.delete)
        check(icon.intrinsicContentSize == NSSize(width: 22, height: 22), "an icon alone is a 22-point square")
        let select = ClipboardButton("Select")
        check(select.width(fitting: ["Select", "Done"]) == select.intrinsicContentSize.width, "a button reserves the wider of its names")
        check(ClipboardButton("Copy").font?.pointSize == 13, "buttons speak in 13-point words")
    }

    static func testStates() {
        let button = ClipboardButton("Copy")
        func alpha(_ appearance: NSAppearance.Name, _ of: ClipboardButton? = nil) -> CGFloat {
            (resolved((of ?? button).groundColor, appearance).alphaComponent * 100).rounded() / 100
        }
        check(alpha(.aqua) == 0.07 && alpha(.darkAqua) == 0.12, "at rest the ground is the label colour at 7% light, 12% dark")
        button.hover(true)
        check(button.isHovered && alpha(.aqua) == 0.12 && alpha(.darkAqua) == 0.17, "hover adds 5%")
        button.highlight(true)
        check(alpha(.aqua) == 0.17 && alpha(.darkAqua) == 0.22, "pressing adds 10%")
        button.highlight(false)
        button.isEnabled = false
        check(alpha(.aqua) == 0.07 && resolved(button.wordColor, .aqua) == resolved(.tertiaryLabelColor, .aqua), "disabled: no hover ground, quieter words")
        button.hover(false)
        let primary = ClipboardButton("Update", variant: .primary)
        check(resolved(primary.groundColor, .aqua) == resolved(.controlAccentColor, .aqua) && primary.wordColor == .white, "primary: the accent with white words")
        let destructive = ClipboardButton("Delete", variant: .destructive)
        check(destructive.wordColor == .systemRed && alpha(.aqua, destructive) == 0.07, "destructive: red words on the plain ground")
        let toggle = ClipboardButton("Pins only")
        toggle.setButtonType(.pushOnPushOff)
        toggle.state = .on
        check(toggle.isFilled && toggle.wordColor == .white, "a toggle that is on wears the accent")
        check(button.focusRingType != .none && button.focusRingMaskBounds == button.bounds, "the keyboard focus ring follows the button's rounded shape")
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let shown = ClipboardButton("Copy")
            shown.appearance = NSAppearance(named: appearance)
            shown.frame = NSRect(origin: .zero, size: shown.intrinsicContentSize)
            let rep = shown.bitmapImageRepForCachingDisplay(in: shown.bounds)!
            shown.cacheDisplay(in: shown.bounds, to: rep)
            let corner = rep.colorAt(x: 0, y: 0)!.alphaComponent, middle = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh - 3)!.alphaComponent
            check(corner < 0.02 && middle > 0.03, "\(appearance.rawValue): the ground is drawn, with rounded corners (\(corner), \(middle))")
        }
    }

    static func testKeyboardAndVoiceOver() {
        let target = Target()
        let button = ClipboardButton("Copy", shortcut: ClipboardKeyLabel(shown: "⌘C", spoken: "Command-C"), target: target, action: #selector(Target.pressed))
        check(button.isKind(of: NSButton.self) && button.accessibilityLabel() == "Copy, Command-C", "VoiceOver hears AppKit's button, named with its chord (\(button.accessibilityLabel() ?? ""))")
        button.spokenLabel = "Copy the item"
        check(button.accessibilityLabel() == "Copy the item", "a spoken label replaces it where one is given")
        let icon = ClipboardButton("", image: ClipboardIcons.symbol("gearshape", description: "Settings"), shortcut: ClipboardKeyLabel(shown: ",", spoken: "comma"))
        check(icon.accessibilityLabel() == "Settings, comma", "an icon's own description names it (\(icon.accessibilityLabel() ?? ""))")
        button.keyDown(with: key(36))
        button.keyDown(with: key(49, [], " "))
        check(target.presses == 2, "Return and Space press a focused button")
        button.keyDown(with: key(49, [], " ", repeating: true))
        button.keyDown(with: key(36, [.command]))
        check(target.presses == 2, "a held key and a ⌘ chord do not")
        check(button.shortcutTips.map(\.key.shown) == ["⌘C"] && button.name == "Copy" && button.title.isEmpty, "the button shows its name; its chord is a tip")
        button.isEnabled = false
        check(button.shortcutTips.isEmpty, "a disabled button offers no tip")
    }

    static func bindings(_ keymap: ClipboardKeymap) -> [(event: NSEvent, expected: ClipboardBrowserAction?, name: String)] {
        keymap.bindings.compactMap { binding in
            let flags: NSEvent.ModifierFlags
            switch binding.chord.modifiers {
            case .exactly(let own): guard !own.contains(.command) else { return nil }; flags = own.union(.command)
            case .any: flags = [.command]
            }
            let (code, characters): (UInt16, String) = {
                switch binding.chord.key {
                case .code(let code): return (code, "")
                case .character(let character): return (character == "/" ? 44 : character == "," ? 43 : 0, character)
                case .letter(let letter, let position): return (position, letter)
                }
            }()
            let event = key(code, flags, characters)
            let exact = keymap.bindings.first { $0.chord.modifiers == .exactly(flags) && $0.chord.matches(event) }
            return (event, exact?.action, "\(binding.action) on \(characters.isEmpty ? "key \(code)" : characters)")
        }
    }

    static func testCommandNeedsLetGo() {
        for (name, keymap) in [("drawer", ClipboardKeymap.drawer), ("window", .window)] {
            let cases = bindings(keymap)
            check(cases.count > 10, "\(name): every key bound without ⌘ is tried with ⌘ held (\(cases.count))")
            for item in cases {
                check(keymap.action(for: item.event) == item.expected,
                      "\(name): with ⌘ held, \(item.name) does nothing unless ⌘ has its own binding (\(String(describing: keymap.action(for: item.event))))")
            }
        }
        check(ClipboardKeymap.drawer.action(for: key(1, [], "s")) == .selecting && ClipboardKeymap.drawer.action(for: key(1, [.command], "s")) == nil,
              "the drawer's S selects; ⌘S does nothing")
        check(ClipboardKeymap.drawer.action(for: key(123, [.option])) == .newer && ClipboardKeymap.drawer.action(for: key(123, [.command])) == nil,
              "an arrow still takes ⌥ or ⇧, never ⌘")
        check(ClipboardKeymap.drawer.action(for: key(34, [.command], "i")) == .flip, "a chord with its own ⌘ binding still works (⌘I)")
        check(ClipboardKeymap.window.action(for: key(36, [.command])) == .ignore, "the window still swallows ⌘Return")
        let browser = ClipboardBrowserView(frame: NSRect(x: 0, y: 0, width: 380, height: 500))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 500), styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = browser
        window.makeFirstResponder(browser.canvas)
        check(!browser.list.handleKey(key(1, [.command], "s"), in: window), "in the drawer, ⌘S is no list chord")
        browser.canvas.keyDown(with: key(1, [.command], "s"))
        check(!browser.list.marking.isOn, "nor a card chord: selecting stays off")
        browser.canvas.keyDown(with: key(1, [], "s"))
        check(browser.list.marking.isOn, "S, with ⌘ let go, turns it on")
        let send = ClipboardSendToView(frame: NSRect(x: 0, y: 0, width: 260, height: 200))
        var back = 0
        send.onBack = { back += 1 }
        send.keyDown(with: key(53, [.command]))
        send.keyDown(with: key(123, [.command]))
        check(back == 0, "Send to: ⌘Esc and ⌘← do not go back")
        send.keyDown(with: key(123))
        check(back == 1, "← with ⌘ let go does")
    }
}
