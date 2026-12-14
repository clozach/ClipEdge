import AppKit

// Spec: design-system.md § Settings; checks: tests/ReleaseSettingsTests.swift.
@MainActor
final class ClipboardRevealSettingsUpdates: NSView {
    let automatic = NSSwitch()
    let check = ClipboardButton("Check for Updates Now")
    let status = NSTextField(wrappingLabelWithString: "Automatic updates are off.")
    private var controller: UpdateController?
    static let statusFont = NSFont.systemFont(ofSize: ClipboardDesign.Text.caption)
    static var statusHeight: CGFloat { ceil(NSLayoutManager().defaultLineHeight(for: statusFont) * 3) }
    static var height: CGFloat { ClipboardDesign.Height.control + 2 * ClipboardDesign.Gap.related + 1 + statusHeight }

    init() {
        super.init(frame: .zero)
        status.font = Self.statusFont
        status.textColor = .secondaryLabelColor
        status.maximumNumberOfLines = 3
        automatic.controlSize = .small
        automatic.target = self
        automatic.action = #selector(toggle)
        automatic.setAccessibilityLabel(ClipboardSettingsText.automatic)
        check.target = self
        check.action = #selector(checkNow)
        automatic.setAccessibilityIdentifier("updates.automatic")
        check.setAccessibilityIdentifier("updates.check")
        status.setAccessibilityIdentifier("updates.status")
        let first = ClipboardSettingsRow.control(ClipboardSettingsRow.label(ClipboardSettingsText.automatic), controls: [automatic])
        let hairline = ClipboardSettingsRow.hairline()
        for view in [first, hairline, status, check] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let gap = ClipboardDesign.Gap.related
        let snug = heightAnchor.constraint(equalToConstant: Self.height)
        snug.priority = .defaultHigh
        NSLayoutConstraint.activate([
            snug,
            first.topAnchor.constraint(equalTo: topAnchor), first.leadingAnchor.constraint(equalTo: leadingAnchor),
            first.trailingAnchor.constraint(equalTo: trailingAnchor),
            hairline.topAnchor.constraint(equalTo: first.bottomAnchor, constant: gap), hairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            status.topAnchor.constraint(equalTo: hairline.bottomAnchor, constant: gap), status.leadingAnchor.constraint(equalTo: leadingAnchor),
            status.heightAnchor.constraint(equalToConstant: Self.statusHeight),
            status.trailingAnchor.constraint(equalTo: check.leadingAnchor, constant: -gap),
            check.trailingAnchor.constraint(equalTo: trailingAnchor), check.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            check.widthAnchor.constraint(equalToConstant: check.width(fitting: ["Check for Updates Now", "Install Update and Reopen",
                                                                                 "Rebuild to Update", "Get the Self-Updating Release…"])),
        ])
        automatic.isEnabled = false
        check.isEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    func bind(_ controller: UpdateController) {
        self.controller = controller
        controller.observe(owner: self) { [weak self] in self?.refresh() }
    }

    private func refresh() {
        guard let controller else { return }
        let isMaintainer = controller.availability == .blocked(.maintainerCopy)
        automatic.isEnabled = !isMaintainer
        automatic.state = !isMaintainer && controller.preference == .automatic ? .on : .off
        let snapshot = UpdateStatus.Snapshot(productName: controller.productName, version: controller.runningVersion,
            availability: controller.availability, preference: controller.preference, phase: controller.phase,
            lastUpdate: controller.lastUpdate, canGoBack: controller.canGoBack, now: controller.now)
        status.stringValue = UpdateStatus.line(snapshot)
        status.toolTip = status.stringValue
        switch (controller.availability, controller.phase) {
        case (.available, .resting): check.isEnabled = true; check.title = "Check for Updates Now"
        case (.available, .ready): check.isEnabled = true; check.title = "Install Update and Reopen"
        case (.available, _): check.isEnabled = false; check.title = "Check for Updates Now"
        case (.blocked(.maintainerCopy), _): check.isEnabled = false; check.title = "Rebuild to Update"
        case (.blocked, _): check.isEnabled = true; check.title = "Get the Self-Updating Release…"
        }
    }

    @objc private func toggle() {
        guard let controller, controller.availability != .blocked(.maintainerCopy) else { return }
        controller.choose(automatic.state == .on ? .automatic : .manual)
        controller.tick()
    }

    @objc private func checkNow() {
        guard let controller, controller.availability != .blocked(.maintainerCopy) else { return }
        if case .blocked = controller.availability { NSWorkspace.shared.open(UpdateMenu.releasePage); return }
        if case .ready = controller.phase {
            if let failure = controller.installNow() {
                status.stringValue = UpdateStatus.message(for: failure, productName: controller.productName)
                status.toolTip = status.stringValue
            }
            return
        }
        if controller.preference == .unasked { controller.choose(.manual) }
        Task { await controller.check() }
    }
}
