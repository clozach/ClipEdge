import AppKit

class ClipboardKeyboardPanel: NSPanel {
    static var isIsolatedTestRun: Bool {
        ProcessInfo.processInfo.environment["CLIPEDGE_TEST_PREVIEW_ROOT"] != nil
    }
    private let isolatesNativeWindow = ClipboardKeyboardPanel.isIsolatedTestRun
    private var fixtureVisible = false
    private var fixtureKey = false
    override var isVisible: Bool { isolatesNativeWindow ? fixtureVisible : super.isVisible }
    override var isKeyWindow: Bool { isolatesNativeWindow ? fixtureKey : super.isKeyWindow }

    override func orderFrontRegardless() {
        if isolatesNativeWindow { fixtureVisible = true } else { super.orderFrontRegardless() }
    }
    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if isolatesNativeWindow {
            fixtureVisible = place != .out
            if !fixtureVisible { fixtureKey = false }
        } else { super.order(place, relativeTo: otherWin) }
    }
    override func orderFront(_ sender: Any?) {
        if isolatesNativeWindow { fixtureVisible = true } else { super.orderFront(sender) }
    }
    override func orderOut(_ sender: Any?) {
        if isolatesNativeWindow { fixtureVisible = false; fixtureKey = false } else { super.orderOut(sender) }
    }
    override func makeKey() {
        if isolatesNativeWindow { fixtureKey = canBecomeKey } else { super.makeKey() }
    }
    override func resignKey() {
        if isolatesNativeWindow { fixtureKey = false } else { super.resignKey() }
    }
    override func makeKeyAndOrderFront(_ sender: Any?) {
        if isolatesNativeWindow { orderFront(sender); makeKey() } else { super.makeKeyAndOrderFront(sender) }
    }

    private static var closing: ObjectIdentifier?
    override var canBecomeKey: Bool { Self.mayBecomeKey(self) }
    override var canBecomeMain: Bool { false }

    static func mayBecomeKey(_ window: NSWindow) -> Bool {
        closing.map { $0 == ObjectIdentifier(window) } ?? true
    }

    static func orderOutReturningKeyboard(_ window: NSWindow) {
        guard window.isKeyWindow else { return window.orderOut(nil) }
        closing = ObjectIdentifier(window)
        window.orderOut(nil)
        DispatchQueue.main.async { closing = nil }
    }
}

final class ClipboardWindow: ClipboardKeyboardPanel {
    // Quick Look looks for its controller in the main window when it takes the keyboard.
    override var canBecomeMain: Bool { delegate is ClipboardPaletteQuickLook }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        ClipboardFieldEditing.perform(event, in: self) || super.performKeyEquivalent(with: event)
    }

    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        let editor = super.fieldEditor(createFlag, for: object)
        if object is NSSearchField { (editor as? NSTextView)?.allowsUndo = true }
        return editor
    }
}

enum ClipboardAppFocus {
    case background
    case front(keyWindow: NSWindow?)

    static func current() -> Self {
        let app = NSApplication.shared
        return app.isActive ? .front(keyWindow: app.keyWindow) : .background
    }
    var isFront: Bool { if case .front = self { return true } else { return false } }
    var keyWindow: NSWindow? { if case .front(let window) = self { return window } else { return nil } }
}

enum ClipboardKeyboardReturn: Equatable {
    case takeBack
    case letGo
    case leave

    enum Going {
        case besideDrawer
        case drawer(clipEdgeInFront: Bool)
        case quickLook(besideOpenDrawer: Bool)
    }

    static func after(_ going: Going, holdingKeyboard: Bool) -> Self {
        guard holdingKeyboard else { return .leave }
        switch going {
        case .besideDrawer: return .takeBack
        case .drawer(let inFront): return inFront ? .takeBack : .letGo
        case .quickLook(let besideOpenDrawer): return besideOpenDrawer ? .takeBack : .letGo
        }
    }
}
