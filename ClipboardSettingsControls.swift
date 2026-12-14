import AppKit

struct ClipboardPaletteHome {
    let isHome: () -> Bool
    let reset: () -> Void
    let defaults: UserDefaults?
    static let none = ClipboardPaletteHome(isHome: { true }, reset: {}, defaults: nil)
}

// Spec: design-system.md § Settings; layout and labels: evidence/2026-11-30-design-love/settings.md; checks: tests/RevealTests.swift.
final class ClipboardSettingsControls {
    typealias T = ClipboardSettingsText
    let edge = ClipboardPictographChoices(.single, title: T.edge, choices: T.availability.map(\.1))
    let opensOn = ClipboardPictographChoices(.single, title: T.opensOn, choices: T.modes.map(\.1))
    let delayTuner = ClipboardTuner(spec: .seconds(T.pause, maximum: ClipboardRevealSettings.longestDelay, standard: ClipboardRevealSettings.standardDelay))
    let dismissalTuner = ClipboardTuner(spec: .seconds(T.closeDelay, maximum: ClipboardRevealSettings.longestDismissalDelay,
                                                       standard: ClipboardRevealSettings.standardDismissalDelay))
    let openingDuration = ClipboardTuner(spec: .duration(T.slideIn, spoken: "Slide-in time", standard: ClipboardDrawerMotionProfile.standard.duration * 1000))
    let closingDuration = ClipboardTuner(spec: .duration(T.slideOut, spoken: "Slide-out time", standard: ClipboardDrawerMotionProfile.standard.duration * 1000))
    let textSizeTuner = ClipboardTuner(spec: .percent(T.text, spoken: "Text size", range: ClipboardSizes.textRange, symbol: "textformat.size", glyph: "A"))
    let thumbnailTuner = ClipboardTuner(spec: .percent(T.thumbnails, spoken: "Thumbnail size", range: ClipboardSizes.thumbnailRange, symbol: "photo", glyph: "▣"))
    let previewTuner = ClipboardTuner(spec: .percent(T.preview, spoken: "Preview size", range: ClipboardSizes.previewRange, symbol: "eye", glyph: "◉"))
    let reset = ClipboardButton("", image: ClipboardIcons.symbol("arrow.counterclockwise", pointSize: 12))
    let drawerShortcut = ClipboardShortcutSettingsView(name: T.drawerShortcut, symbol: "sidebar.right", actionName: "Show / Hide Clipboard",
                                                       defaultShortcut: .defaultDrawer)
    let quickLookShortcut = ClipboardShortcutSettingsView(name: T.quickLookShortcut, symbol: "eye", actionName: "Quick Look", defaultShortcut: .defaultQuickLook)
    let magnetSwitch = NSSwitch()
    let sources = ClipboardPictographChoices(.multiple, title: T.magnets, choices: T.sources.map(\.1))
    let paletteButton = ClipboardPictographChoices(.action, title: T.paletteRow, choices: [T.paletteHome])
    let updates: NSView
    let updateKeys: [NSView]
    let infos = (edge: ClipboardInfoButton(topic: T.edge, text: T.Info.edge), opensOn: ClipboardInfoButton(topic: T.opensOn, text: T.Info.opensOn),
                 closeDelay: ClipboardInfoButton(topic: T.closeDelay, text: T.Info.closeDelay), sizes: ClipboardInfoButton(topic: "Sizes", text: T.Info.sizes),
                 shortcuts: ClipboardInfoButton(topic: "Shortcuts", text: T.Info.shortcuts), magnets: ClipboardInfoButton(topic: T.magnets, text: T.Info.magnets))
    let version: NSTextField
    private(set) var groups: [ClipboardSettingsGroup] = []
    var motionTuners: [ClipboardTuner] { [openingDuration, closingDuration] }
    var sizeTuners: [ClipboardTuner] { [textSizeTuner, thumbnailTuner, previewTuner] }
    var tuners: [ClipboardTuner] { [delayTuner, dismissalTuner] + motionTuners + sizeTuners }
    var shortcutRows: [ClipboardShortcutSettingsView] { [drawerShortcut, quickLookShortcut] }
    var choices: [ClipboardPictographChoices] { [edge, opensOn, sources, paletteButton] }
    var infoButtons: [ClipboardInfoButton] { [infos.edge, infos.opensOn, infos.closeDelay, infos.sizes, infos.shortcuts, infos.magnets] }

    init(updates: NSView, keys: [NSView]) {
        self.updates = updates
        updateKeys = keys
        let info = Bundle.main.infoDictionary ?? [:]
        version = ClipboardSettingsRow.label("\(info["CFBundleShortVersionString"] as? String ?? "unversioned fixture") (\(info["CFBundleVersion"] as? String ?? "—"))",
                                             size: ClipboardDesign.Text.caption, color: .tertiaryLabelColor)
        version.alignment = .right
        version.setAccessibilityIdentifier("settings.version")
        reset.keyEquivalent = "r"
        reset.keyEquivalentModifierMask = [.option, .command]
        reset.shortcutKey = ClipboardKeyLabel(shown: "⌥⌘R", spoken: "Option–Command–R")
        reset.spokenLabel = "Reset every field in Drawer and Sizes to its default, Option–Command–R"
        reset.toolTip = "Reset every field in Drawer and Sizes: pause \(delayTuner.spec.text(delayTuner.spec.defaultValue)), close delay "
            + "\(dismissalTuner.spec.text(dismissalTuner.spec.defaultValue)), each slide \(openingDuration.spec.text(openingDuration.spec.defaultValue)), each size 100%. Each field can undo it."
        magnetSwitch.setAccessibilityLabel(T.magnets)
        paletteButton.tiles[0].setAccessibilityLabel(T.paletteHome.spoken)
        paletteButton.tiles[0].picture.holdsEnd = true
        dismissalTuner.attach(infos.closeDelay)
        groups = buildGroups()
    }

    private func buildGroups() -> [ClipboardSettingsGroup] {
        let row = ClipboardSettingsRow.self
        let drawer = ClipboardSettingsGroup(T.groups[0], rows: [
            row.stacked(T.edge, info: infos.edge, content: edge),
            row.stacked(T.opensOn, info: infos.opensOn, content: opensOn),
            row.fields([delayTuner, dismissalTuner], columns: 2),
            row.fields(motionTuners, columns: 2)])
        let sizes = ClipboardSettingsGroup(T.groups[1], info: infos.sizes, accessory: reset, rows: [
            row.fields(Array(sizeTuners.prefix(2)), columns: 2), row.fields([previewTuner], columns: 2),
            row.control(row.label(T.paletteRow), controls: [paletteButton])])
        let shortcuts = ClipboardSettingsGroup(T.groups[2], info: infos.shortcuts, rows: shortcutRows)
        let magnets = ClipboardSettingsGroup(T.groups[3], rows: [row.stacked(T.magnets, info: infos.magnets, accessory: magnetSwitch, content: sources)])
        let updates = ClipboardSettingsGroup(T.groups[4], rows: [self.updates])
        magnetSwitch.controlSize = .small
        return [drawer, sizes, shortcuts, magnets, updates]
    }

    func keyLoop() -> [NSView] {
        [edge, infos.edge, opensOn, infos.opensOn, delayTuner.keyView, dismissalTuner.keyView, infos.closeDelay]
            + motionTuners.map(\.keyView) + sizeTuners.map(\.keyView) + [paletteButton, infos.sizes, reset]
            + shortcutRows.flatMap { [$0.recorder, $0.resetButton] } + [infos.shortcuts, magnetSwitch, sources, infos.magnets] + updateKeys
    }

    func refresh(_ settings: ClipboardRevealSettings, palette: ClipboardPaletteHome, window: NSWindow?) {
        let availability = settings.drawerAvailability, mode = settings.mode
        edge.choose([T.availability.firstIndex { $0.0 == availability } ?? 0])
        opensOn.choose([T.modes.firstIndex { $0.0 == mode } ?? 0])
        opensOn.enable { index in availability.drawerEnabled && (T.modes[index].0 != .click || availability.tabVisible) }
        opensOn.tiles[2].toolTip = availability == .hiddenTab ? T.Why.clickNeedsTab : nil
        delayTuner.load(settings.delaySeconds)
        dismissalTuner.load(settings.dismissalDelaySeconds)
        for (tuner, direction) in zip(motionTuners, [ClipboardDrawerDirection.opening, .closing]) {
            tuner.load((settings.drawerMotion(for: direction).duration * 1000).rounded())
        }
        textSizeTuner.load(settings.sizes.text)
        thumbnailTuner.load(settings.sizes.thumbnails)
        previewTuner.load(settings.sizes.preview)
        delayTuner.isEnabled = availability.drawerEnabled && mode == .delayed
        dismissalTuner.isEnabled = availability.drawerEnabled
        delayTuner.toolTip = delayTuner.isEnabled ? nil : availability.drawerEnabled ? T.Why.pauseUnused : T.Why.drawerOff
        dismissalTuner.toolTip = dismissalTuner.isEnabled ? nil : T.Why.drawerOff
        drawerShortcut.shortcut = settings.drawerShortcut
        quickLookShortcut.shortcut = settings.quickLookShortcut
        magnetSwitch.state = settings.magnetsEnabled ? .on : .off
        sources.choose(Set(T.sources.indices.filter { settings.magnetSources.contains(T.sources[$0].0) }))
        sources.enable { _ in settings.magnetsEnabled }
        refreshReset()
        refreshPalette(palette)
        if window?.firstResponder === sources, !settings.magnetsEnabled { window?.makeFirstResponder(magnetSwitch) }
        if window?.firstResponder === opensOn, !availability.drawerEnabled { window?.makeFirstResponder(edge) }
    }

    func refreshReset() { reset.isEnabled = tuners.contains { $0.value != $0.spec.defaultValue } }

    func refreshPalette(_ palette: ClipboardPaletteHome) {
        let home = palette.isHome(), tile = paletteButton.tiles[0]
        tile.isEnabled = !home
        tile.picture.rest = home ? 1 : 0
        tile.toolTip = home ? T.Why.atHome : nil
        tile.setAccessibilityHelp(home ? T.Why.atHome : "Eases the Palette back to its default size, centred.")
    }
}
