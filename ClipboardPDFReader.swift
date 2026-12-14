import AppKit
import PDFKit

final class ClipboardPDFReader: NSView {
    private let document: PDFDocument
    let pdf = ClipboardPDFPage()
    let grid: ClipboardPDFGrid
    let toggleView = ClipboardButton("Enlarge", shortcut: .init(shown: "⇧⌘E", spoken: "Shift-Command-E"))
    let search = NSSearchField()
    let page = NSTextField(labelWithString: "")
    let count = NSTextField(labelWithString: "")
    let previousPage = ClipboardButton()
    let nextPage = ClipboardButton()
    let previousHit = ClipboardButton()
    let nextHit = ClipboardButton()
    private enum FindState { case idle, searching(ClipboardPDFFind), results([ClipboardPDFFind.Hit], Int) }
    private var state = FindState.idle
    override var isFlipped: Bool { true }

    init?(_ entry: ClipboardEntry) {
        let urls = entry.fileURLs
        guard entry.kind == .file, urls.count == 1, let url = urls.first,
              url.pathExtension.lowercased() == "pdf",
              (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let doc = PDFDocument(url: url), !doc.isLocked, doc.pageCount > 0, doc.page(at: 0) != nil else { return nil }
        document = doc
        grid = ClipboardPDFGrid(doc)
        super.init(frame: .zero)
        pdf.currentPage = doc.page(at: 0)
        search.placeholderString = "Find in PDF"
        search.setAccessibilityLabel("Find in PDF, Shift-Command-F")
        search.toolTip = "Find in PDF (⇧⌘F)"
        search.sendsSearchStringImmediately = true
        search.target = self
        search.action = #selector(find)
        for label in [page, count] {
            label.font = .monospacedDigitSystemFont(ofSize: ClipboardDesign.Text.caption, weight: .medium)
            label.alignment = .center
        }
        func configure(_ button: ClipboardButton, _ symbol: String, _ name: String, _ key: ClipboardKeyLabel, _ action: Selector) {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)
            button.shortcutKey = key
            button.toolTip = name
            button.target = self
            button.action = action
            button.refusesFirstResponder = true
        }
        configure(previousPage, "chevron.left", "Previous page", .init(shown: "⇞", spoken: "Page Up"), #selector(turn))
        configure(nextPage, "chevron.right", "Next page", .init(shown: "⇟", spoken: "Page Down"), #selector(turn))
        configure(previousHit, "chevron.up", "Previous match", .init(shown: "⇧⌘G", spoken: "Shift-Command-G"), #selector(match))
        configure(nextHit, "chevron.down", "Next match", .init(shown: "⌘G", spoken: "Command-G"), #selector(match))
        toggleView.target = self
        toggleView.action = #selector(toggle)
        toggleView.refusesFirstResponder = true
        grid.onChoose = { [weak self] index in
            self?.go(to: index)
            self?.setEnlarged(true)
        }
        pdf.isHidden = true
        [grid, pdf, toggleView, previousPage, page, nextPage, search, count, previousHit, nextHit].forEach(addSubview)
        find()
    }
    required init?(coder: NSCoder) { fatalError() }

    func stop() {
        state = .idle
        pdf.currentPage = nil
    }

    override func layout() {
        super.layout()
        let h = ClipboardDesign.Height.control, gap = ClipboardDesign.Gap.caption
        let end = bounds.width, bottom = max(0, bounds.height - h)
        func place(_ view: NSView, _ x: CGFloat, _ w: CGFloat, _ top: CGFloat = 0) {
            view.frame = NSRect(x: x, y: top, width: max(0,w), height: h)
        }
        place(nextHit, end - h, h)
        place(previousHit, end - 2 * h - gap, h)
        let countWidth = min(76, max(0, previousHit.frame.minX - 122))
        place(count, previousHit.frame.minX - countWidth, countWidth, gap)
        place(search, 0, count.frame.minX)
        place(previousPage, 0, h, bottom)
        place(nextPage, end - h, h, bottom)
        let toggleWidth = toggleView.width(fitting: ["Enlarge", "Grid"])
        place(toggleView, nextPage.frame.minX - gap * 2 - toggleWidth, toggleWidth, bottom)
        place(page, h + gap, toggleView.frame.minX - h - gap * 2, bottom + gap)
        let top = h + ClipboardDesign.Gap.related
        pdf.frame = NSRect(x: 0, y: top, width: end, height: max(0, bounds.height - 2 * top))
        grid.frame = pdf.frame
    }

    @objc private func toggle() { setEnlarged(pdf.isHidden) }

    private func setEnlarged(_ enlarged: Bool) {
        pdf.isHidden = !enlarged
        grid.isHidden = enlarged
        toggleView.title = enlarged ? "Grid" : "Enlarge"
        if !enlarged { updatePage() }
    }

    private func go(to index: Int) {
        if case let .results(hits, current) = state {
            if hits[current].page == index {
                reveal(hits, at: current)
                return
            }
            if let match = hits.firstIndex(where: { $0.page == index }) {
                reveal(hits, at: match)
                return
            }
            pdf.highlight = nil
            count.stringValue = "– / \(hits.count)"
            count.setAccessibilityLabel("No match on this page, \(hits.count) in the document")
        }
        pdf.currentPage = document.page(at: index)
        updatePage()
    }

    @objc private func updatePage() {
        guard let current = pdf.currentPage else { return }
        let n = document.index(for: current) + 1
        grid.select(n - 1, highlight: pdf.highlight)
        page.stringValue = "Page \(n) of \(document.pageCount)"
        page.setAccessibilityLabel("Page \(n) of \(document.pageCount)")
        previousPage.isEnabled = n > 1
        nextPage.isEnabled = n < document.pageCount
    }
    @objc private func turn(_ sender: ClipboardButton) {
        guard sender.isEnabled else { return }
        guard let current = pdf.currentPage else { return }
        go(to: document.index(for: current) + (sender === nextPage ? 1 : -1))
    }
    @objc func find() {
        state = .idle
        pdf.highlight = nil
        grid.matchingPages = nil
        updatePage()
        count.setAccessibilityLabel(nil)
        previousHit.isEnabled = false
        nextHit.isEnabled = false
        count.stringValue = search.stringValue.isEmpty ? "" : "Finding…"
        guard !search.stringValue.isEmpty else { return }
        let job = ClipboardPDFFind(document, query: search.stringValue)
        state = .searching(job)
        job.run { [weak self] hits in
            guard let self else { return }
            self.grid.matchingPages = Set(hits.map(\.page))
            if hits.isEmpty {
                self.state = .idle
                self.count.stringValue = "No results"
            } else { self.reveal(hits, at: 0) }
        }
    }
    @objc private func match(_ sender: ClipboardButton) {
        guard case let .results(hits, index) = state else { return }
        let forward = sender === nextHit
        if let page = pdf.currentPage, hits[index].page != document.index(for: page) {
            let n = document.index(for: page)
            let next = forward ? hits.firstIndex { $0.page > n } ?? 0 : hits.lastIndex { $0.page < n } ?? hits.count - 1
            reveal(hits, at: next)
        } else {
            reveal(hits, at: (index + (forward ? 1 : -1) + hits.count) % hits.count)
        }
    }
    private func reveal(_ hits: [ClipboardPDFFind.Hit], at index: Int) {
        state = .results(hits, index)
        let hit = hits[index]
        pdf.currentPage = document.page(at: hit.page)
        pdf.highlight = pdf.currentPage?.selection(for: hit.range)
        updatePage()
        count.stringValue = "\(index + 1) / \(hits.count)"
        count.setAccessibilityLabel("Match \(index + 1) of \(hits.count)")
        previousHit.isEnabled = true
        nextHit.isEnabled = true
    }

    var editing: Bool { search.currentEditor() != nil }
    func handle(_ event: NSEvent, history: ClipboardSearchField) -> Bool? {
        let flags = event.chordModifiers
        if ClipboardChord(key: .letter("f", position: 3), modifiers: .exactly([.command,.shift])).matches(event) {
            search.selectText(nil)
            return true
        }
        if ClipboardChord(key: .letter("e", position: 14), modifiers: .exactly([.command,.shift])).matches(event) {
            toggle()
            return true
        }
        if !editing, flags.isEmpty, event.keyCode == 53, !pdf.isHidden {
            setEnlarged(false)
            return true
        }
        if flags.isEmpty && [116,121].contains(event.keyCode) {
            turn(event.keyCode == 116 ? previousPage : nextPage)
            return true
        }
        if event.charactersIgnoringModifiers?.lowercased() == "g", flags == .command || flags == [.command,.shift] {
            match(flags.contains(.shift) ? previousHit : nextHit)
            return true
        }
        guard editing else { return nil }
        if flags == .command && event.charactersIgnoringModifiers == "f" { history.focus(selectingAll: true); return true }
        if event.keyCode == 53 || event.keyCode == 48 { history.focus(selectingAll: false); return true }
        if [36,76].contains(event.keyCode) {
            if (search.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
            match(flags.contains(.shift) ? previousHit : nextHit)
            return true
        }
        return false
    }
}
