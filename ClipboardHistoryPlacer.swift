import AppKit

final class ClipboardHistoryPlacer {
    private let panel: NSWindow
    private let view: ClipboardHistoryView
    private let defaults: UserDefaults?
    private(set) var placement: ClipboardHistoryPlacement?
    private var chosenSize: ClipboardHistoryPlacement.Size?
    private enum Gesture { case none, moving(from: NSPoint), resizing(ClipboardResizeHandle, from: NSRect) }
    private var gesture = Gesture.none
    var scale: () -> CGFloat = { 1 }
    var animates: () -> Bool = { !ClipboardWindow.isIsolatedTestRun && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let resetDuration: TimeInterval = 0.2

    init(panel: NSWindow, view: ClipboardHistoryView, defaults: UserDefaults?) {
        self.panel = panel
        self.view = view
        self.defaults = defaults
        placement = ClipboardHistoryPlacement.saved(in: defaults)
        view.dragArea.willDrag = { [weak self] in
            guard let self else { return }
            self.gesture = .moving(from: self.panel.frame.origin)
        }
        view.resizeFrame.onBegin = { [weak self] handle in
            guard let self else { return }
            self.gesture = .resizing(handle, from: self.panel.frame)
        }
        view.resizeFrame.onDrag = { [weak self] delta in self?.resize(by: delta) }
        view.resizeFrame.onEnd = { [weak self] in self?.endResize() }
        if let defaults {
            savedChanged = NotificationCenter.default.addObserver(forName: ClipboardHistoryPlacement.didChange, object: defaults, queue: nil) { [weak self] _ in
                self?.placement = ClipboardHistoryPlacement.saved(in: defaults)
            }
        }
    }
    private var savedChanged: NSObjectProtocol?
    deinit { savedChanged.map(NotificationCenter.default.removeObserver) }

    var isDefault: Bool { placement == nil }

    func minimum(in visible: NSRect) -> NSSize {
        let usable = ClipboardHistoryPlacement.usable(visible), least = view.minimumSize, s = scale()
        return NSSize(width: min(ceil(least.width * s), floor(usable.width)), height: min(ceil(least.height * s), floor(usable.height)))
    }

    func frame(in visible: NSRect, placement: ClipboardHistoryPlacement?) -> NSRect {
        ClipboardHistoryPlacement.frame(in: visible, scale: scale(), defaultSize: ClipboardHistoryLayout.defaultSize,
                                        minimum: view.minimumSize, placement: placement)
    }

    private func savedPlacement(on screen: NSScreen) -> ClipboardHistoryPlacement? {
        placement.flatMap { $0.display == ClipboardHistoryPlacement.identifier(for: screen) ? $0 : nil }
    }

    func place() {
        gesture = .none
        let savedScreen = placement.flatMap { saved in NSScreen.screens.first { ClipboardHistoryPlacement.identifier(for: $0) == saved.display } }
        guard let screen = savedScreen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let applied = savedScreen == nil ? nil : placement
        chosenSize = applied?.size
        apply(frame(in: screen.visibleFrame, placement: applied), display: false)
    }

    func zoomChanged() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        gesture = .none
        let usable = ClipboardHistoryPlacement.usable(screen.visibleFrame)
        var frame = frame(in: screen.visibleFrame, placement: savedPlacement(on: screen))
        frame.origin = NSPoint(x: floor(panel.frame.midX - frame.width / 2), y: floor(panel.frame.maxY - frame.height))
        frame.origin.x = min(max(frame.minX, usable.minX), usable.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, usable.minY), usable.maxY - frame.height)
        apply(frame, display: false)
        view.needsLayout = true
    }

    func rememberMove() {
        guard case .moving(let origin) = gesture, panel.frame.origin != origin else { return }
        gesture = .moving(from: panel.frame.origin)
        save()
    }

    func closing() {
        rememberMove()
        gesture = .none
    }

    private func resize(by delta: NSPoint) {
        guard case .resizing(let handle, let start) = gesture, let screen = panel.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let frame = handle.resized(start, by: delta, minimum: minimum(in: visible), within: ClipboardHistoryPlacement.usable(visible))
        guard frame != panel.frame else { return }
        apply(frame, display: true)
    }

    private func endResize() {
        guard case .resizing(_, let start) = gesture else { return }
        gesture = .none
        guard panel.frame != start else { return }
        let s = scale()
        chosenSize = .init(NSSize(width: panel.frame.width / s, height: panel.frame.height / s))
        save()
    }

    func reset() {
        ClipboardHistoryPlacement.reset(in: defaults)
        placement = nil
        chosenSize = nil
        gesture = .none
        guard panel.isVisible, let screen = panel.screen ?? NSScreen.main else { return }
        let target = frame(in: screen.visibleFrame, placement: nil)
        guard animates() else { return apply(target, display: true) }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.resetDuration
            context.allowsImplicitAnimation = true
            panel.animator().setFrame(target, display: true)
        }, completionHandler: { [weak self] in self?.apply(target, display: true) })
    }

    private func save() {
        guard let screen = panel.screen ?? NSScreen.main, let display = ClipboardHistoryPlacement.identifier(for: screen) else { return }
        placement = ClipboardHistoryPlacement(frame: panel.frame, visible: screen.visibleFrame, display: display, size: chosenSize)
        placement?.save(in: defaults)
    }

    private func apply(_ frame: NSRect, display: Bool) {
        if panel.frame != frame { panel.setFrame(frame, display: display) }
        ClipboardZoom.apply(scale(), to: view)
        if display { view.layoutSubtreeIfNeeded() }
    }
}
