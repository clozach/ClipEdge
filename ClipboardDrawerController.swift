import AppKit

final class ClipboardDrawerController: NSObject {
    var confirmDeletion: (_ question: String, _ detail: String) -> Bool = ClipboardDrawerController.askByAlert
    var pickupMagnet: () -> Bool = { true }
    let store: ClipboardStore
    let panel: NSPanel
    let browser: ClipboardBrowserView
    let header: ClipboardDrawerHeader
    let previewService = ClipboardPreviewService()
    lazy var openInPreview: (ClipboardEntry, @escaping (Error?) -> Void) -> Void = previewService.openInPreview
    let paster: ClipboardPaster
    let sendToPopover: ClipboardSendToPopover
    var onAsk: ((ClipboardEntry, ClipboardPreviewAsker) -> Void)?
    let selectionPopover: ClipboardSelectionPopover
    var previewAsker: ClipboardPreviewAsker? {
        get { browser.list.previewAsker }
        set { browser.list.previewAsker = newValue }
    }
    var isConfirmingDeletion = false
    let magnetController: ClipboardMagnetController
    private var magnetAnnouncer: ClipboardMagnetAnnouncer?
    var targetScreen: NSScreen?
    var pasteLocation: NSPoint?
    private let glass = ClipboardGlassView(frame: .zero)
    private let defaults: UserDefaults?
    private static let placementKey = "ClipEdgeTabPlacement"
    private(set) var tabPlacement: ClipboardTabPlacement
    var dockLayout: ClipboardDockLayout?
    private enum Visibility { case closed, automatic, command, heldForSettings }
    private var visibility = Visibility.closed
    private var expanded: Bool { visibility != .closed }
    private var availability = ClipboardDrawerAvailability.visibleTab
    private let motion = ClipboardDrawerMotion()
    private var waitsForTabExit = false
    private var lettingGo = false
    private var openedAt: Date?
    private var keyMonitor: Any?
    private let activate: () -> Void
    private let focus: () -> ClipboardAppFocus
    private let returnTo: (NSRunningApplication) -> Void
    private let animationsEnabled: () -> Bool
    private(set) var previousApplication: NSRunningApplication?
    private weak var previousKeyWindow: NSWindow?
    private var interactionPlacement = ClipboardTabPlacement()
    private var interactionOffset = NSPoint.zero
    private var interactionWallOffset = NSPoint.zero
    private var slideStart: CGFloat = 0
    private var resizeStart: CGFloat = ClipboardTabGeometry.defaultBodyWidth
    static let flickSpeed: CGFloat = 400
    static let releaseProjection: CGFloat = 0.15

    var isVisible: Bool { panel.isVisible && expanded }
    var allowsAutomaticHiding: Bool {
        visibility != .command && visibility != .heldForSettings && !motion.isMoving && !isConfirmingDeletion &&
        !sendToPopover.isVisible &&
        !(panel.isKeyWindow && panel.firstResponder === browser.search.currentEditor())
    }
    var onRevealSettings: (() -> Void)?
    var onError: (Error) -> Void = ClipboardErrorAlert.show
    var onShow: (() -> Void)?
    var onVisibilityChange: (() -> Void)?
    var sendSources = ClipboardSendTo.Sources()
    var isInteractingWithTab: Bool { glass.tabControl.isInteracting }
    var tabFrame: NSRect? { availability.tabVisible ? (expanded ? dockLayout?.expandedTabFrame : dockLayout?.tabFrame) : nil }
    var bodyFrame: NSRect? { isVisible ? dockLayout?.bodyFrame : nil }
    var openingFraction: CGFloat { motion.fraction }
    var isAnimating: Bool { motion.isMoving }
    var motionProfiles: (ClipboardDrawerDirection) -> ClipboardDrawerMotionProfile {
        get { motion.profiles }
        set { motion.profiles = newValue }
    }
    var screenFrame: NSRect? { targetScreen?.frame }
    var sizes: () -> ClipboardSizes = { .standard }
    var previewAnchor: ClipboardDrawerPreviewAnchor? {
        guard isVisible, let layout = dockLayout, let screen = targetScreen else { return nil }
        return anchor(beside: layout, on: screen)
    }
    func anchor(beside layout: ClipboardDockLayout, on screen: NSScreen) -> ClipboardDrawerPreviewAnchor {
        var anchor = ClipboardDrawerPreviewAnchor(drawer: layout.expandedFrame, screen: screen.visibleFrame, edge: tabPlacement.edge)
        anchor.previewScale = sizes().previewScale
        return anchor
    }

    func applySizes() {
        browser.list.thumbnailScale = sizes().thumbnailScale
        applyDockLayout()
    }

    init(store: ClipboardStore, magnetController: ClipboardMagnetController = ClipboardMagnetController(),
         panel suppliedPanel: NSPanel? = nil, defaults: UserDefaults? = .standard,
         paster: ClipboardPaster? = nil, sendToPopover: ClipboardSendToPopover = ClipboardSendToPopover(),
         selectionPanel: NSPanel? = nil,
         activate: @escaping () -> Void = {}, animationsEnabled: (() -> Bool)? = nil,
         focus: @escaping () -> ClipboardAppFocus = ClipboardAppFocus.current,
         returnTo: @escaping (NSRunningApplication) -> Void = { _ = $0.activate(options: []) },
         keymap: ClipboardKeymap = .drawer) {
        self.store = store
        browser = ClipboardBrowserView(frame: .zero, keymap: keymap)
        header = ClipboardDrawerHeader(keymap: keymap)
        self.magnetController = magnetController
        self.paster = paster ?? ClipboardPaster(store: store)
        self.sendToPopover = sendToPopover
        selectionPopover = ClipboardSelectionPopover(keymap: keymap, panel: selectionPanel)
        self.defaults = defaults
        self.activate = activate
        self.focus = focus
        self.returnTo = returnTo
        self.animationsEnabled = animationsEnabled ?? {
            !ClipboardWindow.isIsolatedTestRun && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
        tabPlacement = defaults?.data(forKey: Self.placementKey)
            .flatMap { try? JSONDecoder().decode(ClipboardTabPlacement.self, from: $0) } ?? ClipboardTabPlacement()
        panel = suppliedPanel ?? ClipboardWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 700),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        super.init()
        configurePanel()
        ClipboardShortcutTips.shared.register(panel) { [weak self] in
            guard let self else { return [] }
            return [self.selectionPopover.window, self.sendToPopover.window, self.magnetController.window]
        }
        ClipboardShortcutTips.shared.register(magnetController.window) { [weak self] in self.map { [$0.panel] } ?? [] }
        configureContent()
        configureTab()
        motion.onFrame = { [weak self] in self?.applyDockLayout() }

        store.onChange = { [weak self] in
            self?.reload()
        }
        store.onStagingChange = { [weak self] change in
            self?.stagingChanged(change)
        }
        magnetAnnouncer = ClipboardMagnetAnnouncer(
            state: { [weak store] in store?.magnetAnnouncement ?? ["state": "released"] },
            consume: { [weak store] in store?.consumeMagnet(atChangeCount: $0) })
        store.onHeldItemChange = { [weak self] in self?.magnetAnnouncer?.announce() }
        magnetAnnouncer?.announce()
        store.onPasteCommitted = { [weak self] in
            guard let self, self.store.entries.indices.contains(0) else { return }
            self.browser.reveal(self.store.entries[0].id)
        }
        store.onExternalCopy = { [weak self] in self?.store.resetCycle() }
        store.onRemove = { [weak self] entry in
            guard let self else { return }
            do { try self.previewService.materializer.remove(entry) } catch { self.onError(error) }
        }
        magnetController.onCancel = { [weak self] in
            self?.dismissAttachment()
        }
        magnetController.shouldHandleEscape = { [weak self] in
            guard let self else { return true }
            return !(self.isVisible && (self.panel.isKeyWindow || self.magnetController.holdsKeyboard
                                        || self.sendToPopover.isVisible))
        }
        magnetController.onPaste = { [weak self] point in
            self?.pasteLocation = point
            self?.store.commitStagedPaste()
        }
        magnetController.onDrop = { [weak self] in self?.store.dropStaging() }
        magnetController.onNavigate = { [weak self] direction in self?.movePreview(direction) }
        magnetController.onPresentationChange = { [weak self] in self?.refreshSelectionPanel() }
        magnetController.keymap = keymap
        magnetController.copyPart = { [weak self] part in self?.store.copy(part) ?? false }
        magnetController.returnKeyboard = { [weak self] in self?.returnKeyboardFromQuickLook() }
        reload()
    }

    func show(on screen: NSScreen, animated: Bool = true) {
        present(on: screen, mode: visibility == .closed ? .automatic : visibility, animated: animated)
    }

    private func present(on screen: NSScreen, mode: Visibility, animated: Bool, velocity: CGFloat = 0) {
        guard availability.drawerEnabled else { return }
        onShow?()
        if !expanded {
            previousKeyWindow = focus().keyWindow.flatMap { $0 === panel ? nil : $0 }
            previousApplication = previousKeyWindow == nil ? NSWorkspace.shared.frontmostApplication : nil
            if previousApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier { previousApplication = nil }
            let newCopies = openedAt.map { opened in store.entries.filter { $0.capturedAt > opened } } ?? []
            browser.list.startFresh(.keepUnlessHiding(newCopies: newCopies), undo: panel.undoManager)
            openedAt = Date()
        }
        targetScreen = screen
        visibility = mode
        motion.move(to: 1, animated: shouldAnimate(animated), velocity: velocity)
        activate()
        panel.makeKey()
        browser.list.focusHome(in: panel)
        refreshQuickLookPlacement()
        onVisibilityChange?()
    }

    func hide(animated: Bool, velocity: CGFloat = 0) {
        guard expanded else { return }
        let keyboard = ClipboardKeyboardReturn.after(.drawer(clipEdgeInFront: focus().isFront), holdingKeyboard: holdsKeyboard)
        visibility = .closed
        waitsForTabExit = true
        if keyboard == .letGo, !panel.isKeyWindow { panel.makeKey() }
        sendToPopover.close()
        selectionPopover.close()
        ClipboardTileTooltip.shared.hide()
        switch keyboard {
        case .takeBack:
            panel.resignKey()
            if let window = previousKeyWindow, window.isVisible { window.makeKey() }
            else if let app = previousApplication { returnTo(app) }
        case .letGo:
            lettingGo = true
            DispatchQueue.main.async { [weak self] in self?.letGoOfKeyboard() }
        case .leave:
            break
        }
        previousApplication = nil
        previousKeyWindow = nil
        motion.move(to: 0, animated: shouldAnimate(animated), velocity: velocity)
        refreshQuickLookPlacement()
        onVisibilityChange?()
    }

    private var holdsKeyboard: Bool {
        panel.isKeyWindow || magnetController.holdsKeyboard || sendToPopover.isVisible
    }

    private func letGoOfKeyboard() {
        lettingGo = false
        guard !expanded else { return }
        if ClipboardKeyboardReturn.after(.drawer(clipEdgeInFront: focus().isFront), holdingKeyboard: panel.isKeyWindow) == .letGo {
            ClipboardWindow.orderOutReturningKeyboard(panel)
        }
        applyDockLayout()
    }

    func toggleFromCommand() {
        guard availability.drawerEnabled else { return }
        if expanded { hide(animated: true) }
        else { present(on: targetScreen ?? preferredScreen(), mode: .command, animated: true) }
    }

    func applyAvailability(_ newValue: ClipboardDrawerAvailability) {
        guard availability != newValue else { return }
        availability = newValue
        if !newValue.drawerEnabled { hide(animated: false) }
        motion.move(to: expanded ? 1 : 0, animated: false)
        applyDockLayout()
        onVisibilityChange?()
    }

    private func revealSettings() {
        if visibility == .automatic { visibility = .heldForSettings; onVisibilityChange?() }
        onRevealSettings?()
    }

    func settingsDidClose() { if visibility == .heldForSettings { visibility = .automatic } }

    func canAutomaticallyReveal(pointerOverTab: Bool) -> Bool {
        if !pointerOverTab { waitsForTabExit = false }
        return availability.drawerEnabled && !waitsForTabExit && !motion.isMoving
    }

    private func shouldAnimate(_ requested: Bool) -> Bool {
        requested && animationsEnabled()
    }

    func contains(_ screenPoint: NSPoint) -> Bool {
        tabContains(screenPoint) || (isVisible && (dockLayout?.bodyFrame.contains(screenPoint) == true ||
            magnetController.drawerAnchor?.contains(screenPoint) == true ||
            (sendToPopover.isVisible && sendToPopover.frame.contains(screenPoint)) ||
            (selectionPopover.isVisible && selectionPopover.frame.contains(screenPoint))))
    }

    func tabContains(_ point: NSPoint) -> Bool {
        guard availability.tabVisible, panel.isVisible, let frame = tabFrame else { return false }
        return NSBezierPath(roundedRect: frame, xRadius: 14, yRadius: 14).contains(point)
    }

    func revealTargetContains(_ point: NSPoint) -> Bool {
        guard availability.drawerEnabled, let frame = dockLayout?.tabFrame else { return false }
        return NSBezierPath(roundedRect: frame, xRadius: 14, yRadius: 14).contains(point)
    }

    func showCollapsedTab(on screen: NSScreen) {
        if expanded { hide(animated: false) }
        targetScreen = screen
        visibility = .closed
        motion.move(to: 0, animated: false)
        applyDockLayout()
    }

    func showAtTab() {
        guard availability.drawerEnabled, !isInteractingWithTab else { return }
        show(on: targetScreen ?? preferredScreen())
    }

    func preferredScreen() -> NSScreen {
        NSScreen.screens.first { Self.screenID($0) == tabPlacement.screenID } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    func refreshScreenGeometry() {
        targetScreen = preferredScreen()
        applyDockLayout()
    }

    func stop() {
        hide(animated: false)
        motion.move(to: 0, animated: false)
        magnetController.hide()
        ClipboardTileTooltip.shared.hide()
        previewService.materializer.removeAll()
        panel.orderOut(nil)
    }
    deinit { if let keyMonitor { NSEvent.removeMonitor(keyMonitor) } }

    private static func screenID(_ screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private func applyDockLayout() {
        guard let screen = targetScreen else { return }
        let textScale = sizes().textScale
        let geometry = ClipboardTabGeometry.layout(placement: tabPlacement, in: screen.visibleFrame,
                                                   minimumBodyWidth: ClipboardTabGeometry.contentMinimumWidth * textScale)
        glass.contentScale = textScale
        func aligned(_ rect: NSRect) -> NSRect {
            NSRect(x: floor(rect.minX), y: floor(rect.minY), width: floor(rect.width), height: floor(rect.height))
        }
        let layout = ClipboardDockLayout(tabFrame: aligned(geometry.tabFrame), bodyFrame: aligned(geometry.bodyFrame),
                                         expandedTabFrame: aligned(geometry.expandedTabFrame))
        dockLayout = layout
        let drawingBody = expanded || motion.isMoving
        guard drawingBody || availability.tabVisible else {
            if !(lettingGo && panel.isKeyWindow) { panel.orderOut(nil) }
            return
        }
        let frame = drawingBody ? (availability.tabVisible ? layout.expandedFrame : layout.bodyFrame) : layout.tabFrame
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        glass.frame = NSRect(origin: .zero, size: frame.size)
        let remaining = 1 - motion.fraction
        var body = layout.bodyFrame
        switch tabPlacement.edge {
        case .left: body.origin.x -= body.width * remaining
        case .right: body.origin.x += body.width * remaining
        case .top: body.origin.y += body.height * remaining
        }
        let tab = drawingBody ? layout.expandedTabFrame.offsetBy(
            dx: (layout.tabFrame.minX - layout.expandedTabFrame.minX) * remaining,
            dy: (layout.tabFrame.minY - layout.expandedTabFrame.minY) * remaining) : layout.tabFrame
        glass.updateLayout(bodyRect: drawingBody ? body.offsetBy(dx: -frame.minX, dy: -frame.minY) : nil,
                           tabRect: tab.offsetBy(dx: -frame.minX, dy: -frame.minY), edge: tabPlacement.edge,
                           tabVisible: availability.tabVisible)
        glass.layoutSubtreeIfNeeded()
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        if let anchor = previewAnchor { magnetController.updateDrawerAnchor(anchor) }
        if selectionPopover.isVisible { placeSelectionPanel() }
    }

    private func configureTab() {
        glass.tabControl.onClick = { [weak self] in self?.showAtTab() }
        glass.tabControl.onSettings = { [weak self] in self?.revealSettings() }
        glass.tabControl.onInteractionBegan = { [weak self] pointer in
            guard let self else { return }
            if self.magnetController.drawerAnchor == nil { self.resetPreviewCycle() }
            self.interactionPlacement = self.tabPlacement
            let tab = self.tabFrame ?? .zero
            self.interactionOffset = NSPoint(x: tab.midX - pointer.x, y: tab.midY - pointer.y)
            let resting = self.dockLayout?.tabFrame ?? tab
            self.interactionWallOffset = NSPoint(x: resting.midX - tab.midX, y: resting.midY - tab.midY)
            self.slideStart = self.motion.fraction
        }
        glass.tabControl.onDrag = { [weak self] point in self?.moveTab(to: point) }
        glass.tabControl.onResize = { [weak self] delta in self?.resizeTab(by: delta) }
        glass.tabControl.onSlide = { [weak self] away in self?.slide(by: away) }
        glass.tabControl.onSlideEnded = { [weak self] speed in self?.releaseSlide(speed: speed) }
        glass.tabControl.onInteractionEnded = { [weak self] in self?.savePlacement() }
        for grip in [glass.edgeGrips.left, glass.edgeGrips.right] {
            grip.onBegan = { [weak self] in self?.resizeStart = self?.dockLayout?.bodyFrame.width ?? ClipboardTabGeometry.defaultBodyWidth }
            grip.onDrag = { [weak self] wider in self?.resizeBody(to: (self?.resizeStart ?? 0) + wider) }
            grip.onEnded = { [weak self] in self?.savePlacement() }
        }
    }

    private func savePlacement() {
        guard let data = try? JSONEncoder().encode(tabPlacement) else { return }
        defaults?.set(data, forKey: Self.placementKey)
    }

    private func slide(by away: CGFloat) {
        guard availability.drawerEnabled else { return }
        let width = max(1, dockLayout?.bodyFrame.width ?? ClipboardTabGeometry.defaultBodyWidth)
        motion.hold(at: slideStart + away / width)
    }

    private func releaseSlide(speed: CGFloat) {
        guard availability.drawerEnabled else { return }
        let velocity = speed / max(1, dockLayout?.bodyFrame.width ?? ClipboardTabGeometry.defaultBodyWidth)
        let opens = abs(speed) >= Self.flickSpeed ? speed > 0 : motion.fraction + velocity * Self.releaseProjection >= 0.5
        switch (opens, expanded) {
        case (true, true): motion.move(to: 1, animated: shouldAnimate(true), velocity: velocity)
        case (true, false): present(on: targetScreen ?? preferredScreen(), mode: .automatic, animated: true, velocity: velocity)
        case (false, true): hide(animated: true, velocity: velocity)
        case (false, false): motion.move(to: 0, animated: shouldAnimate(true), velocity: velocity)
        }
    }

    private func resizeBody(to width: CGFloat) {
        tabPlacement.bodyWidth = Double(width)
        applyDockLayout()
        if let shown = dockLayout?.bodyFrame.width { tabPlacement.bodyWidth = Double(shown) }
    }

    private func moveTab(to pointer: NSPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? targetScreen else { return }
        var placement = ClipboardTabGeometry.moved(tabPlacement, to: pointer, in: screen.visibleFrame, wallOffset: interactionWallOffset)
        let centerPoint = NSPoint(x: pointer.x + interactionOffset.x, y: pointer.y + interactionOffset.y)
        let position = placement.edge == interactionPlacement.edge ? centerPoint : pointer
        let axisStart = placement.edge == .top ? screen.visibleFrame.minX : screen.visibleFrame.minY
        let axisLength = placement.edge == .top ? screen.visibleFrame.width : screen.visibleFrame.height
        let coordinate = placement.edge == .top ? position.x : position.y
        placement.center = Double((coordinate - axisStart - 8) / max(1, axisLength - 16))
        placement.screenID = Self.screenID(screen)
        tabPlacement = ClipboardTabGeometry.resized(placement, by: 0, in: screen.visibleFrame)
        targetScreen = screen
        applyDockLayout()
    }

    private func resizeTab(by delta: CGFloat) {
        guard let screen = targetScreen else { return }
        tabPlacement = ClipboardTabGeometry.resized(interactionPlacement, by: delta, in: screen.visibleFrame)
        tabPlacement.screenID = Self.screenID(screen)
        applyDockLayout()
    }

    private func stagingChanged(_ change: ClipboardStagingChange) {
        switch change {
        case .pickedUp(let entry):
            ClipboardTileTooltip.shared.hide()
            let source = slotFrame(for: entry.id)
            reload()
            if let position = store.carouselPosition {
                do {
                    let urls = try previewService.materializer.urls(for: entry)
                    magnetController.showCarousel(entry: entry, urls: urls, position: position.index, count: position.count, anchor: previewAnchor)
                } catch { store.cancelStaging(); onError(error) }
            } else { magnetController.show(entry: entry, from: source) }
        case .cancelled(let entry):
            magnetController.returnToSlot(slotFrame(for: entry.id)) {}
            reload()
        case .pasted:
            magnetController.consume(at: pasteLocation ?? NSEvent.mouseLocation)
            pasteLocation = nil
            reload()
        case .invalidated:
            pasteLocation = nil
            magnetController.hide()
            reload()
        }
    }

    private func slotFrame(for id: UUID) -> NSRect? {
        isVisible ? browser.screenFrame(for: id) : nil
    }

    private func configurePanel() {
        panel.title = "ClipEdge"
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleDrawerKey(event) == true ? nil : event
        }
    }

    func handleDrawerKey(_ event: NSEvent) -> Bool {
        guard isVisible, !ClipboardFrameEditor.shared.claims(event) else { return false }
        let rawData = magnetController.drawerCarousel.flatMap { $0.showsRawData ? $0.raw : nil }
        let textHolds = rawData?.holdsKeyboard == true && magnetController.holdsKeyboard
        if textHolds || (magnetController.holdsKeyboard && !panel.isKeyWindow) {
            if textHolds, let rawData {
                if rawData.handleEditingKey(event) { return true }
                if ClipboardRawDataView.isTextNavigation(event) { return false }
                let action = browser.keymap.action(for: event)
                if event.isARepeat, action?.waitsForNextPress == true { return true }
                switch action {
                case .selectRawText?: rawData.selectNextText(); return true
                case .pageUp?: rawData.page(.up); return true
                case .pageDown?: rawData.page(.down); return true
                case .escape?: returnKeyboardFromQuickLook(); return true
                default: break
                }
            }
            returnKeyboardFromQuickLook()
            if header.publishControl.handleKey(event) || browser.list.handleKey(event, in: panel) { return true }
            browser.canvas.keyDown(with: event)
            return true
        }
        guard panel.isKeyWindow else { return false }
        if header.publishControl.handleKey(event) { return true }
        return browser.list.handleKey(event, in: panel)
    }

    private func returnKeyboardFromQuickLook() {
        let held = magnetController.holdsKeyboard
        magnetController.releaseKeyboard()
        guard held, isVisible else { return }
        panel.makeKey()
        browser.list.focusHome(in: panel)
    }

    private func perform(_ action: ClipboardBrowserAction, on entry: ClipboardEntry?) -> Bool {
        switch action {
        case .escape: dismissFromKeyboard(); return true
        case .ask:
            guard previewAsker != nil, let entry else { return false }
            showAskForPreview(entry); return true
        case .newer, .older, .previousRow, .nextRow:
            guard magnetController.isQuickLook, store.carouselPosition != nil, let step = action.step(columns: 1) else { return false }
            movePreview(step < 0 ? -1 : 1); return true
        case .quickLook:
            guard let entry else { return false }
            togglePreview(entry); return true
        case .flip:
            guard let entry else { return false }
            turnPreview(entry); return true
        case .copyFlavor(let number):
            guard let carousel = magnetController.drawerCarousel, carousel.showsRawData else { return false }
            if !carousel.raw.copyFlavor(number: number) { NSSound.beep() }
            return true
        case .selectRawText:
            guard let carousel = magnetController.drawerCarousel, carousel.showsRawData else { return false }
            magnetController.takeKeyboard()
            if !carousel.raw.selectNextText() { returnKeyboardFromQuickLook(); NSSound.beep() }
            return true
        case .pageUp, .pageDown:
            guard let carousel = magnetController.drawerCarousel, carousel.showsRawData else { return false }
            carousel.raw.page(action == .pageUp ? .up : .down)
            return true
        case .primary, .pickUp:
            guard let entry else { return false }
            resetPreviewCycle(); pick(entry); return true
        case .sendTo:
            guard let entry else { return false }
            showSendTo(entry); return true
        case .open:
            guard let entry else { return false }
            open(entry); return true
        case .delete:
            guard let entry else { return false }
            confirmDelete(entry); return true
        case .settings: revealSettings(); return true
        case .ignore: return true
        case .find, .tab, .pinsOnly, .togglePin, .toggleUrgency, .selecting, .markAll, .extendNewer, .extendOlder: return false
        case .plainPaste: return false
        }
    }

    private func configureContent() {
        panel.contentView = glass
        header.install(above: browser, in: glass.bodyContent)
        header.onSettings = { [weak self] in self?.revealSettings() }
        browser.keyLoopExit = header.settingsButton
        header.publishControl.onVisibilityChange = { [weak self] in self?.refreshHeaderKeyLoop() }
        refreshHeaderKeyLoop()
        browser.onInteraction = { [weak self] in self?.resetPreviewCycle() }
        browser.onVisibleEntriesChange = { [weak self] in self?.refreshQuickLookPlacement() }
        browser.onHover = { [weak self] entry in
            guard let self, self.isVisible, self.magnetController.drawerAnchor != nil,
                  self.store.carouselPosition != nil, self.store.stagedEntryID != entry.id else { return }
            self.store.previewInCarousel(entry, among: self.browser.visibleEntries)
        }
        browser.perform = { [weak self] action, entry in self?.perform(action, on: entry) ?? false }
        browser.list.onMarkingChange = { [weak self] in self?.refreshSelectionPanel() }
        browser.list.performOnMarks = { [weak self] action, marked in self?.performOnMarks(action, marked) ?? false }
        browser.canvas.bindPins(to: store)
        browser.list.storageReport = { [weak self] in self?.store.storageReport }
        selectionPopover.view.onAction = { [weak self] action in
            guard let self else { return }
            _ = self.browser.list.answer(action, on: self.browser.canvas.selected?.entry)
        }
        sendToPopover.view.onBack = { [weak self] in self?.sendToPopover.close() }
        let backToTile: () -> Void = { [weak self] in
            guard let self, self.isVisible else { return }
            self.panel.makeKey()
            self.browser.list.focusHome(in: self.panel)
        }
        sendToPopover.onClose = backToTile
        let textScale: () -> CGFloat = { [weak self] in self?.sizes().textScale ?? 1 }
        sendToPopover.textScale = textScale
        selectionPopover.textScale = textScale
        ClipboardTileTooltip.shared.besideDrawer = { [weak self] card, size in
            self?.previewAnchor?.frame(fitting: size, centeredAtY: card.midY)
        }
        ClipboardTileTooltip.shared.isRoomTaken = { [weak self] in
            guard let self else { return false }
            return self.magnetController.drawerAnchor != nil || self.sendToPopover.isVisible
                || self.selectionPopover.isVisible
        }
    }

    private func refreshHeaderKeyLoop() {
        if header.publishControl.isHidden, panel.firstResponder === header.publishControl {
            panel.makeFirstResponder(header.settingsButton)
        }
        header.settingsButton.nextKeyView = header.publishControl.isHidden ? browser.search : header.publishControl
        header.publishControl.nextKeyView = browser.search
    }

    func reload() {
        browser.update(entries: store.entries, attachedID: store.liftedEntryID)
        if let held = store.entries.first(where: { $0.id == store.stagedEntryID }) { magnetController.refreshSmall(held) }
    }

}
