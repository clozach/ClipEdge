import AppKit

final class ClipboardFlipButton: ClipboardButton {
    var onPress: (() -> Void)?
    private(set) var side: ClipboardFlipView.Side = .front
    private let keymap: ClipboardKeymap

    init(keymap: ClipboardKeymap) {
        self.keymap = keymap
        super.init(frame: .zero)
        refusesFirstResponder = true
        target = self
        action = #selector(pressed)
        reflect(.front)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static func name(for side: ClipboardFlipView.Side) -> String { side == .front ? "Raw data" : "Preview" }
    static func help(for side: ClipboardFlipView.Side) -> String {
        side == .front ? "Turn the card over: every flavor this copy holds, as copied, each part selectable and copyable"
            : "Turn the card back to its preview"
    }

    func reflect(_ side: ClipboardFlipView.Side) {
        self.side = side
        let name = Self.name(for: side)
        keyedTitle = keymap.keyed(name, .flip)
        toolTip = Self.help(for: side) + (keymap.spoken(.flip).map { " (\($0))" } ?? "")
        setAccessibilityHelp(Self.help(for: side))
    }

    @objc private func pressed() { onPress?() }
}
