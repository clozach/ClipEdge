import AppKit

// Checks: tests/TunerTests.swift (field editing, leaving a field), tests/SettingsWindowTests.swift.
final class SettingsPanel: NSPanel {
    var editingPasteboard = NSPasteboard.general
    var tuners: () -> [ClipboardTuner] = { [] }
    override var canBecomeKey: Bool { ClipboardWindow.mayBecomeKey(self) && super.canBecomeKey }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, let holder = tuners().first(where: \.hasKeyboardFocus), let content = contentView,
           let pressed = content.superview?.hitTest(event.locationInWindow), pressed.isDescendant(of: content),
           !holder.keepsKeyboard(forPressOn: pressed) {
            makeFirstResponder(nil)
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        super.performKeyEquivalent(with: event) || ClipboardFieldEditing.perform(event, in: self, pasteboard: editingPasteboard)
            || tuners().contains { $0.performHoveredChord(event) }
    }

    override func keyDown(with event: NSEvent) {
        guard event.keyCode == 53, event.chordModifiers.isEmpty,
              let controller = windowController else { return super.keyDown(with: event) }
        if !event.isARepeat { controller.cancelOperation(self) }
    }
}

final class SettingsDocumentView: NSView {
    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(nil) }
}
