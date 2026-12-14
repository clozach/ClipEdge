import AppKit

// Spec: ../../magnet-frame-editor/src/frame-kit-ui.mjs; checks: tests/MagnetFrameTests.swift.
final class ClipboardFrameEditorButton: ClipboardButton {
    var run: () -> Void = {}
    @objc func press() { run() }
}

final class ClipboardFrameEditorPanel: NSView {
    private(set) var buttons: [String: ClipboardFrameEditorButton] = [:]
    private var ordered: [ClipboardFrameEditorButton] = []
    let heading = NSTextField(labelWithString: "")
    let status = NSTextField(labelWithString: "")
    private static let inset = ClipboardDesign.groupInset, spacing = ClipboardDesign.Gap.related

    func bind(_ editor: ClipboardFrameEditor) {
        let actions: [(String, String, String, String, () -> Void)] = MagnetFrameStyling.Preset.allCases.map { preset in
            ("preset\(preset.rawValue)", preset.label, "\(preset.rawValue)", "\(preset.rawValue)", { editor.preset(preset) })
        } + [
            ("builtIn", "Built-in", "0", "0", editor.builtIn),
            ("defaultOrder", "Default order", "D", "D", editor.defaultOrder),
            ("redefine", "Redefine kind", "⇧R", "Shift-R", editor.redefine),
            ("reset", "Reset", "⇧X", "Shift-X", editor.reset),
            ("undo", "Undo", "⌘Z", "Command-Z", { editor.step(undo: true) }),
            ("redo", "Redo", "⇧⌘Z", "Shift-Command-Z", { editor.step(undo: false) }),
            ("next", "Next control", "⇥", "Tab", { editor.retarget(by: 1) }),
            ("done", "Done", "Esc", "Escape", editor.close),
        ]
        for (id, name, shown, spoken, run) in actions {
            let button = ClipboardFrameEditorButton(name, shortcut: ClipboardKeyLabel(shown: shown, spoken: spoken))
            button.target = button
            button.action = #selector(ClipboardFrameEditorButton.press)
            button.run = run
            buttons[id] = button
            ordered.append(button)
            addSubview(button)
        }
        for label in [heading, status] {
            label.font = .systemFont(ofSize: label === heading ? ClipboardDesign.Text.label : ClipboardDesign.Text.caption,
                                     weight: label === heading ? .semibold : .regular)
            label.textColor = label === heading ? .labelColor : .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
            addSubview(label)
        }
        update(editor)
    }

    func update(_ editor: ClipboardFrameEditor) {
        let kind = editor.target?.instance.kind, names = editor.overrideNames
        let follows = kind.map { editor.store.styles.types[$0.rawValue] == nil ? "built-in placement" : "\($0.name.lowercased())' frame" } ?? ""
        heading.stringValue = editor.target.map { target in
            "\(target.instance.kind.name) · \(target.anchors.map(\.key.shown).joined(separator: " ")) · " + (names.isEmpty ? "follows \(follows)" : "overrides: \(names.joined(separator: ", "))")
        } ?? "Nothing to edit"
        status.stringValue = editor.status
        buttons["redefine"]?.isEnabled = !names.isEmpty
        buttons["reset"]?.isEnabled = !names.isEmpty
        buttons["undo"]?.isEnabled = !editor.done.isEmpty
        buttons["redo"]?.isEnabled = !editor.undone.isEmpty
        superview?.needsLayout = true
    }

    func place(in bounds: NSRect, avoiding target: NSRect?) {
        let width = min(bounds.width - 2 * Self.spacing, 460) - 2 * Self.inset
        var rows: [[ClipboardFrameEditorButton]] = [[]], used: CGFloat = 0
        for button in ordered {
            let w = button.intrinsicContentSize.width
            if !rows[rows.count - 1].isEmpty, used + Self.spacing + w > width { rows.append([]); used = 0 }
            used += (rows[rows.count - 1].isEmpty ? 0 : Self.spacing) + w
            rows[rows.count - 1].append(button)
        }
        let line = ClipboardDesign.Height.control, text: CGFloat = 16
        let height = 2 * Self.inset + 2 * text + Self.spacing + CGFloat(rows.count) * (line + Self.spacing)
        let below = (target?.midY ?? 0) > bounds.midY
        frame = NSRect(x: bounds.midX - (width + 2 * Self.inset) / 2, y: below ? bounds.minY + Self.spacing : bounds.maxY - Self.spacing - height,
                       width: width + 2 * Self.inset, height: height)
        var y = height - Self.inset - text
        heading.frame = NSRect(x: Self.inset, y: y, width: width, height: text)
        y -= text
        status.frame = NSRect(x: Self.inset, y: y, width: width, height: text)
        y -= Self.spacing
        for row in rows {
            y -= line
            var x = Self.inset
            for button in row {
                button.frame = NSRect(x: x, y: y, width: button.intrinsicContentSize.width, height: line)
                x += button.frame.width + Self.spacing
            }
            y -= Self.spacing
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: ClipboardDesign.Radius.group, yRadius: ClipboardDesign.Radius.group)
        NSColor.windowBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.stroke()
    }
}
