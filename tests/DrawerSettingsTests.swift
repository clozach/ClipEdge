import AppKit

@main enum DrawerSettingsTests {
    private static var count = 0
    private static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        count += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }

    static func main() throws {
        _ = NSApplication.shared
        try persistence()
        controls()
        smallDisplay()
        print("PASS: \(count) drawer settings/shortcut assertions; isolated preferences, no OS registration or input")
    }

    private static func persistence() throws {
        let suite = ClipboardMaterializer.privateSuiteName("ClipEdge-drawer-settings-")
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ClipboardRevealSettings(defaults: defaults)
        check(settings.drawerAvailability == .visibleTab, "existing installs keep the visible tab")
        check(settings.drawerShortcut == .defaultDrawer, "drawer has a distinct initial shortcut")
        check(settings.drawerShortcut.displayString == "⌃⌥⌘Space", "drawer shortcut has a readable description")
        for state in ClipboardDrawerAvailability.allCases {
            settings.drawerAvailability = state
            check(ClipboardRevealSettings(defaults: defaults).drawerAvailability == state, "each drawer availability survives relaunch")
            check(!state.tabVisible || state.drawerEnabled, "visible tab cannot be disabled")
        }
        settings.drawerShortcut = ClipboardShortcut(keyCode: 40, modifiers: [.control, .command])!
        let saved = settings.drawerShortcut
        check(ClipboardRevealSettings(defaults: defaults).drawerShortcut == saved, "drawer shortcut survives relaunch")
        for conflict in [ClipboardShortcut.history, .plainPaste, settings.quickLookShortcut] {
            settings.drawerShortcut = conflict
            check(settings.drawerShortcut == saved, "direct settings mutation cannot introduce a shortcut collision")
        }
        settings.quickLookShortcut = saved
        check(settings.quickLookShortcut == .defaultQuickLook, "Quick Look cannot steal the drawer shortcut")
        settings.drawerAvailability = .hiddenTab
        settings.mode = .click
        check(settings.behavior == .instant && settings.mode == .click, "hidden tab turns saved click mode into instant hover without replacing preference")
        settings.mode = .delayed
        settings.delaySeconds = 1.25
        check(settings.behavior == .delayed(1.25), "hidden edge hover honors configured delay")
        settings.mode = .click
        settings.drawerAvailability = .visibleTab
        check(settings.behavior == .click, "restoring tab restores saved click behavior")
        defaults.set("impossible", forKey: "ClipEdgeDrawerAvailability")
        defaults.set(Data("corrupt".utf8), forKey: "ClipEdgeDrawerShortcut")
        let repaired = ClipboardRevealSettings(defaults: defaults)
        check(repaired.drawerAvailability == .visibleTab && repaired.drawerShortcut == .defaultDrawer, "corrupt persisted settings normalize safely")
        defaults.set(try JSONEncoder().encode(ClipboardShortcut.defaultDrawer), forKey: "ClipEdgeQuickLookShortcut")
        defaults.set(try JSONEncoder().encode(ClipboardShortcut.defaultDrawer), forKey: "ClipEdgeDrawerShortcut")
        let collision = ClipboardRevealSettings(defaults: defaults)
        check(collision.quickLookShortcut == .defaultDrawer && collision.drawerShortcut == .alternateDrawer, "persisted collision preserves existing Quick Look and selects an available drawer fallback")
        defaults.set(try JSONEncoder().encode(ClipboardShortcut.history), forKey: "ClipEdgeQuickLookShortcut")
        defaults.set(try JSONEncoder().encode(ClipboardShortcut.plainPaste), forKey: "ClipEdgeDrawerShortcut")
        let fixedCollision = ClipboardRevealSettings(defaults: defaults)
        check(fixedCollision.quickLookShortcut == .defaultQuickLook && fixedCollision.drawerShortcut == .defaultDrawer, "persisted conflicts with fixed chords normalize")
    }

    private static func controls() {
        let settings = ClipboardRevealSettings(defaults: nil)
        let controller = ClipboardRevealSettingsController(settings: settings, screenFrame: { NSRect(x: 0, y: 0, width: 2_000, height: 4_000) })
        let content = controller.window!.contentView!
        let c = controller.controls
        let views = descendants(content)
        func press(_ choices: ClipboardPictographChoices, _ name: String) {
            _ = choices.tiles.first { $0.name == name }!.accessibilityPerformPress()
        }
        func arrow(_ code: UInt16) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        }
        let (edge, opens) = (c.edge, c.opensOn)
        let quickLook = c.quickLookShortcut.recorder, drawer = c.drawerShortcut.recorder
        check(edge.tiles[0].isChosen && edge.tiles.filter(\.isChosen).count == 1 && opens.tiles.allSatisfy(\.isEnabled), "a fresh drawer shows its tab, every opening choice available")
        press(edge, "No tab")
        check(settings.drawerAvailability == .hiddenTab && edge.tiles[1].isChosen && !edge.tiles[0].isChosen, "No tab hides the tab and keeps the drawer")
        check(opens.tiles[0].isEnabled && opens.tiles[1].isEnabled && !opens.tiles[2].isEnabled && opens.tiles[2].toolTip == ClipboardSettingsText.Why.clickNeedsTab,
              "without a tab, Click is dimmed and says why")
        settings.mode = .click
        check(settings.mode == .click && opens.tiles[2].isChosen && !opens.tiles[2].isEnabled && settings.behavior == .instant,
              "no tab keeps a saved Click, shown chosen but dimmed, while touch opens the drawer")
        settings.mode = .delayed
        check(c.delayTuner.isEnabled && c.dismissalTuner.isEnabled, "the hidden edge keeps both timing fields")
        press(edge, "Off")
        check(settings.drawerAvailability == .disabled && edge.tiles[2].isChosen, "Off turns the drawer off")
        check(!opens.tiles.contains(where: \.isEnabled) && !c.delayTuner.isEnabled && !c.dismissalTuner.isEnabled && c.openingDuration.isEnabled,
              "a drawer that is off dims how it opens and closes, not how it slides")
        check(c.dismissalTuner.toolTip == "The drawer is off.", "and says so")
        press(edge, "Tab")
        check(settings.drawerAvailability == .visibleTab && opens.tiles.allSatisfy(\.isEnabled), "Tab brings the drawer and every opening choice back")
        controller.window!.makeFirstResponder(edge)
        edge.keyDown(with: arrow(124))
        check(settings.drawerAvailability == .hiddenTab && edge.active == 1, "→ on the Edge pictures moves the choice to No tab")
        edge.keyDown(with: arrow(124)); edge.keyDown(with: arrow(124))
        check(settings.drawerAvailability == .disabled && edge.active == 2, "and on to Off, stopping at the last")
        edge.keyDown(with: arrow(123)); edge.keyDown(with: arrow(123))
        check(settings.drawerAvailability == .visibleTab, "← walks back to Tab")
        settings.drawerAvailability = .disabled
        controller.window!.makeFirstResponder(opens)
        check(controller.window!.firstResponder !== opens, "with the drawer off, Opens on takes no keyboard")
        settings.drawerAvailability = .visibleTab

        var active: ClipboardShortcut? = .defaultDrawer
        var registrations = 0
        var rejection: OSStatus = noErr
        let hotkey = ClipboardHotKey(registrar: { code, flags, _ in
            registrations += 1
            guard rejection == noErr else { return .failed(rejection) }
            let candidate = ClipboardShortcut(keyCode: code, modifiers: flags)!
            active = candidate
            return .registered(cancel: { if active == candidate { active = nil } })
        })
        _ = hotkey.register(shortcut: settings.drawerShortcut)
        controller.onDrawerShortcutChange = { hotkey.register(shortcut: $0) }
        for candidate in [ClipboardShortcut.history, .plainPaste, settings.quickLookShortcut] {
            drawer.onRecord?(candidate)
            check(registrations == 1 && active == .defaultDrawer && settings.drawerShortcut == .defaultDrawer, "own-command collision leaves registrar and saved shortcut untouched")
        }
        let replacement = ClipboardShortcut(keyCode: 40, modifiers: [.control, .command])!
        rejection = -9878
        drawer.onRecord?(replacement)
        check(active == .defaultDrawer && settings.drawerShortcut == .defaultDrawer && drawer.shortcut == .defaultDrawer, "OS rejection preserves live lease, preference and displayed shortcut")
        check(c.drawerShortcut.label.stringValue == "Taken by another app" && c.drawerShortcut.label.toolTip?.contains("(-9878)") == true,
              "the OS conflict shows in the row's label, its code in the detail")
        rejection = noErr
        drawer.onRecord?(replacement)
        check(active == replacement && settings.drawerShortcut == replacement && drawer.shortcut == replacement, "accepted recorder replaces live lease and saved/displayed shortcut together")
        let priorRegistrations = registrations
        var quickLookRegistration = false
        controller.onShortcutChange = { _ in quickLookRegistration = true; return noErr }
        quickLook.onRecord?(replacement)
        check(!quickLookRegistration && settings.quickLookShortcut == .defaultQuickLook && registrations == priorRegistrations, "reverse collision rejected before Quick Look registrar")
        let reset = views.compactMap { $0 as? NSButton }.first { $0.accessibilityLabel()?.hasPrefix("Restore Show / Hide Clipboard") == true }!
        check(reset === c.drawerShortcut.resetButton && reset.isEnabled && c.drawerShortcut.resetButton.name.isEmpty && reset.toolTip == "Default: ⌃⌥⌘Space",
              "the row's ↺ is a picture, offered while the shortcut differs from its default, which it names on hover")
        _ = reset.sendAction(reset.action, to: reset.target)
        check(active == .defaultDrawer && settings.drawerShortcut == .defaultDrawer && !reset.isEnabled, "↺ takes the same registration path, then dims")
        var recordingChanges: [Bool] = []
        controller.onRecordingChange = { recordingChanges.append($0) }
        _ = drawer.sendAction(drawer.action, to: drawer.target)
        check(controller.isRecordingShortcut && drawer.accessibilityLabel() == "Show / Hide Clipboard global shortcut", "drawer recorder is accessibly named and blocks other commands during recording")
        check(recordingChanges == [true], "starting recorder requests global shortcut suspension")
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                     context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)!
        drawer.keyDown(with: escape)
        check(!controller.isRecordingShortcut && settings.drawerShortcut == .defaultDrawer, "Escape cancels drawer recording without changing its shortcut")
        check(recordingChanges == [true, false], "Escape restores global shortcuts")
        _ = quickLook.sendAction(quickLook.action, to: quickLook.target)
        controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: controller.window))
        check(!controller.isRecordingShortcut && recordingChanges.suffix(2) == [true, false], "leaving Settings cancels recording and restores shortcuts")
        _ = drawer.sendAction(drawer.action, to: drawer.target)
        var closings = 0
        controller.onClose = { closings += 1 }
        controller.close()
        check(!controller.isRecordingShortcut && recordingChanges.suffix(2) == [true, false], "closing Settings restores shortcuts")
        check(closings == 1, "close() tells the drawer Settings closed, once")
        let escaped = ClipboardRevealSettingsController(settings: ClipboardRevealSettings(defaults: nil))
        escaped.onClose = { closings += 1 }
        escaped.cancelOperation(nil)
        check(closings == 2, "so does Esc, through cancelOperation")
        let tipped = ClipboardRevealSettingsController(settings: ClipboardRevealSettings(defaults: nil))
        tipped.onClose = { closings += 1 }
        tipped.controls.infos.edge.open()
        tipped.cancelOperation(nil)
        check(closings == 2 && !tipped.controls.infos.edge.isOpen, "with a linktip open, Esc closes the linktip first")
        tipped.cancelOperation(nil)
        check(closings == 3, "and the next Esc closes Settings")
        for state in ClipboardDrawerAvailability.allCases {
            settings.drawerAvailability = state
            content.layoutSubtreeIfNeeded()
            for control in [edge, drawer, quickLook, c.magnetSwitch] as [NSView] {
                let frame = control.convert(control.bounds, to: content)
                check(!control.hasAmbiguousLayout && frame.width > 0 && frame.height > 0 && content.bounds.contains(frame), "settings controls fit in every drawer mode")
            }
        }
        print("Settings fixture: \(Int(controller.window!.frame.width)) × \(Int(controller.window!.frame.height)) points; screen \(Int(NSScreen.main!.visibleFrame.height)) points high")
    }

    private static func smallDisplay() {
        let available = NSRect(x: 0, y: 0, width: 1024, height: 680)
        let settings = ClipboardRevealSettings(defaults: nil)
        let controller = ClipboardRevealSettingsController(settings: settings, screenFrame: { available })
        settings.drawerAvailability = .hiddenTab
        let window = controller.window!
        let scroll = window.contentView!.subviews.compactMap { $0 as? NSScrollView }.first!
        let document = scroll.documentView!
        check(window.frame.height <= available.height && window.frame.minY >= available.minY && window.frame.maxY <= available.maxY, "settings fit a small display without hiding the title bar")
        check(document.frame.height > scroll.contentSize.height && scroll.hasVerticalScroller, "small display keeps all settings in a scrollable document")
        scroll.contentView.scroll(to: NSPoint(x: 0, y: document.frame.height - scroll.contentSize.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        check(scroll.documentVisibleRect.maxY >= document.frame.maxY - 1, "the bottom of all settings remains reachable")
    }
}
