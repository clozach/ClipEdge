import AppKit

// Spec: design-system.md § Shortcut tips; checks: tests/ShortcutTipTests.swift.
enum ClipboardCommandHold: Equatable {
    case released
    case waiting(since: TimeInterval)
    case held
    case spent

    enum Event: Equatable {
        case flags(NSEvent.ModifierFlags, at: TimeInterval)
        case key
        case click
        case elapsed(at: TimeInterval)
        case sync(NSEvent.ModifierFlags)
    }

    func next(_ event: Event) -> Self {
        switch event {
        case .flags(let flags, let time):
            let chord = flags.chord
            if chord.isEmpty { return .released }
            guard chord == [.command] else { return .spent }
            return self == .released ? .waiting(since: time) : self
        case .key, .click:
            return self == .released ? .released : .spent
        case .elapsed(let time):
            guard case .waiting(let since) = self, time - since >= ClipboardDesign.Motion.commandHold - 0.001 else { return self }
            return .held
        case .sync(let flags):
            return flags.chord.isEmpty ? .released : .spent
        }
    }
}

final class ClipboardShortcutTips {
    static let shared = ClipboardShortcutTips()
    private(set) var hold = ClipboardCommandHold.released
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var after: (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    private struct Registration {
        weak var window: NSWindow?
        let companions: () -> [NSWindow]
    }
    private var registrations: [Registration] = []
    private weak var hovered: NSView?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []

    func register(_ window: NSWindow, companions: @escaping () -> [NSWindow] = { [] }) {
        registrations.removeAll { $0.window == nil || $0.window === window }
        registrations.append(Registration(window: window, companions: companions))
        ClipboardFrameEditor.shared.install()
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.observe(event)
            return event
        }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.apply(.sync(NSEvent.modifierFlags))
                self?.refresh()
            })
        }
    }

    func observe(_ event: NSEvent) {
        switch event.type {
        case .flagsChanged: apply(.flags(event.modifierFlags, at: clock()))
        case .keyDown: apply(.key)
        default: apply(.click)
        }
    }

    func apply(_ event: ClipboardCommandHold.Event) {
        let before = hold
        hold = hold.next(event)
        if case .waiting(let since) = hold, before != hold {
            after(ClipboardDesign.Motion.commandHold) { [weak self] in
                guard let self else { return }
                self.apply(.elapsed(at: max(self.clock(), since + ClipboardDesign.Motion.commandHold)))
            }
        }
        if (before == .held) != (hold == .held) { refresh() }
    }

    func hover(_ source: NSView) {
        let previous = hovered?.window
        hovered = source
        refresh(also: previous)
    }
    func unhover(_ source: NSView) {
        guard hovered === source else { return }
        hovered = nil
        refresh(also: source.window)
    }
    func sourceChanged(_ source: NSView) {
        if hovered === source || hold == .held { refresh() }
    }
    var hoveredSource: NSView? { hovered }
    var registeredWindows: [NSWindow] { registrations.compactMap(\.window) }

    var holdWindows: [NSWindow] {
        guard hold == .held, let key = registrations.compactMap(\.window).first(where: \.isKeyWindow),
              let registration = registrations.first(where: { $0.window === key }) else { return [] }
        return [key] + registration.companions().filter(\.isVisible)
    }

    func allTips(in window: NSWindow) -> [(view: NSView, anchor: ClipboardTipAnchor)] {
        guard let content = window.contentView else { return [] }
        return Self.sources(in: content).flatMap { source in source.shortcutTips.map { (view: source as NSView, anchor: $0) } }
    }

    func shown(in window: NSWindow) -> [(view: NSView, anchor: ClipboardTipAnchor)] {
        if holdWindows.contains(where: { $0 === window }) { return allTips(in: window) }
        guard let source = hovered as? ClipboardTipSource, source.window === window, !source.isHiddenOrHasHiddenAncestor else { return [] }
        return source.hoverTips.map { (view: source as NSView, anchor: $0) }
    }

    static func sources(in view: NSView) -> [ClipboardTipSource] {
        guard !view.isHidden, view.alphaValue > 0.01, !(view is ClipboardTipLayer) else { return [] }
        let own = (view as? ClipboardTipSource).flatMap { $0.visibleRect.isEmpty ? nil : $0 }
        return (own.map { [$0] } ?? []) + view.subviews.flatMap(sources(in:))
    }

    func refresh(also extra: NSWindow? = nil) {
        var windows: [NSWindow] = []
        let candidates = registrations.compactMap(\.window) + showing.compactMap(\.window) + holdWindows + [extra, hovered?.window].compactMap { $0 }
        for window in candidates where !windows.contains(where: { $0 === window }) { windows.append(window) }
        for window in windows { show(shown(in: window), in: window) }
    }
    private struct Showing { weak var window: NSWindow? }
    private var showing: [Showing] = []

    func show(_ anchors: [(view: NSView, anchor: ClipboardTipAnchor)], in window: NSWindow) {
        guard let content = window.contentView else { return }
        let existing = content.subviews.compactMap { $0 as? ClipboardTipLayer }.first
        showing.removeAll { $0.window == nil || $0.window === window }
        guard !anchors.isEmpty else { existing?.removeFromSuperview(); return }
        showing.append(Showing(window: window))
        let layer = existing ?? ClipboardTipLayer()
        if content.subviews.last !== layer { content.addSubview(layer, positioned: .above, relativeTo: nil) }
        layer.frame = content.bounds
        let obstacles = ClipboardTipObstacles.placed(in: layer, from: content)
        layer.show(ClipboardTipSolver.layout(ClipboardTipSolver.requests(anchors, in: layer), room: layer.room, obstacles: obstacles))
        if layer.tips.isEmpty { layer.removeFromSuperview() }
    }

    static func layer(in window: NSWindow) -> ClipboardTipLayer? {
        window.contentView?.subviews.compactMap { $0 as? ClipboardTipLayer }.first
    }
}
