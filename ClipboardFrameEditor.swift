import AppKit

protocol ClipboardKeyCapture: AnyObject { var capturesEveryKey: Bool { get } }

// Spec: ../../magnet-frame-editor/src/frame-kit.mjs; checks: tests/MagnetFrameTests.swift.
final class ClipboardFrameEditor {
    static let shared = ClipboardFrameEditor()

    struct Target {
        weak var source: NSView?
        let anchors: [ClipboardTipAnchor]
        let instance: ClipboardTipInstance
    }
    struct Step {
        let before: MagnetFrameStyles
        let after: MagnetFrameStyles
        let what: String
    }

    private(set) var overlay: ClipboardFrameEditorView?
    private(set) var target: Target?
    private(set) var done: [Step] = []
    private(set) var undone: [Step] = []
    private(set) var status = ""
    var refreshTips: () -> Void = { ClipboardShortcutTips.shared.refresh() }
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?

    var isOpen: Bool { overlay != nil }
    var store: ClipboardTipFrameStore { ClipboardTipFrames.store }
    var frame: MagnetFrame { target.map { store.frame(for: $0.instance) } ?? MagnetFrames.defaultFrame() }
    var overrideNames: [String] { target.flatMap { store.styles.overrides[$0.instance.id]?.names } ?? [] }

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = event.window ?? NSApp.keyWindow, window.isKeyWindow else { return event }
            return self.handle(event, in: window) ? nil : event
        }
    }

    static func isToggle(_ event: NSEvent) -> Bool { event.keyCode == 3 && event.chordModifiers == [.shift, .option] }
    func claims(_ event: NSEvent) -> Bool {
        (Self.isToggle(event) && !Self.yields(in: event.window ?? NSApp.keyWindow)) || (isOpen && (event.window == nil || event.window === overlay?.window))
    }
    static func yields(in window: NSWindow?) -> Bool { (window?.firstResponder as? ClipboardKeyCapture)?.capturesEveryKey == true }

    func handle(_ event: NSEvent, in window: NSWindow) -> Bool {
        if Self.isToggle(event) {
            guard ClipboardShortcutTips.shared.registeredWindows.contains(where: { $0 === window }), !Self.yields(in: window) else { return false }
            if isOpen { close() } else { _ = open(in: window) }
            return true
        }
        guard let overlay, overlay.window === window else { return false }
        if event.keyCode == 53 { if !overlay.cancelGesture() { close() }; return true }
        guard !overlay.isBusy else { say("Finish the drag first."); return true }
        let chord = event.chordModifiers, key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (chord, key, event.keyCode) {
        case ([.command], "z", _): step(undo: true)
        case ([.command, .shift], "z", _): step(undo: false)
        case ([.shift], "r", _): redefine()
        case ([.shift], "x", _): reset()
        case ([], "0", _): builtIn()
        case ([], "d", _): defaultOrder()
        case ([], _, 48): retarget(by: 1)
        case ([.shift], _, 48): retarget(by: -1)
        case ([], _, _) where Int(key).flatMap(MagnetFrameStyling.Preset.init(rawValue:)) != nil:
            preset(MagnetFrameStyling.Preset(rawValue: Int(key)!)!)
        default: break
        }
        return true
    }

    @discardableResult
    func open(in window: NSWindow) -> Bool {
        guard !isOpen, let content = window.contentView, let target = Self.target(in: window) else { NSSound.beep(); return false }
        self.target = target
        let view = ClipboardFrameEditorView(frame: content.bounds, editor: self)
        content.addSubview(view, positioned: .above, relativeTo: nil)
        overlay = view
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            self?.close()
        }
        say("Editing \(target.instance.kind.name.lowercased()): ⇧⌥F or Esc to finish.")
        return true
    }

    func close() {
        overlay?.removeFromSuperview()
        overlay = nil
        target = nil
        resignObserver.map(NotificationCenter.default.removeObserver)
        resignObserver = nil
        refreshTips()
    }

    static func target(in window: NSWindow, after current: NSView? = nil, by delta: Int = 1) -> Target? {
        guard let content = window.contentView else { return nil }
        let sources = ClipboardShortcutTips.sources(in: content).filter { !$0.shortcutTips.isEmpty && !($0 is ClipboardFrameEditorButton) }
        let pick: ClipboardTipSource?
        if let current, let index = sources.firstIndex(where: { $0 === current }) {
            pick = sources[(index + delta + sources.count) % sources.count]
        } else {
            let hovered = ClipboardShortcutTips.shared.hoveredSource as? ClipboardTipSource
            var responder = window.firstResponder as? NSView
            while let view = responder, !(view is ClipboardTipSource) { responder = view.superview }
            pick = [hovered, responder as? ClipboardTipSource].compactMap { $0 }.first { source in sources.contains { $0 === source } } ?? sources.first
        }
        guard let source = pick else { return nil }
        let anchors = source.tipsShareRow ? source.shortcutTips : Array((source.hoverTips.isEmpty ? source.shortcutTips : source.hoverTips).prefix(1))
        guard let first = anchors.first else { return nil }
        return Target(source: source, anchors: anchors, instance: ClipboardTipInstance(kind: source.tipKind, key: source.tipsShareRow ? "row" : first.key.shown))
    }

    func retarget(by delta: Int) {
        guard let window = overlay?.window, let next = Self.target(in: window, after: target?.source, by: delta) else { return }
        target = next
        say("Editing \(next.instance.kind.name.lowercased()) · \(next.anchors.map(\.key.shown).joined(separator: " "))")
    }

    func edit(_ change: (MagnetFrame) -> MagnetFrame, what: String) {
        guard let target else { return }
        let kind = target.instance.kind
        commit(MagnetFrameStyling.withFrame(store.styles, change(frame), target.instance.styled, builtIn: kind.builtIn), what: what)
    }

    func preset(_ preset: MagnetFrameStyling.Preset) { edit(preset.apply, what: "Preset: \(preset.label)") }

    func builtIn() {
        guard let target else { return }
        commit(MagnetFrameStyling.withoutFrame(store.styles, target.instance.styled), what: "\(target.instance.kind.name): built-in placement")
    }

    func defaultOrder() {
        guard let kind = target?.instance.kind else { return }
        edit({ var f = $0; f.order = MagnetFrames.parseOrder(kind.builtInOrder.map(\.rawValue)); return f }, what: "Default order")
    }

    func redefine() {
        guard let target, !overrideNames.isEmpty else { return say("This one has no overrides to make the default.") }
        let others = store.styles.overrides.keys.map(ClipboardTipInstance.styled(id:))
        commit(MagnetFrameStyling.redefineType(store.styles, target.instance.styled, others, builtIn: target.instance.kind.builtIn),
               what: "Redefined \(target.instance.kind.name.lowercased()) from this one")
    }

    func reset() {
        guard let target, !overrideNames.isEmpty else { return say("This one already follows its kind.") }
        commit(MagnetFrameStyling.resetInstance(store.styles, target.instance.styled), what: "Reset this one to \(target.instance.kind.name.lowercased())")
    }

    func commit(_ after: MagnetFrameStyles, what: String) {
        guard after != store.styles else { return redraw() }
        done.append(Step(before: store.styles, after: after, what: what))
        undone.removeAll()
        keep(after)
        say("\(what). Undo with ⌘Z.")
    }

    func step(undo: Bool) {
        guard let last = undo ? done.popLast() : undone.popLast() else { return say("Nothing to \(undo ? "undo" : "redo").") }
        if undo { undone.append(last) } else { done.append(last) }
        keep(undo ? last.before : last.after)
        say("\(undo ? "Undid" : "Redid"): \(last.what).")
    }

    private func keep(_ styles: MagnetFrameStyles) {
        store.save(styles)
        refreshTips()
        redraw()
    }

    func say(_ text: String) {
        status = text
        redraw()
    }

    func redraw() {
        overlay?.needsDisplay = true
        overlay?.panel.update(self)
    }
}
