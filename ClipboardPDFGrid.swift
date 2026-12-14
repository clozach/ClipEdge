import AppKit
import PDFKit

/// Keep page views only for the visible rows, even for a book with thousands of pages.
final class ClipboardPDFGrid: NSScrollView {
    private final class ContactSheet: NSView {
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            ClipboardDesign.Fill.label(ClipboardDesign.Fill.button).setFill()
            dirtyRect.fill()
        }
    }
    private let sheet = ContactSheet()
    private let document: PDFDocument
    private var columns: Int { min(3, document.pageCount) }
    private var rows: Int { (document.pageCount + columns - 1) / columns }
    private var rowHeight: CGFloat = 0
    private var selected = 0
    private var highlight: PDFSelection?
    private var observer: NSObjectProtocol?
    private(set) var thumbnails = [Int: ClipboardPDFThumbnail]()
    var matchingPages: Set<Int>? { didSet { refresh() } }
    var onChoose: ((Int) -> Void)?

    init(_ document: PDFDocument) {
        self.document = document
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        borderType = .noBorder
        documentView = sheet
        wantsLayer = true
        layer?.cornerRadius = ClipboardDesign.Radius.control
        layer?.masksToBounds = true
        contentView.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
            object: contentView, queue: nil) { [weak self] _ in self?.refresh() }
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    override func layout() {
        super.layout()
        let size = contentSize
        guard size.width > 0, size.height > 0 else { return }
        let height = max(72, floor(size.height / CGFloat(min(rows, 2))))
        let extent = NSSize(width: size.width, height: max(size.height, height * CGFloat(rows)))
        guard extent != sheet.frame.size || rowHeight != height else { return }
        rowHeight = height
        sheet.setFrameSize(extent)
        revealSelection()
    }

    func select(_ index: Int, highlight: PDFSelection?) {
        selected = index
        self.highlight = highlight
        revealSelection()
    }

    private func revealSelection() {
        guard rowHeight > 0 else { return }
        sheet.scrollToVisible(NSRect(x: 0, y: CGFloat(selected / columns) * rowHeight, width: 1, height: rowHeight))
        refresh()
    }

    private func refresh() {
        guard rowHeight > 0, sheet.bounds.width > 0 else { return }
        let visible = contentView.bounds
        let start = max(0, Int(floor(visible.minY / rowHeight)) * columns)
        let end = min(document.pageCount, Int(ceil(visible.maxY / rowHeight)) * columns)
        guard start < end else { return }
        for (index, button) in thumbnails where !(start..<end).contains(index) {
            button.removeFromSuperview()
            thumbnails[index] = nil
        }
        let width = floor(min(sheet.bounds.width / CGFloat(columns), rowHeight * 1.45))
        let left = floor((sheet.bounds.width - width * CGFloat(columns)) / 2)
        for index in start..<end {
            guard let page = document.page(at: index) else { continue }
            let button = thumbnails[index] ?? ClipboardPDFThumbnail(page, index: index, target: self, action: #selector(choose))
            if button.superview == nil { thumbnails[index] = button; sheet.addSubview(button) }
            let cell = NSRect(x: left + CGFloat(index % columns) * width, y: CGFloat(index / columns) * rowHeight,
                              width: width, height: rowHeight)
            button.display(in: cell, selected: index == selected, highlight: index == selected ? highlight : nil,
                           dim: matchingPages?.contains(index) == false)
        }
    }

    @objc private func choose(_ sender: NSButton) { onChoose?(sender.tag) }
}

final class ClipboardPDFThumbnail: NSButton {
    private let preview = ClipboardPDFPage()
    private let size: NSSize

    init(_ page: PDFPage, index: Int, target: AnyObject, action: Selector) {
        size = page.bounds(for: .cropBox).applying(page.transform(for: .cropBox)).standardized.size
        super.init(frame: .zero)
        tag = index
        title = ""
        isBordered = false
        refusesFirstResponder = true
        self.target = target
        self.action = action
        toolTip = "Enlarge page \(index + 1)"
        setAccessibilityLabel(toolTip)
        preview.currentPage = page
        addSubview(preview)
    }
    required init?(coder: NSCoder) { fatalError() }

    func display(in cell: NSRect, selected: Bool, highlight: PDFSelection?, dim: Bool) {
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(max(0, cell.width - 16) / size.width, (cell.height - 12) / size.height)
        let w = floor(size.width * scale), h = floor(size.height * scale)
        frame = NSRect(x: floor(cell.midX - w/2) - 3, y: floor(cell.midY - h/2) - 3, width: w + 6, height: h + 6)
        preview.frame = bounds.insetBy(dx: 3, dy: 3)
        preview.highlight = highlight
        preview.alphaValue = dim ? 0.35 : 1
        state = selected ? .on : .off
        setAccessibilitySelected(selected)
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func draw(_ dirtyRect: NSRect) {
        if state == .on || isHighlighted {
            NSColor.controlAccentColor.setStroke()
            let outline = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
            outline.lineWidth = 2
            outline.stroke()
        }
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowColor = .black.withAlphaComponent(0.18)
        shadow.set()
        NSColor.white.setFill()
        preview.frame.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}
