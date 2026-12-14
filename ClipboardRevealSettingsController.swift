import AppKit

// Spec: design-system.md § Settings; checks: tests/RevealTests.swift, tests/SettingsWindowTests.swift, tests/TunerTests.swift, tests/DrawerSettingsTests.swift.
final class ClipboardRevealSettingsController: NSWindowController, NSWindowDelegate {
    let updatesView = ClipboardRevealSettingsUpdates()
    let controls: ClipboardSettingsControls
    private let settings: ClipboardRevealSettings
    static let contentWidth = ClipboardDesign.Settings.width
    private(set) var appliedTextScale: CGFloat = 1
    private var trackedScale: CGFloat = 1
    var motionTuners: [ClipboardTuner] { controls.motionTuners }
    var sizeTuners: [ClipboardTuner] { controls.sizeTuners }
    var tuners: [ClipboardTuner] { controls.tuners }
    let scrollView = NSScrollView()
    let documentView = SettingsDocumentView()
    let stack = NSStackView()
    private let screenFrame: (() -> NSRect?)?
    private var observers: [NSObjectProtocol] = []
    private var paletteObserver: NSObjectProtocol?
    var palette = ClipboardPaletteHome.none {
        didSet {
            paletteObserver.map(NotificationCenter.default.removeObserver)
            paletteObserver = palette.defaults.map { defaults in
                NotificationCenter.default.addObserver(forName: ClipboardHistoryPlacement.didChange, object: defaults, queue: .main) { [weak self] _ in
                    guard let self else { return }
                    self.controls.refreshPalette(self.palette)
                }
            }
            controls.refreshPalette(palette)
        }
    }
    var onShortcutChange: ((ClipboardShortcut) -> OSStatus)?
    var onDrawerShortcutChange: ((ClipboardShortcut) -> OSStatus)?
    var onRecordingChange: ((Bool) -> Void)?
    var onClose: (() -> Void)?
    var isRecordingShortcut: Bool { controls.shortcutRows.contains { $0.recorder.isRecording } }
    var documentHeight: CGFloat { ceil(stack.fittingSize.height) + 2 * ClipboardDesign.Settings.margin }

    init(settings: ClipboardRevealSettings, screenFrame: (() -> NSRect?)? = nil, pasteboard: NSPasteboard = .general) {
        self.settings = settings
        self.screenFrame = screenFrame
        controls = ClipboardSettingsControls(updates: updatesView, keys: [updatesView.automatic, updatesView.check])
        let panel = SettingsPanel(contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 580),
                                  styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        panel.editingPasteboard = pasteboard
        panel.title = "ClipEdge Settings"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        super.init(window: panel)
        panel.delegate = self
        ClipboardShortcutTips.shared.register(panel)
        buildContent(in: panel)
        wire()
        panel.tuners = { [unowned self] in self.tuners }
        observers.append(NotificationCenter.default.addObserver(forName: ClipboardRevealSettings.didChange, object: settings, queue: .main) { [weak self] _ in
            self?.refresh()
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main) { [weak self] _ in
            ClipboardInfoButton.closeOpen(in: self?.window)
        })
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("Use init(settings:)") }
    deinit { (observers + [paletteObserver].compactMap { $0 }).forEach(NotificationCenter.default.removeObserver) }

    @objc func show() {
        refresh()
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(controls.edge)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    override func cancelOperation(_ sender: Any?) {
        if ClipboardInfoButton.closeOpen(in: window) { return }
        close()
    }
    override func close() {
        cancelShortcutRecording()
        super.close()
    }

    func windowWillClose(_ notification: Notification) {
        cancelShortcutRecording()
        ClipboardInfoButton.closeOpen(in: window)
        window?.makeFirstResponder(nil)
        tuners.forEach { $0.endHover() }
        controls.choices.flatMap(\.tiles).forEach { $0.hover(false) }
        controls.shortcutRows.forEach { $0.showMessage(nil) }
        onClose?()
    }

    func windowDidResignKey(_ notification: Notification) {
        cancelShortcutRecording()
        tuners.forEach { $0.submitDraft() }
        ClipboardInfoButton.closeOpen(in: window)
    }

    private func cancelShortcutRecording() { controls.shortcutRows.forEach { $0.recorder.cancelRecording() } }

    func makeMenuItem(keyEquivalent: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: "Settings…", action: #selector(show), keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    private func buildContent(in panel: NSPanel) {
        guard let content = panel.contentView else { return }
        stack.setViews(controls.groups + [controls.version], in: .leading)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = ClipboardDesign.Gap.separate
        stack.setCustomSpacing(ClipboardDesign.Gap.caption, after: controls.groups.last!)
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.frame = content.bounds
        scrollView.autoresizingMask = []
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        documentView.frame = content.bounds
        scrollView.documentView = documentView
        content.addSubview(scrollView)
        documentView.addSubview(stack)
        for view in controls.groups + [controls.version] as [NSView] { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        let margin = ClipboardDesign.Settings.margin
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: margin),
            stack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -margin),
            stack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: margin)
        ])
        ClipboardTunerMagnetLayer.lay(tuners, over: documentView)
        panel.initialFirstResponder = controls.edge
        panel.autorecalculatesKeyViewLoop = false
        let loop = controls.keyLoop()
        for (view, next) in zip(loop, loop.dropFirst() + [loop[0]]) { view.nextKeyView = next }
    }

    private func wire() {
        let c = controls, s = settings
        c.edge.onPress = { s.drawerAvailability = ClipboardSettingsText.availability[$0].0 }
        c.opensOn.onPress = { s.mode = ClipboardSettingsText.modes[$0].0 }
        c.sources.onPress = { index in
            let source = ClipboardSettingsText.sources[index].0
            if s.magnetSources.contains(source) { s.magnetSources.remove(source) } else { s.magnetSources.insert(source) }
        }
        c.paletteButton.onPress = { [weak self] _ in
            guard let self, !self.palette.isHome() else { return }
            self.controls.paletteButton.tiles[0].picture.play()
            self.palette.reset()
            self.controls.refreshPalette(self.palette)
        }
        c.magnetSwitch.target = self
        c.magnetSwitch.action = #selector(toggleMagnets)
        c.reset.target = self
        c.reset.action = #selector(resetTuners)
        c.delayTuner.onChange = { s.delaySeconds = $0 }
        c.dismissalTuner.onChange = { s.dismissalDelaySeconds = $0 }
        for (tuner, direction) in zip(c.motionTuners, [ClipboardDrawerDirection.opening, .closing]) {
            tuner.onChange = { s.setDrawerMotion(ClipboardDrawerMotionProfile(duration: $0 / 1000), for: direction) }
        }
        c.textSizeTuner.onChange = { [weak self] in
            guard let self else { return }
            s.sizes.text = $0
            if !self.controls.textSizeTuner.isScrubbing { self.fitWindowToContent() }
        }
        c.thumbnailTuner.onChange = { s.sizes.thumbnails = $0 }
        c.previewTuner.onChange = { s.sizes.preview = $0 }
        for (row, action) in zip(c.shortcutRows, [ClipboardShortcutAction.drawer, .quickLook]) {
            row.onChange = { [weak self] in self?.applyShortcut($0, for: action) }
            row.recorder.onRecordingChange = { [weak self] in
                guard let self else { return }
                if row.recorder.isRecording { row.showMessage(nil) }
                self.onRecordingChange?(self.isRecordingShortcut)
            }
        }
    }

    private func refresh() {
        controls.refresh(settings, palette: palette, window: window)
        fitWindowToContent()
    }

    @objc private func toggleMagnets() { settings.magnetsEnabled = controls.magnetSwitch.state == .on }
    @objc private func resetTuners() {
        for tuner in tuners { tuner.submit(tuner.spec.defaultValue) }
        controls.refreshReset()
    }

    private func fitWindowToContent() {
        guard let window, let content = window.contentView else { return }
        let top = scrollView.documentVisibleRect.minY
        if !controls.textSizeTuner.isScrubbing { appliedTextScale = settings.sizes.textScale }
        let scale = appliedTextScale
        ClipboardZoom.apply(scale, to: content)
        scrollView.frame = content.bounds
        documentView.setFrameSize(NSSize(width: Self.contentWidth, height: documentView.frame.height))
        documentView.layoutSubtreeIfNeeded()
        let height = documentHeight
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: NSSize(width: Self.contentWidth * scale, height: height * scale)))
        let visible = screenFrame?() ?? (window.screen ?? NSScreen.main)?.visibleFrame
        if let visible { frame.size.height = min(frame.height, visible.height) }
        var fitted = NSRect(x: window.frame.minX, y: window.frame.maxY - frame.height, width: frame.width, height: frame.height)
        if let visible {
            fitted.origin.y = min(max(fitted.minY, visible.minY), visible.maxY - fitted.height)
            fitted.origin.x = min(max(fitted.minX, visible.minX), max(visible.minX, visible.maxX - fitted.width))
        }
        if window.frame != fitted { window.setFrame(fitted, display: true) }
        ClipboardZoom.apply(scale, to: content)
        scrollView.frame = content.bounds
        documentView.setFrameSize(NSSize(width: scrollView.contentSize.width, height: max(height, scrollView.contentSize.height)))
        documentView.layoutSubtreeIfNeeded()
        (documentView.subviews.last as? ClipboardTunerMagnetLayer)?.frame = documentView.bounds
        if scale != trackedScale {
            trackedScale = scale
            ClipboardZoom.refreshTracking(in: content)
        }
        let lowestTop = max(0, documentView.frame.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(max(0, top), lowestTop)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func applyShortcut(_ shortcut: ClipboardShortcut, for action: ClipboardShortcutAction) {
        let row = action == .quickLook ? controls.quickLookShortcut : controls.drawerShortcut
        let current = action == .quickLook ? settings.quickLookShortcut : settings.drawerShortcut
        if let conflict = settings.shortcutConflict(shortcut, for: action) {
            row.showMessage("Taken by \(conflict)", error: true, detail: "\(shortcut.displayString) is already \(conflict)'s. \(current.displayString) is unchanged.")
            refresh()
            return
        }
        let status = (action == .quickLook ? onShortcutChange : onDrawerShortcutChange)?(shortcut) ?? noErr
        if status == noErr {
            if action == .quickLook { settings.quickLookShortcut = shortcut } else { settings.drawerShortcut = shortcut }
            row.showMessage(nil)
        } else {
            row.showMessage(status == -9878 ? "Taken by another app" : "Unavailable (\(status))", error: true,
                            detail: "macOS refused \(shortcut.displayString) (\(status)). \(current.displayString) is unchanged.")
        }
        refresh()
    }
}
