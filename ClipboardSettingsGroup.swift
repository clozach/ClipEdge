import AppKit

// Spec: design-system.md § Settings; checks: tests/SettingsWindowTests.swift.
final class ClipboardSettingsGroup: NSView {
    let title: NSTextField
    let box = ClipboardSurfaceView(frame: .zero)
    let rows: [NSView]
    private(set) var hairlines: [NSView] = []

    init(_ name: String, info: ClipboardInfoButton? = nil, accessory: NSView? = nil, rows: [NSView]) {
        title = NSTextField(labelWithString: name)
        self.rows = rows
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        title.font = .systemFont(ofSize: ClipboardDesign.Text.label, weight: .semibold)
        title.setAccessibilityRole(.staticText)
        box.surface = ClipboardSurface(fill: .init(color: ClipboardDesign.Fill.label(ClipboardDesign.Fill.group)), radius: ClipboardDesign.Radius.group)
        for view in [title, box] + [info, accessory].compactMap({ $0 }) as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let line = NSLayoutGuide()
        addLayoutGuide(line)
        let inset = ClipboardDesign.groupInset
        var constraints = [
            line.topAnchor.constraint(equalTo: topAnchor), line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: max(ClipboardDesign.Settings.titleLine, accessory?.intrinsicContentSize.height ?? 0)),
            title.leadingAnchor.constraint(equalTo: leadingAnchor), title.centerYAnchor.constraint(equalTo: line.centerYAnchor),
            box.topAnchor.constraint(equalTo: line.bottomAnchor, constant: ClipboardDesign.Gap.caption),
            box.leadingAnchor.constraint(equalTo: leadingAnchor), box.trailingAnchor.constraint(equalTo: trailingAnchor),
            box.bottomAnchor.constraint(equalTo: bottomAnchor),
        ]
        if let info {
            constraints += [info.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: ClipboardDesign.Gap.caption),
                            info.centerYAnchor.constraint(equalTo: line.centerYAnchor)]
        }
        if let accessory {
            constraints += [accessory.trailingAnchor.constraint(equalTo: trailingAnchor), accessory.centerYAnchor.constraint(equalTo: line.centerYAnchor)]
        }
        var above: NSLayoutYAxisAnchor = box.topAnchor, gap = inset
        for row in rows {
            row.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(row)
            if row !== rows.first {
                let hairline = ClipboardSettingsRow.hairline()
                box.addSubview(hairline)
                hairlines.append(hairline)
                constraints += [hairline.topAnchor.constraint(equalTo: above, constant: ClipboardDesign.Gap.related),
                                hairline.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: inset),
                                hairline.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -inset)]
                above = hairline.bottomAnchor
                gap = ClipboardDesign.Gap.related
            }
            constraints += [row.topAnchor.constraint(equalTo: above, constant: gap),
                            row.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: inset),
                            row.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -inset)]
            above = row.bottomAnchor
        }
        constraints.append(box.bottomAnchor.constraint(equalTo: above, constant: inset))
        NSLayoutConstraint.activate(constraints)
    }
    required init?(coder: NSCoder) { fatalError("Use init(_:info:accessory:rows:)") }
}

enum ClipboardSettingsRow {
    static func hairline() -> NSView {
        let line = ClipboardSurfaceView(frame: .zero)
        line.surface = ClipboardSurface(fill: .init(color: .separatorColor))
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        line.setAccessibilityElement(false)
        return line
    }

    static func label(_ text: String, size: CGFloat = ClipboardDesign.Text.label, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size)
        label.textColor = color
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        return label
    }

    static func icon(_ symbol: String) -> NSImageView {
        let view = NSImageView(image: ClipboardIcons.symbol(symbol, pointSize: 13) ?? NSImage())
        view.contentTintColor = .secondaryLabelColor
        view.translatesAutoresizingMaskIntoConstraints = false
        view.setAccessibilityElement(false)
        NSLayoutConstraint.activate([view.widthAnchor.constraint(equalToConstant: 18), view.heightAnchor.constraint(equalToConstant: ClipboardDesign.Settings.info)])
        return view
    }

    static func control(_ title: NSView, icon: NSView? = nil, info: ClipboardInfoButton? = nil, controls: [NSView]) -> NSView {
        let row = NSView()
        let leading = [icon, title, info].compactMap { $0 }
        (leading + controls).forEach { $0.translatesAutoresizingMaskIntoConstraints = false; row.addSubview($0) }
        var constraints: [NSLayoutConstraint] = []
        var previous: NSLayoutXAxisAnchor = row.leadingAnchor, gap: CGFloat = 0
        for view in leading {
            constraints += [view.leadingAnchor.constraint(equalTo: previous, constant: gap), view.centerYAnchor.constraint(equalTo: row.centerYAnchor)]
            previous = view.trailingAnchor
            gap = ClipboardDesign.Gap.caption
        }
        var after: NSLayoutXAxisAnchor = row.trailingAnchor
        for view in controls.reversed() {
            constraints += [view.trailingAnchor.constraint(equalTo: after, constant: after == row.trailingAnchor ? 0 : -ClipboardDesign.Gap.related),
                            view.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                            view.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
                            view.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor)]
            after = view.leadingAnchor
        }
        let tallest = (leading + controls).map { $0.fittingSize.height }.max() ?? ClipboardDesign.Height.control
        constraints += [previous.constraint(lessThanOrEqualTo: after, constant: -ClipboardDesign.Gap.related),
                        row.heightAnchor.constraint(equalToConstant: max(ClipboardDesign.Height.control, ceil(tallest)))]
        NSLayoutConstraint.activate(constraints)
        return row
    }

    static func stacked(_ title: String, info: ClipboardInfoButton? = nil, accessory: NSView? = nil, content: NSView) -> NSView {
        let row = NSView(), label = Self.label(title)
        let line = NSLayoutGuide()
        row.addLayoutGuide(line)
        ([label, content] + [info, accessory].compactMap { $0 }).forEach { $0.translatesAutoresizingMaskIntoConstraints = false; row.addSubview($0) }
        var constraints = [
            line.topAnchor.constraint(equalTo: row.topAnchor), line.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: max(ClipboardDesign.Settings.titleLine, accessory?.fittingSize.height ?? 0)),
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor), label.centerYAnchor.constraint(equalTo: line.centerYAnchor),
            content.topAnchor.constraint(equalTo: line.bottomAnchor, constant: ClipboardDesign.Gap.related),
            content.leadingAnchor.constraint(equalTo: row.leadingAnchor), content.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: row.bottomAnchor),
        ]
        if let info {
            constraints += [info.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: ClipboardDesign.Gap.caption),
                            info.centerYAnchor.constraint(equalTo: line.centerYAnchor)]
        }
        if let accessory {
            constraints += [accessory.trailingAnchor.constraint(equalTo: row.trailingAnchor), accessory.centerYAnchor.constraint(equalTo: line.centerYAnchor)]
        }
        NSLayoutConstraint.activate(constraints)
        return row
    }

    static func fields(_ tuners: [ClipboardTuner], columns: Int) -> NSStackView {
        let fillers = (tuners.count..<max(tuners.count, columns)).map { _ in NSView() }
        let row = NSStackView(views: tuners + fillers)
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.alignment = .bottom
        row.spacing = ClipboardDesign.Gap.related
        return row
    }
}
