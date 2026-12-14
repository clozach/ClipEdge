import AppKit

final class ClipboardPreviewAskWindow: NSWindow {
    let form: ClipboardPreviewAskView
    init(entry: ClipboardEntry, asker: ClipboardPreviewAsker, page: URL?) {
        form = ClipboardPreviewAskView(entry: entry, asker: asker, page: page)
        super.init(contentRect: form.bounds, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
        title = "Ask for a preview · " + ClipboardPreviewBrief.kindTitle(entry.kind)
        isReleasedWhenClosed = false
        contentMinSize = NSSize(width: 480, height: 320)
        contentView = form
        initialFirstResponder = form.editor
        ClipboardShortcutTips.shared.register(self)
        center()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.chordModifiers
        if mods == .command, [36, 76].contains(event.keyCode) {
            if !event.isARepeat {
                if form.editable { form.write() } else { form.open() }
            }
            return true
        }
        if mods == [.option, .command] {
            if ClipboardChord(key: .letter("a", position: 0), modifiers: .exactly(mods)).matches(event), form.editable {
                form.attach(); return true
            }
            if ClipboardChord(key: .letter("c", position: 8), modifiers: .exactly(mods)).matches(event), !form.editable {
                form.copyPrompt(); return true
            }
        }
        if mods == .command && event.keyCode == 13 { performClose(nil); return true }
        if form.editable, let command = ClipboardFieldEditing.command(for: event) {
            let action: Selector
            switch command {
            case .selectAll: action = #selector(NSText.selectAll(_:))
            case .cut: action = #selector(NSText.cut(_:))
            case .copy: action = #selector(NSText.copy(_:))
            case .paste: action = #selector(NSText.paste(_:))
            case .undo, .redo: return super.performKeyEquivalent(with: event)
            }
            if firstResponder?.tryToPerform(action, with: nil) == true { return true }
        }
        return super.performKeyEquivalent(with: event)
    }

    var pasteTarget: ClipboardPaster.Target? {
        guard form.editable, isVisible, attachedSheet == nil else { return nil }
        return .init(localPaste: { [weak self] in
            guard let self, self.isVisible, self.form.editable, self.attachedSheet == nil else { return false }
            self.makeKeyAndOrderFront(nil)
            self.form.focus()
            return self.firstResponder?.tryToPerform(#selector(NSText.paste(_:)), with: nil) == true
        })
    }
}

final class ClipboardPreviewRequests: NSObject, NSWindowDelegate {
    private var windows: [UUID: ClipboardPreviewAskWindow] = [:]
    var page = Bundle.main.url(forResource: "Ask", withExtension: "html", subdirectory: "Ask")

    @discardableResult
    func show(_ entry: ClipboardEntry, asker: ClipboardPreviewAsker) -> ClipboardPreviewAskWindow {
        let window = windows[entry.id] ?? ClipboardPreviewAskWindow(entry: entry, asker: asker, page: page)
        windows[entry.id] = window
        window.delegate = self
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.form.focus()
        return window
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        (sender as? ClipboardPreviewAskWindow)?.form.stage != .saving
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? ClipboardPreviewAskWindow else { return }
        windows.removeValue(forKey: window.form.entry.id)
    }
}
