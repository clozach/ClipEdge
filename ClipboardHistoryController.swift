import AppKit

final class ClipboardHistoryController: NSObject {
    static let preferredSize = ClipboardHistoryLayout.defaultSize
    let view: ClipboardHistoryView
    var prepare: () -> ClipboardPaster.Target? = { ClipboardPaster.frontmostTarget() }
    var sendSources = ClipboardSendTo.Sources()
    var openInPreview: (ClipboardEntry, @escaping (Error?) -> Void) -> Void
    var onError: (Error) -> Void = ClipboardErrorAlert.show
    var onShow: (() -> Void)?
    var quickLookShortcut: () -> ClipboardShortcut = { .defaultQuickLook }
    var pickupMagnet: () -> Bool = { true }
    var onAsk: ((ClipboardEntry, ClipboardPreviewAsker) -> Void)?
    var previewAsker: ClipboardPreviewAsker? {
        get { view.list.previewAsker }
        set { view.list.previewAsker = newValue; if isVisible { refreshFooter() } }
    }
    private let store: ClipboardStore
    private let paster: ClipboardPaster
    private let materializer: ClipboardMaterializer
    private let panel: NSPanel
    let placer: ClipboardHistoryPlacer
    private enum Armed: Equatable { case none, row(UUID), marks([UUID]) }
    private enum Mode { case hidden, browsing(Armed), sending(ClipboardEntry) }
    private var mode = Mode.hidden { didSet { view.canvas.refreshArming() } }
    private var returnTarget: ClipboardPaster.Target?
    private var observers: [NSObjectProtocol] = []
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    let quickLookPreview: ClipboardPaletteQuickLook

    var isVisible: Bool { if case .hidden = mode { return false }; return true }
    var isSending: Bool { if case .sending = mode { return true }; return false }
    var selectedEntry: ClipboardEntry? { view.canvas.selected?.entry }
    var visibleEntries: [ClipboardEntry] { view.list.visibleEntries }
    var frame: NSRect { panel.frame }
    var holdsKeyboard: Bool { isVisible && panel.isKeyWindow }

    init(store: ClipboardStore, paster: ClipboardPaster, previewService: ClipboardPreviewService, panel suppliedPanel: NSPanel? = nil,
         keymap: ClipboardKeymap = .window, positionDefaults: UserDefaults? = nil) {
        view = ClipboardHistoryView(frame: NSRect(origin: .zero, size: Self.preferredSize), keymap: keymap)
        self.store = store
        self.paster = paster
        materializer = previewService.materializer
        openInPreview = previewService.openInPreview
        panel = suppliedPanel ?? ClipboardWindow(contentRect: NSRect(origin: .zero, size: Self.preferredSize),
                                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        quickLookPreview = ClipboardPaletteQuickLook(owner: panel)
        placer = ClipboardHistoryPlacer(panel: panel, view: view, defaults: positionDefaults)
        super.init()
        placer.scale = { [weak self] in self?.sizes().textScale ?? 1 }
        panel.title = "ClipEdge History"
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovable = true
        panel.contentView = view
        ClipboardShortcutTips.shared.register(panel)
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: nil) { [weak self] _ in
            self?.placer.rememberMove()
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: nil) { [weak self] _ in
            if self?.isVisible == true { self?.placer.place() }
        })
        configureActions()
        observers.append(NotificationCenter.default.addObserver(forName: ClipboardStore.didChange, object: store, queue: nil) { [weak self] _ in
            self?.reload()
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: nil) { [weak self] _ in
            guard let self else { return }
            if self.quickLookPreview.entryID == nil { self.close() }
            else { self.quickLookPreview.checkFocusAfterTransfer() }
        })
        quickLookPreview.onAppLeft = { [weak self] in self?.close() }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, self.isVisible, self.quickLookPreview.entryID != nil,
                  event.window !== self.quickLookPreview.panel else { return event }
            self.quickLookPreview.hide()
            return event.window === self.panel ? nil : event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKey(event) == true ? nil : event
        }
    }
    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
    }

    func hotKeyPressed() {
        switch mode {
        case .hidden: show()
        case .browsing: disarm(); view.canvas.step(.older, ends: .wrap)
        case .sending: view.sendTo.move(1, ends: .wrap)
        }
    }

    func show() {
        onShow?()
        store.cancelStaging()
        returnTarget = prepare()
        mode = .browsing(.none)
        view.startOnFront()
        view.showCard()
        refreshFooter()
        view.list.startFresh(.all, undo: panel.undoManager)
        view.list.thumbnailScale = sizes().thumbnailScale
        placer.place()
        panel.makeKeyAndOrderFront(nil)
        view.list.focusHome(in: panel)
    }

    func close() {
        guard isVisible else { return }
        quickLookPreview.hide(returningKeyboard: false)
        view.card.show(nil)
        placer.closing()
        mode = .hidden
        view.raw.show(nil)
        ClipboardWindow.orderOutReturningKeyboard(panel)
    }

    var sizes: () -> ClipboardSizes = { .standard }

    func applySizes() {
        view.list.thumbnailScale = sizes().thumbnailScale
        if isVisible { placer.zoomChanged() }
    }

    var isAtDefaultPlacement: Bool { placer.isDefault }
    func resetPlacement() { placer.reset() }
    var minimumFrameSize: NSSize? { (panel.screen ?? NSScreen.main).map { placer.minimum(in: $0.visibleFrame) } }

    static func frame(in visible: NSRect, scale: CGFloat = 1) -> NSRect {
        ClipboardHistoryPlacement.frame(in: visible, scale: scale, defaultSize: preferredSize)
    }

    func quickLook(or fallback: () -> Void) {
        guard isVisible else { fallback(); return }
        guard case .browsing = mode else { return }
        if quickLookPreview.entryID != nil { quickLookPreview.hide(); return }
        disarm()
        showQuickLook()
    }

    private func showQuickLook() {
        guard let entry = selectedEntry, let screen = panel.screen ?? NSScreen.main else {
            quickLookPreview.hide()
            return
        }
        ClipboardTileTooltip.shared.hide()
        do {
            quickLookPreview.show(entry: entry, urls: try materializer.urls(for: entry), screen: screen)
        } catch {
            quickLookPreview.hide()
            onError(error)
        }
    }

    private func followSelection() {
        guard let shown = quickLookPreview.entryID, shown != selectedEntry?.id else { return }
        showQuickLook()
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard isVisible, panel.isKeyWindow || quickLookPreview.holdsKeyboard,
              !ClipboardFrameEditor.shared.claims(event) else { return false }
        // Leave the configured chord to ClipboardHotKey whichever monitor runs first.
        let shortcut = quickLookShortcut()
        if event.keyCode == shortcut.keyCode, event.chordModifiers == shortcut.modifiers { return false }
        if quickLookPreview.entryID != nil {
            if event.chordModifiers.isEmpty {
                if event.keyCode == 53 || event.keyCode == 49 {
                    quickLookPreview.hide()
                    return true
                }
                if let action = view.keymap.action(for: event), action.step(columns: view.canvas.columns) != nil {
                    view.canvas.step(action, ends: .wrap)
                    return true
                }
            }
            if Self.isTyping(event) || view.keymap.action(for: event) != nil { quickLookPreview.hide() }
        }
        if view.publishControl.handleKey(event) { return true }
        guard case .browsing = mode else { return false }
        if view.showsCard, !view.showsRawData, let reader = view.card.reader,
           let handled = reader.handle(event, history: view.search) {
            disarm()
            return handled
        }
        if view.showsRawData, view.raw.handleEditingKey(event) { disarm(); return true }
        if view.raw.holdsKeyboard, ClipboardRawDataView.isTextNavigation(event) { disarm(); return false }
        if view.list.handleKey(event, in: panel, heard: { action in
            if action != .delete && action != .escape { disarm() }
        }) { return true }
        if view.raw.holdsKeyboard, Self.isTyping(event) { view.returnKeyboardFromRaw() }
        return false
    }

    static func isTyping(_ event: NSEvent) -> Bool {
        guard event.chordModifiers.isDisjoint(with: [.command, .control]) else { return false }
        if event.keyCode == 51 { return true }
        guard let scalar = event.characters?.unicodeScalars.first else { return false }
        return !CharacterSet.controlCharacters.contains(scalar) && !(0xF700...0xF8FF).contains(scalar.value)
    }

    private func perform(_ action: ClipboardBrowserAction, on entry: ClipboardEntry?) -> Bool {
        switch action {
        case .newer, .older, .previousRow, .nextRow:
            view.canvas.step(action)
        case .escape: escape()
        case .flip:
            guard view.showsCard || view.showsColorGridAlone, entry != nil || view.flip.side == .back else { NSSound.beep(); return true }
            turnCard(to: view.flip.side.other)
        case .copyFlavor(let number):
            guard view.showsRawData else { return false }
            if !view.raw.copyFlavor(number: number) { NSSound.beep() }
        case .selectRawText:
            guard view.showsRawData else { return false }
            if !view.raw.selectNextText() { NSSound.beep() }
            refreshHint()
        case .pageUp, .pageDown:
            guard view.showsRawData else { return false }
            view.raw.page(action == .pageUp ? .up : .down)
        case .ignore: break
        case .find, .tab, .pinsOnly, .togglePin, .toggleUrgency, .selecting, .markAll, .extendNewer, .extendOlder: return false
        case .ask:
            guard let previewAsker else { return true }
            guard let entry else { NSSound.beep(); return true }
            close()
            onAsk?(entry, previewAsker)
        case .primary, .plainPaste, .pickUp, .sendTo, .open, .delete:
            guard let entry else { NSSound.beep(); return true }
            switch action {
            case .primary: paste(entry, plain: false)
            case .plainPaste: paste(entry, plain: true)
            case .pickUp: pickUp(entry)
            case .sendTo: beginSendTo(entry)
            case .open: open(entry)
            default: requestDelete(entry)
            }
        case .quickLook, .settings: return false
        }
        return true
    }

    private func configureActions() {
        view.list.onFilterChange = { [weak self] change in
            switch change {
            case .query: self?.queryChanged()
            case .tab, .pins: self?.reload()
            }
        }
        view.canvas.armed = { [weak self] in self?.armedRow }
        view.canvas.onSelect = { [weak self] entry in
            self?.view.showEntry(entry)
            self?.followSelection()
            self?.disarmUnlessChosen()
        }
        view.raw.copier = { [weak self] part in self?.store.copy(part) ?? false }
        view.raw.onKeyboardChange = { [weak self] in self?.refreshHint() }
        view.flipMagnet.onPress = { [weak self] in
            guard let self else { return }
            _ = self.view.list.answer(.flip, on: self.selectedEntry)
        }
        view.list.perform = { [weak self] action, entry in self?.perform(action, on: entry) ?? false }
        view.list.onMarkingChange = { [weak self] in self?.markingChanged() }
        view.list.performOnMarks = { [weak self] action, marked in self?.performOnMarks(action, marked) ?? false }
        view.canvas.bindPins(to: store)
        view.list.storageReport = { [weak self] in self?.store.storageReport }
        view.selectionPanel.onAction = { [weak self] action in
            guard let self else { return }
            _ = self.view.list.answer(action, on: self.selectedEntry)
        }
        view.sendTo.onBack = { [weak self] in self?.endSendTo() }
        view.sendTo.onSend = { [weak self] target in self?.send(to: target) }
    }

    private static let footerActions: [(ClipboardBrowserAction, String, (String) -> String)] = [
        (.primary, "Paste", { "Paste the selected item where you were (\($0))" }),
        (.plainPaste, "Plain text", { "Paste as plain text (\($0))" }),
        (.pickUp, "Copy", { "Put it on the clipboard without pasting (\($0)). With cursor magnets on for the window, it rides the cursor until you paste." }),
        (.sendTo, "Send to", { "Open it in an app, or paste it into a running app (\($0))" }),
        (.open, "Open in Preview", { "Open in the Preview app (\($0))" }),
        (.flip, "Raw data", { "\(ClipboardFlipButton.help(for: .front)) (\($0))" }),
        (.delete, "Delete", { "Delete permanently: press \($0) twice" }),
        (.ask, "Ask for a preview", { "Write a brief for a better preview of this kind of copy into the vault (\($0))" })
    ]

    private func refreshFooter() {
        if isSending {
            view.footer.items = [
                .init(title: ClipboardKeyedTitle(name: "Send", key: ClipboardKeyLabel(shown: "⏎", spoken: "Return")), help: "Send to the selected app (Return)") { [weak self] in
                    if let target = self?.view.sendTo.selected { self?.send(to: target) }
                },
                .init(title: ClipboardKeyedTitle(name: "Back", key: ClipboardKeyLabel(shown: "←", spoken: "Left Arrow")), help: "Back to the clipboard history (Left Arrow)") { [weak self] in self?.endSendTo() }
            ]
            view.footer.hint = .key(ClipboardKeyLabel(shown: "↑", spoken: "Up Arrow")) + " " + .key(ClipboardKeyLabel(shown: "↓", spoken: "Down Arrow")) + " choose  ·  type a name to jump"
            return
        }
        if view.list.marking.isOn {
            view.footer.items = []
            refreshHint()
            return
        }
        let keymap = view.keymap
        let side = view.flip.side
        view.footer.items = Self.footerActions.compactMap { action, name, help in
            guard action != .ask || previewAsker != nil, let spoken = keymap.spoken(action) else { return nil }
            let turned = action == .flip && side == .back
            return .init(title: keymap.keyed(turned ? ClipboardFlipButton.name(for: side) : name, action),
                         help: turned ? "\(ClipboardFlipButton.help(for: side)) (\(spoken))" : help(spoken)) { [weak self] in
                guard let self else { return }
                _ = self.view.list.answer(action, on: self.selectedEntry)
            }
        }
        refreshHint()
    }

    private func refreshHint() {
        guard isVisible, !isSending else { return }
        let keymap = view.keymap, marking = view.list.marking.isOn
        let reading: [ClipboardHint?] = view.showsRawData && !marking
            ? [keymap.key(.selectRawText).map { .key($0) + " selects text" },
               keymap.key(.pageUp).flatMap { up in keymap.key(.pageDown).map { .key(up) + " " + .key($0) + " scroll" } }] : []
        let older = ClipboardKeyLabel(shown: ClipboardShortcut.history.displayString, spoken: ClipboardShortcut.history.accessibilityDescription)
        let lead: [ClipboardHint] = marking
            ? [(keymap.key(.primary).map { .key($0) + " or click" } ?? "click") + " selects", keymap.key(.markAll).map { .key($0) + " all" }].compactMap { $0 }
            : [.key(older) + " older"] + reading.compactMap { $0 }
        view.footer.hint = .joined(lead, separator: "  ·  ")
    }

    private func reload(selectFirst: Bool = false) {
        guard isVisible else { return }
        view.update(entries: store.entries)
        if selectFirst, let first = view.canvas.tiles.first { view.canvas.choose(first.entry.id) }
        followSelection()
        disarmUnlessChosen()
        if case .sending(let entry) = mode, !view.canvas.tiles.contains(where: { $0.entry === entry }) { endSendTo() }
        refreshHint()
    }

    private func queryChanged() {
        disarm()
        reload(selectFirst: true)
    }

    private func escape() {
        if isArmed { disarm() }
        else if view.raw.holdsKeyboard { view.returnKeyboardFromRaw(); refreshHint() }
        else if view.showsRawData { turnCard(to: .front) }
        else if view.list.endMarking() {}
        else if !view.list.clearSearch(undo: panel.undoManager) { close() }
    }

    private func turnCard(to side: ClipboardFlipView.Side) {
        view.turnCard(to: side)
        refreshFooter()
    }

    private func markingChanged() {
        let marking = view.list.marking
        switch mode {
        case .browsing(.marks(let asked)) where asked != view.list.markedEntries.map(\.id): mode = .browsing(.none)
        case .browsing(.row) where marking.isOn: mode = .browsing(.none)
        default: break
        }
        if marking.isOn { endSendTo() }
        refreshSide()
        refreshFooter()
    }

    private func refreshSide() {
        guard case .browsing(let armed) = mode else { return }
        let marked = view.list.markedEntries
        guard !marked.isEmpty else { view.showCard(); return }
        var reasons = ClipboardBulkActions.reasons(ClipboardSelectionPanel.catalog, marked)
        for action in ClipboardSelectionPanel.catalog where reasons[action] == nil { reasons[action] = ownReason(action) }
        let asking: Bool = { if case .marks = armed { return true }; return false }()
        view.showSelection(.init(count: marked.count, titles: marked.map(\.title), everyShownMarked: view.list.everyShownMarked,
                                 askingToDelete: asking, unavailable: reasons))
    }

    private func unavailable(_ action: ClipboardBrowserAction, _ marked: [ClipboardEntry]) -> String? {
        ClipboardBulkActions.unavailable(action, marked) ?? ownReason(action)
    }
    private func ownReason(_ action: ClipboardBrowserAction) -> String? {
        action == .plainPaste && returnTarget == nil ? "There is no app to paste into: the window opened over ClipEdge itself." : nil
    }

    private func performOnMarks(_ action: ClipboardBrowserAction, _ marked: [ClipboardEntry]) -> Bool {
        guard unavailable(action, marked) == nil else { NSSound.beep(); return true }
        switch action {
        case .pickUp:
            view.list.endMarking()
            close()
            ClipboardBulkActions.copy(marked, to: store)
        case .plainPaste:
            let target = returnTarget, text = ClipboardBulkActions.text(marked)
            view.list.endMarking()
            close()
            paster.pasteText(text, into: target)
        case .open:
            close()
            ClipboardBulkActions.open(marked, with: openInPreview) { [weak self] error in self?.onError(error) }
        case .delete: requestDelete(marked)
        default: return false
        }
        return true
    }

    private func paste(_ entry: ClipboardEntry, plain: Bool) {
        let target = returnTarget
        close()
        paster.paste(entry, into: target, plain: plain)
    }

    private func pickUp(_ entry: ClipboardEntry) {
        close()
        ClipboardPickup.pick(entry, from: .window, showsMagnet: pickupMagnet(), store: store)
    }

    private func open(_ entry: ClipboardEntry) {
        close()
        openInPreview(entry) { [weak self] error in if let error { self?.onError(error) } }
    }

    private func beginSendTo(_ entry: ClipboardEntry) {
        guard let targets = ClipboardSendTo.targets(for: entry, materializer: materializer, sources: sendSources) else { NSSound.beep(); return }
        mode = .sending(entry)
        view.showSendTo(targets)
        refreshFooter()
        panel.makeFirstResponder(view.sendTo)
    }

    private func endSendTo() {
        guard isSending else { return }
        mode = .browsing(.none)
        refreshSide()
        refreshFooter()
        view.list.focusHome(in: panel)
    }

    private func send(to target: ClipboardSendTarget) {
        guard case .sending(let entry) = mode else { return }
        close()
        ClipboardSendTo.send(entry, to: target, paster: paster, sources: sendSources) { [weak self] error in self?.onError(error) }
    }

    private var isArmed: Bool { if case .browsing(let armed) = mode { return armed != .none }; return false }
    var isAskingToDeleteMarks: Bool { if case .browsing(.marks) = mode { return true }; return false }
    private var armedRow: UUID? { if case .browsing(.row(let id)) = mode { return id }; return nil }

    private func disarmUnlessChosen() {
        if let row = armedRow, row != view.canvas.selectedID { disarm() }
    }

    private func disarm() {
        guard isArmed else { return }
        mode = .browsing(.none)
        refreshSide()
        refreshHint()
    }

    private func requestDelete(_ entry: ClipboardEntry) {
        guard case .browsing(.row(entry.id)) = mode else {
            mode = .browsing(.row(entry.id))
            refreshHint()
            return
        }
        mode = .browsing(.none)
        ClipboardDeletion.remove(entry, from: store, choosingIn: view.canvas, failed: onError)
        refreshHint()
    }

    private func requestDelete(_ marked: [ClipboardEntry]) {
        let ids = marked.map(\.id)
        guard case .browsing(.marks(let asked)) = mode, asked == ids else {
            mode = .browsing(.marks(ids))
            refreshSide()
            refreshHint()
            return
        }
        mode = .browsing(.none)
        ClipboardDeletion.remove(marked, from: store, choosingIn: view.canvas, failed: onError)
        view.list.endMarking()
        refreshSide()
        refreshHint()
    }
}
