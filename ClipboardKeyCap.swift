import AppKit

struct ClipboardKeyLabel: Equatable {
    let shown: String
    let spoken: String
}

struct ClipboardKeyedTitle: Equatable {
    let name: String
    let key: ClipboardKeyLabel?

    var plain: String { key.map { "\(name) \($0.shown)" } ?? name }
    var spoken: String { key.map { "\(name), \($0.spoken)" } ?? name }

    func size(font: NSFont) -> NSSize {
        let name = (self.name as NSString).size(withAttributes: [.font: font])
        guard let key else { return NSSize(width: ceil(name.width), height: ceil(name.height)) }
        let cap = ClipboardKeyCap.size(key.shown, beside: font)
        return NSSize(width: ceil(name.width) + ClipboardKeyCap.gap + cap.width, height: max(ceil(name.height), cap.height))
    }

    func draw(centeredIn rect: NSRect, font: NSFont, color: NSColor, glyph: NSColor = .secondaryLabelColor) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let nameSize = (name as NSString).size(withAttributes: attributes)
        let x = round(rect.midX - size(font: font).width / 2)
        (name as NSString).draw(at: NSPoint(x: x, y: round(rect.midY - nameSize.height / 2)), withAttributes: attributes)
        guard let key else { return }
        let cap = ClipboardKeyCap.size(key.shown, beside: font)
        ClipboardKeyCap.draw(key.shown, in: NSRect(x: x + ceil(nameSize.width) + ClipboardKeyCap.gap,
                                                   y: round(rect.midY - cap.height / 2), width: cap.width, height: cap.height),
                             beside: font, glyph: glyph)
    }

    func attributed(font: NSFont, color: NSColor) -> NSAttributedString {
        ClipboardHint(self).attributed(font: font, color: color)
    }
}

enum ClipboardKeyCap {
    static let gap: CGFloat = 5

    static func font(beside font: NSFont) -> NSFont {
        .monospacedDigitSystemFont(ofSize: max(9, font.pointSize - 2), weight: .medium)
    }
    private static let alternative = " or "
    static func size(_ key: String, beside font: NSFont) -> NSSize {
        let pieces = key.components(separatedBy: alternative)
        guard pieces.count > 1 else { return single(key, beside: font) }
        let or = ceil((alternative as NSString).size(withAttributes: [.font: font]).width)
        let caps = pieces.map { single($0, beside: font) }
        return NSSize(width: caps.reduce(0) { $0 + $1.width } + or * CGFloat(pieces.count - 1), height: caps.map(\.height).max() ?? 0)
    }
    private static func single(_ key: String, beside font: NSFont) -> NSSize {
        let capFont = Self.font(beside: font)
        let text = (key as NSString).size(withAttributes: [.font: capFont])
        let height = ceil(capFont.ascender - capFont.descender) + 5
        return NSSize(width: max(height, ceil(text.width) + 9), height: height)
    }
    static let fill = NSColor(name: "ClipEdgeKeyCap") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.black.withAlphaComponent(0.32) : NSColor.black.withAlphaComponent(0.11)
    }
    static func attachment(_ key: String, beside font: NSFont) -> NSAttributedString {
        let attachment = NSTextAttachment()
        let image = image(key, beside: font)
        attachment.image = image
        let middle = (font.ascender + font.descender) / 2
        attachment.bounds = NSRect(x: 0, y: round(middle - image.size.height / 2), width: image.size.width, height: image.size.height)
        return NSAttributedString(attachment: attachment)
    }

    static func image(_ key: String, beside font: NSFont) -> NSImage {
        NSImage(size: size(key, beside: font), flipped: false) { rect in
            draw(key, in: rect, beside: font)
            return true
        }
    }
    static func draw(_ key: String, in rect: NSRect, beside font: NSFont, glyph: NSColor = .secondaryLabelColor) {
        let pieces = key.components(separatedBy: alternative)
        guard pieces.count > 1 else { return drawSingle(key, in: rect, beside: font, glyph: glyph) }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: glyph]
        let or = (alternative as NSString).size(withAttributes: attributes)
        var x = rect.minX
        for (index, piece) in pieces.enumerated() {
            if index > 0 {
                (alternative as NSString).draw(at: NSPoint(x: x, y: round(rect.midY - or.height / 2)), withAttributes: attributes)
                x += ceil(or.width)
            }
            let cap = single(piece, beside: font)
            drawSingle(piece, in: NSRect(x: x, y: round(rect.midY - cap.height / 2), width: cap.width, height: cap.height), beside: font, glyph: glyph)
            x += cap.width
        }
    }
    private static func drawSingle(_ key: String, in rect: NSRect, beside font: NSFont, glyph: NSColor) {
        let radius = rect.height / 4
        fill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.font(beside: font), .foregroundColor: glyph]
        let text = (key as NSString).size(withAttributes: attributes)
        (key as NSString).draw(at: NSPoint(x: round(rect.midX - text.width / 2), y: round(rect.midY - text.height / 2)), withAttributes: attributes)
    }
}

struct ClipboardHint: Equatable, ExpressibleByStringLiteral {
    enum Part: Equatable {
        case words(String)
        case key(ClipboardKeyLabel)
    }
    private(set) var parts: [Part]

    init(_ parts: [Part]) { self.parts = parts }
    init(stringLiteral words: String) { parts = words.isEmpty ? [] : [.words(words)] }
    init(_ words: String) { self.init(stringLiteral: words) }
    init(_ title: ClipboardKeyedTitle) {
        parts = [.words(title.name)] + (title.key.map { [.words(" "), .key($0)] } ?? [])
    }
    static func key(_ label: ClipboardKeyLabel) -> ClipboardHint { ClipboardHint([.key(label)]) }

    var isEmpty: Bool { parts.isEmpty }
    var plain: String { parts.map { part in switch part { case .words(let words): return words; case .key(let key): return key.shown } }.joined() }
    var spoken: String { parts.map { part in switch part { case .words(let words): return words; case .key(let key): return key.spoken } }.joined() }

    static func + (left: ClipboardHint, right: ClipboardHint) -> ClipboardHint { ClipboardHint(left.parts + right.parts) }
    static func joined(_ hints: [ClipboardHint], separator: String) -> ClipboardHint {
        hints.filter { !$0.isEmpty }.enumerated().reduce(ClipboardHint([])) { line, item in
            item.offset == 0 ? item.element : line + ClipboardHint(stringLiteral: separator) + item.element
        }
    }

    func attributed(font: NSFont, color: NSColor, alignment: NSTextAlignment? = nil) -> NSAttributedString {
        let line = NSMutableAttributedString()
        for part in parts {
            switch part {
            case .words(let words): line.append(NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color]))
            case .key(let key): line.append(ClipboardKeyCap.attachment(key.shown, beside: font))
            }
        }
        if let alignment {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = alignment
            line.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: line.length))
        }
        return line
    }
}
