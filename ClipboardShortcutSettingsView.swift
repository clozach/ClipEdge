import AppKit

// Spec: design-system.md § Settings; checks: tests/DrawerSettingsTests.swift, tests/RevealTests.swift.
final class ClipboardShortcutSettingsView: NSView {
    let recorder = ClipboardShortcutRecorder(frame: .zero)
    let resetButton = ClipboardButton("", image: ClipboardIcons.symbol("arrow.counterclockwise", pointSize: 12))
    let label: NSTextField
    let name: String
    var onChange: ((ClipboardShortcut) -> Void)?
    private let defaultShortcut: ClipboardShortcut
    private(set) var isError = false
    static let recorderWidth: CGFloat = 124

    init(name: String, symbol: String, actionName: String, defaultShortcut: ClipboardShortcut) {
        self.name = name
        self.defaultShortcut = defaultShortcut
        label = ClipboardSettingsRow.label(name)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        recorder.actionName = actionName
        recorder.onRecord = { [weak self] in self?.onChange?($0) }
        recorder.onValidationError = { [weak self] in self?.showMessage($0.isEmpty ? nil : $0, error: true) }
        resetButton.target = self
        resetButton.action = #selector(restoreDefault)
        resetButton.spokenLabel = "Restore \(actionName) shortcut to \(defaultShortcut.accessibilityDescription)"
        resetButton.toolTip = "Default: \(defaultShortcut.displayString)"
        recorder.translatesAutoresizingMaskIntoConstraints = false
        recorder.widthAnchor.constraint(equalToConstant: Self.recorderWidth).isActive = true
        let row = ClipboardSettingsRow.control(label, icon: ClipboardSettingsRow.icon(symbol), controls: [recorder, resetButton])
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor)])
        recorder.nextKeyView = resetButton
    }

    required init?(coder: NSCoder) { fatalError("Use init(name:symbol:actionName:defaultShortcut:)") }

    var shortcut: ClipboardShortcut {
        get { recorder.shortcut }
        set {
            recorder.shortcut = newValue
            resetButton.isEnabled = newValue != defaultShortcut
        }
    }

    func showMessage(_ text: String?, error: Bool = false, detail: String? = nil) {
        isError = text != nil && error
        label.stringValue = text ?? name
        label.textColor = text == nil ? .labelColor : error ? .systemRed : .secondaryLabelColor
        label.toolTip = detail
    }

    @objc private func restoreDefault() { onChange?(defaultShortcut) }
}
