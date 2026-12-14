import AppKit
import PDFKit

/// Draw the page and the active result in the same coordinates, including on rotated sheets.
final class ClipboardPDFPage: NSView {
    var currentPage: PDFPage? { didSet { needsDisplay = true } }
    var highlight: PDFSelection? { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        guard let page = currentPage, let context = NSGraphicsContext.current?.cgContext else { return }
        let box = PDFDisplayBox.cropBox
        let size = page.bounds(for: box).applying(page.transform(for: box)).standardized.size
        guard size.width > 0, size.height > 0, !bounds.isEmpty else { return }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: (bounds.width - size.width * scale) / 2, y: (bounds.height - size.height * scale) / 2)
        context.scaleBy(x: scale, y: scale)
        let sheet = CGRect(origin: .zero, size: size)
        context.clip(to: sheet)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(sheet)
        page.draw(with: box, to: context)
        guard let highlight, highlight.pages.contains(page) else { return }
        page.transform(context, for: box)
        context.setBlendMode(.multiply)
        context.setFillColor(NSColor.systemYellow.withAlphaComponent(0.75).cgColor)
        for line in highlight.selectionsByLine() { context.fill(line.bounds(for: page)) }
    }
}
