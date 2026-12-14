import AppKit
import QuickLookUI

// Behavior: tests/HistoryTests.swift paletteQuickLookChecks.
final class ClipboardPaletteQuickLook: NSObject, NSWindowDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private struct Selection {
        let id: UUID
        let urls: [URL]
    }
    private var selection: Selection?
    private var observers: [NSObjectProtocol] = []
    private weak var keyboardOwner: NSWindow?

    init(owner: NSWindow) {
        keyboardOwner = owner
        super.init()
        owner.delegate = self
    }
    var onAppLeft: (() -> Void)?

    var panel: NSPanel { QLPreviewPanel.shared() }

    private let isolated = ClipboardKeyboardPanel.isIsolatedTestRun
    var entryID: UUID? { selection?.id }
    var holdsKeyboard: Bool { selection != nil && QLPreviewPanel.sharedPreviewPanelExists() && panel.isKeyWindow }

    func show(entry: ClipboardEntry, urls: [URL], screen: NSScreen) {
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { hide(); return }
        let sameEntry = selection?.id == entry.id
        selection = Selection(id: entry.id, urls: urls)
        if observers.isEmpty { observe(panel) }
        panel.becomesKeyOnlyIfNeeded = true
        if isolated { return }
        panel.hidesOnDeactivate = false
        panel.collectionBehavior.insert(.fullScreenAuxiliary)
        if !panel.isVisible, !panel.frame.intersects(screen.visibleFrame) {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - panel.frame.width / 2,
                                         y: screen.visibleFrame.midY - panel.frame.height / 2))
        }
        if !panel.isVisible {
            // The Palette is nonactivating. Give the native panel a real key window
            // without changing the app's accessory policy.
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
        panel.updateController()
        guard panel.currentController as AnyObject? === self else { selection = nil; return }
        panel.reloadData()
        if !sameEntry || panel.currentPreviewItemIndex >= urls.count { panel.currentPreviewItemIndex = 0 }
    }

    func hide(returningKeyboard: Bool = true) {
        guard selection != nil else { return }
        let heldKeyboard = holdsKeyboard
        selection = nil
        guard !isolated, let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible { panel.orderOut(nil) }
        panel.updateController()
        if returningKeyboard, heldKeyboard, let owner = keyboardOwner, owner.isVisible { owner.makeKey() }
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { selection != nil }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    // AppKit sends didResignKey before the incoming window becomes key.
    func checkFocusAfterTransfer() {
        guard let id = entryID else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.entryID == id, self.keyboardOwner?.isKeyWindow != true,
                  !self.holdsKeyboard else { return }
            self.onAppLeft?()
        }
    }

    private func observe(_ panel: NSPanel) {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: nil) { [weak self] _ in
            self?.hide()
        })
        observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: nil) { [weak self] _ in
            self?.checkFocusAfterTransfer()
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { selection?.urls.count ?? 0 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard let urls = selection?.urls, urls.indices.contains(index) else { return nil }
        return urls[index] as NSURL
    }
}
