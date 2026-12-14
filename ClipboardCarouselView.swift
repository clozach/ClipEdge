import AppKit
import QuickLookUI

final class ClipboardCarouselView: ClipboardSurfaceView {
    private let swatch = ClipboardSwatchView(frame: .zero)
    private let preview = QLPreviewView(frame: .zero, style: .normal)!
    private let face = NSView()
    let raw: ClipboardRawDataView
    private let rawHost: ClipboardZoomHost
    var textScale: CGFloat = 1 {
        didSet {
            guard textScale != oldValue else { return }
            applyTextScale()
        }
    }
    let flip: ClipboardFlipView
    let flipButton: ClipboardFlipButton
    var allowsFlip = false {
        didSet {
            flipButton.isHidden = !allowsFlip
            if !allowsFlip { flip.show(.front) }
            needsLayout = true
        }
    }
    var showsRawData: Bool { allowsFlip && flip.side == .back }
    private weak var entry: ClipboardEntry?
    private let previous = ClipboardButton("", image: ClipboardIcons.previous, shortcut: ClipboardKeyLabel(shown: "←", spoken: "Left Arrow"))
    private let next = ClipboardButton("", image: ClipboardIcons.next, shortcut: ClipboardKeyLabel(shown: "→", spoken: "Right Arrow"))
    private let close = ClipboardButton("", image: ClipboardIcons.delete)
    private let position = NSTextField(labelWithString: "")
    private let stamp = NSTextField(labelWithString: "")
    private let meta = NSTextField(wrappingLabelWithString: "")
    private let fileMenu = NSPopUpButton()
    private var urls: [URL] = []
    private(set) var entryID: UUID?
    var onNavigate: ((Int) -> Void)?
    var onClose: (() -> Void)?

    init(entry: ClipboardEntry, urls: [URL], position index: Int, count: Int, keymap: ClipboardKeymap = .drawer) {
        self.entry = entry
        raw = ClipboardRawDataView(keymap: keymap)
        rawHost = ClipboardZoomHost(raw)
        flip = ClipboardFlipView(front: face, back: rawHost)
        flipButton = ClipboardFlipButton(keymap: keymap)
        super.init(frame: NSRect(x: 0, y: 0, width: 420, height: 340))
        surface = .card(radius: 12, clips: true)
        preview.autostarts = false
        stamp.textColor = .secondaryLabelColor
        meta.textColor = .secondaryLabelColor
        meta.lineBreakMode = .byCharWrapping
        meta.maximumNumberOfLines = 3
        meta.cell?.truncatesLastVisibleLine = true
        position.alignment = .center
        applyTextScale()
        position.textColor = .secondaryLabelColor
        for (button, action, help) in [(previous, #selector(back), "Previous clipboard item (←)"), (next, #selector(forward), "Next clipboard item (→)"), (close, #selector(dismiss), "Drop cursor magnet")] {
            button.target = self; button.action = action
            button.refusesFirstResponder = true
            button.spokenLabel = help.replacingOccurrences(of: "←", with: "Left Arrow").replacingOccurrences(of: "→", with: "Right Arrow"); button.toolTip = help
        }
        fileMenu.target = self; fileMenu.action = #selector(selectFile)
        fileMenu.setAccessibilityLabel("Files in this clipboard item")
        [preview, swatch].forEach(face.addSubview)
        flipButton.isHidden = true
        flipButton.onPress = { [weak self] in self?.turnOver() }
        flip.onTurn = { [weak self] side in
            guard let self else { return }
            if side == .back { self.raw.keepShowing(self.entry) }
            self.flipButton.reflect(side)
            self.needsLayout = true
        }
        [flip, stamp, meta, position, previous, next, close, flipButton, fileMenu].forEach(addSubview)
        update(entry: entry, urls: urls, position: index, count: count)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func update(entry: ClipboardEntry, urls: [URL], position index: Int, count: Int) {
        self.entry = entry
        if flip.side == .back { raw.keepShowing(entry) }
        swatch.color = entry.swatchColor
        swatch.setAccessibilityLabel(entry.readableText)
        preview.isHidden = swatch.color != nil
        stamp.stringValue = entry.dateTimeStamp
        stamp.toolTip = entry.fullDateTimeStamp
        meta.stringValue = entry.metadata.lines.joined(separator: "\n")
        meta.toolTip = meta.stringValue
        meta.isHidden = meta.stringValue.isEmpty
        position.attributedStringValue = (ClipboardHint("\(index + 1) of \(count)   ·   ") + .key(ClipboardKeyLabel(shown: "←", spoken: "Left Arrow")) + " "
            + .key(ClipboardKeyLabel(shown: "→", spoken: "Right Arrow")) + " browse").attributed(font: position.font ?? .systemFont(ofSize: 11), color: .secondaryLabelColor, alignment: .center)
        previous.isEnabled = count > 1; next.isEnabled = count > 1
        if entryID != entry.id || self.urls != urls {
            entryID = entry.id
            self.urls = urls
            fileMenu.removeAllItems()
            fileMenu.addItems(withTitles: urls.map(\.lastPathComponent))
            fileMenu.isHidden = urls.count < 2
            selectFile()
        }
        needsLayout = true
    }
    func turn(to side: ClipboardFlipView.Side, animated: Bool = true) {
        guard allowsFlip else { return }
        flip.turn(to: side, animated: animated)
    }
    func turnOver() { turn(to: flip.side.other) }

    private func applyTextScale() {
        stamp.font = .systemFont(ofSize: 11 * textScale)
        meta.font = .systemFont(ofSize: 10 * textScale)
        position.font = .systemFont(ofSize: 11 * textScale)
        flipButton.font = .systemFont(ofSize: ClipboardDesign.Text.label * textScale)
        flipButton.reflect(flip.side)
        rawHost.scale = textScale
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let s = textScale
        let control = ClipboardDesign.Height.control * s, pad = 2 * ClipboardDesign.Padding.button * s
        close.frame = NSRect(x: bounds.width - 12 - control, y: bounds.height - 8 * s - control, width: control, height: control)
        let turnWidth = flipButton.isHidden ? 0 : ceil(flipButton.contentWidth + pad)
        flipButton.frame = NSRect(x: close.frame.minX - ClipboardDesign.Gap.related * s - turnWidth, y: close.frame.minY, width: turnWidth, height: control)
        stamp.frame = NSRect(x: 12, y: bounds.height - 28 * s, width: (flipButton.isHidden ? bounds.width - 42 * s : flipButton.frame.minX - 8) - 12, height: 18 * s)
        let filesHeight: CGFloat = urls.count > 1 ? 28 : 0
        let metaWidth = bounds.width - 24
        let metaHeight = meta.isHidden ? 0 : min(39 * s, ceil(meta.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: metaWidth, height: 1_000)).height ?? 13 * s)) + 4
        meta.frame = NSRect(x: 12, y: bounds.height - 32 * s - metaHeight, width: metaWidth, height: metaHeight)
        let bottom = 40 * s
        flip.frame = NSRect(x: 1, y: bottom + filesHeight, width: bounds.width - 2, height: max(0, bounds.height - bottom - 34 * s - filesHeight - metaHeight))
        preview.frame = NSRect(origin: .zero, size: flip.frame.size)
        let side = min(240, preview.frame.width - 28, preview.frame.height - 28)
        swatch.frame = NSRect(x: preview.frame.midX - side / 2, y: preview.frame.midY - side / 2, width: side, height: side)
        fileMenu.frame = NSRect(x: 12, y: bottom + 1, width: bounds.width - 24, height: 25)
        previous.frame = NSRect(x: 12, y: 9 * s, width: control, height: control)
        next.frame = NSRect(x: bounds.width - 12 - control, y: 9 * s, width: control, height: control)
        position.frame = NSRect(x: previous.frame.maxX + 2, y: 11 * s, width: max(0, next.frame.minX - 2 - previous.frame.maxX - 2), height: 18 * s)
    }
    func closePreview() {
        preview.previewItem = nil
        raw.show(nil)
    }
    @objc private func selectFile() {
        guard urls.indices.contains(fileMenu.indexOfSelectedItem) else { return }
        preview.previewItem = urls[fileMenu.indexOfSelectedItem] as NSURL
        preview.refreshPreviewItem()
    }
    @objc private func back() { onNavigate?(-1) }
    @objc private func forward() { onNavigate?(1) }
    @objc private func dismiss() { onClose?() }
}
