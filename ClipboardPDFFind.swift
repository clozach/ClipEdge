import PDFKit

/// One page per turn of the run loop. Replacing the query releases the old job.
final class ClipboardPDFFind {
    struct Hit { let page: Int; let range: NSRange }
    private let document: PDFDocument
    private let query: String
    private var hits = [Hit]()
    private var index = 0

    init(_ document: PDFDocument, query: String) {
        self.document = document
        self.query = query
    }

    func run(_ completion: @escaping ([Hit]) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.index == self.document.pageCount { completion(self.hits); return }
            if let text = self.document.page(at: self.index)?.string as NSString? {
                var start = 0
                while start < text.length {
                    let range = text.range(of: self.query, options: .caseInsensitive,
                                           range: NSRange(location: start, length: text.length - start))
                    guard range.location != NSNotFound, range.length > 0 else { break }
                    self.hits.append(Hit(page: self.index, range: range))
                    start = NSMaxRange(range)
                }
            }
            self.index += 1
            self.run(completion)
        }
    }
}
