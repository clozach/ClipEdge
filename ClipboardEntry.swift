import AppKit
import UniformTypeIdentifiers

enum ClipboardKind: Equatable {
    case text, image, file, link
    case figma(ClipboardFigmaCopy)
    case html(ClipboardHTMLText)
    case appData(ClipboardAppData)
    case other
    var iconName: String {
        switch self {
        case .text, .html: return "text.alignleft"
        case .image: return "photo"
        case .file: return "doc"
        case .link: return "link"
        case .figma: return "square.3.layers.3d"
        case .appData: return "shippingbox"
        case .other: return "square.on.square"
        }
    }
}

enum ClipboardEntryPicture {
    case thumbnail(NSImage)
    case icon(NSImage)
    var image: NSImage {
        switch self {
        case .thumbnail(let image), .icon(let image): return image
        }
    }
    var isThumbnail: Bool { if case .thumbnail = self { return true }; return false }
}

struct ClipboardPayload {
    let values: [(type: NSPasteboard.PasteboardType, data: Data)]
}

enum ClipboardFlavors {
    static func isPicture(_ type: NSPasteboard.PasteboardType) -> Bool {
        type == .pdf || UTType(type.rawValue)?.conforms(to: .image) == true
    }
    static let sourceURL = NSPasteboard.PasteboardType("org.chromium.source-url")

    static func richText(in values: [(type: NSPasteboard.PasteboardType, data: Data)]) -> String? {
        let words: String?
        if let data = values.first(where: { $0.type == .rtf })?.data,
           let text = NSAttributedString(rtf: data, documentAttributes: nil)?.string { words = text }
        else if let data = values.first(where: { $0.type == .rtfd })?.data { words = NSAttributedString(rtfd: data, documentAttributes: nil)?.string }
        else { words = nil }
        return words?.replacingOccurrences(of: String(Character(UnicodeScalar(NSTextAttachment.character)!)), with: "")
    }
    /// "claude.ai" for a copy from https://claude.ai/…; nil for app:// and other schemes.
    static func sourceSite(in values: [(type: NSPasteboard.PasteboardType, data: Data)]) -> String? {
        guard let data = values.first(where: { $0.type == sourceURL })?.data,
              let url = URL(string: String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let host = url.host, !host.isEmpty else { return nil }
        return site(host)
    }
    static func site(_ host: String) -> String {
        let lower = host.lowercased()
        return lower.hasPrefix("www.") ? String(lower.dropFirst(4)) : lower
    }
}

enum ClipboardPin: Equatable, Codable {
    case regular
    case urgent(Int)

    var rank: Int? {
        if case .urgent(let rank) = self { return rank }
        return nil
    }

    init(from decoder: Decoder) throws {
        if let rank = try? decoder.singleValueContainer().decode(Int.self), rank >= 0 {
            self = .urgent(rank)
        } else {
            self = .regular
        }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(rank ?? -1)
    }

    static func sorted(_ entries: [ClipboardEntry]) -> [ClipboardEntry] {
        entries.filter(\.isPinned).sorted { left, right in
            switch (left.pin?.rank, right.pin?.rank) {
            case let (a?, b?) where a != b: return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                let order = left.title.localizedStandardCompare(right.title)
                return order == .orderedSame ? left.fingerprint < right.fingerprint : order == .orderedAscending
            }
        }
    }
}

final class ClipboardEntry {
    let id = UUID()
    let fingerprint: String
    var capturedAt: Date
    var pin: ClipboardPin?
    var isPinned: Bool { pin != nil }
    var isUrgent: Bool { pin?.rank != nil }
    let payloads: [ClipboardPayload]
    let title: String
    let detail: String
    var kind: ClipboardKind
    var picture: ClipboardEntryPicture?
    var thumbnail: NSImage? { picture?.image }
    let appData: ClipboardAppData?
    var metadata = ClipboardMetadata()
    var searchIndex: ClipboardSearchState = .ready("")
    var searchGeneration: UInt64 = 0
    var recognizedText: String { if case .ready(let text) = searchIndex { return text }; return "" }
    var byteCount: Int64 { payloads.reduce(0) { $0 + $1.values.reduce(0) { $0 + Int64($1.data.count) } } }

    init(fingerprint: String, capturedAt: Date, payloads: [ClipboardPayload], title: String,
         detail: String, kind: ClipboardKind, thumbnail: NSImage?) {
        self.fingerprint = fingerprint
        self.capturedAt = capturedAt
        self.payloads = payloads
        self.title = title
        self.detail = detail
        self.kind = kind
        picture = thumbnail.map { kind == .file ? .icon($0) : .thumbnail($0) }
        appData = ClipboardAppData(types: payloads.flatMap(\.values).map(\.type.rawValue))
        metadata = .immediate(for: self)
    }

    var values: [(type: NSPasteboard.PasteboardType, data: Data)] { payloads.flatMap(\.values) }
    var fileURLs: [URL] {
        values.filter { $0.type == .fileURL }.compactMap { String(data: $0.data, encoding: .utf8) }
            .compactMap(URL.init(string:)).filter(\.isFileURL)
    }
    var plainText: String? {
        let strings = values.filter { $0.type == .string }.compactMap { String(data: $0.data, encoding: .utf8) }
        if !strings.isEmpty { return strings.joined(separator: "\n") }
        return ClipboardFlavors.richText(in: values)
    }
    // Text payloads are immutable. Parsing them once keeps Colors responsive with a long history.
    private lazy var parsedTextSwatch: NSColor? = readableText.flatMap(ClipboardColor.parse)
    var swatchColor: NSColor? {
        switch kind {
        case .text, .html: return parsedTextSwatch
        default: return nil
        }
    }
    var readableText: String? {
        switch kind {
        case .html(let html): return html.text
        case .figma(let copy): return copy.carriedText
        default: return plainText
        }
    }
    var isImage: Bool { kind == .image }
    var edgeText: String { metadata.isEmpty ? detail : metadata.compact }
    var plainTextForPaste: String {
        switch kind {
        case .figma(let copy): return copy.carriedText ?? copy.link.absoluteString
        case .html(let html):
            guard !html.isComplete, let data = values.first(where: { $0.type == .html })?.data else { return html.text }
            return ClipboardHTMLText.readable(data, limit: .max)
        case .appData(let data): return data.pasteText
        default: return plainText ?? pictureWords ?? metadata.pasteText
        }
    }
    var pictureWords: String? {
        guard isImage, fileURLs.isEmpty else { return nil }
        let words = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }
    var isReadingPictureWords: Bool {
        guard isImage, fileURLs.isEmpty, plainText == nil, case .pending = searchIndex else { return false }
        return true
    }
    var hasPlainTextForPaste: Bool {
        if case .html = kind { return true }
        return !plainTextForPaste.isEmpty
    }
    var dateTimeStamp: String { Self.stamp.string(from: capturedAt) }
    var fullDateTimeStamp: String { Self.fullStamp.string(from: capturedAt) }
    var searchText: String {
        var parts = [title, detail, plainText ?? "", recognizedText, fullDateTimeStamp]
        switch kind {
        case .html(let html): parts.append(html.text)
        case .figma(let copy): parts += copy.searchTerms
        default: break
        }
        if let appData { parts += appData.searchTerms }
        return parts.joined(separator: "\n")
    }
    func matches(_ query: String, also extra: String = "") -> Bool {
        guard !query.isEmpty else { return true }
        let text = extra.isEmpty ? searchText : searchText + "\n" + extra
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains(String($0)) }
    }
    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d · HH:mm:ss"
        return formatter
    }()
    private static let fullStamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .long
        return formatter
    }()
}

enum ClipboardStagingChange {
    case pickedUp(ClipboardEntry), cancelled(ClipboardEntry), pasted(ClipboardEntry), invalidated
}

struct ClipboardCycle {
    private var snapshot: [UUID] = []
    private var index = -1
    var position: (index: Int, count: Int)? { index >= 0 && !snapshot.isEmpty ? (index, snapshot.count) : nil }
    mutating func reset() { snapshot = []; index = -1 }
    mutating func next(in entries: [ClipboardEntry]) -> ClipboardEntry? { move(1, in: entries) }
    mutating func select(_ id: UUID, in entries: [ClipboardEntry]) -> ClipboardEntry? {
        snapshot = entries.map(\.id)
        guard let found = snapshot.firstIndex(of: id) else { reset(); return nil }
        index = found
        return entries[found]
    }
    mutating func move(_ direction: Int, in entries: [ClipboardEntry]) -> ClipboardEntry? {
        if snapshot.isEmpty { snapshot = entries.map(\.id) }
        guard !snapshot.isEmpty else { return nil }
        for _ in snapshot.indices {
            index = index < 0 ? (direction < 0 ? snapshot.count - 1 : 0) : (index + (direction < 0 ? -1 : 1) + snapshot.count) % snapshot.count
            if let entry = entries.first(where: { $0.id == snapshot[index] }) { return entry }
        }
        reset(); return nil
    }
}

enum ClipboardSearchState {
    case pending, ready(String), failed(String)
}
