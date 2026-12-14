import AppKit
import UniformTypeIdentifiers

struct ClipboardRawData {
    static let textCap = 64_000
    static let dumpCap = 512

    struct Row: Equatable {
        let label: String
        let value: String
        var isCode = false
    }

    struct Overview: Equatable {
        let copied: String
        let kind: String
        let title: String
        let itemCount: Int
        let flavorCount: Int
        let byteCount: Int
        let fingerprint: String

        var rows: [Row] {
            let items = itemCount == 1 ? "1 pasteboard item" : "\(itemCount) pasteboard items"
            let flavors = flavorCount == 1 ? "1 flavor" : "\(flavorCount) flavors"
            return [Row(label: "Copied", value: copied), Row(label: "Kind", value: kind), Row(label: "Title", value: title),
                    Row(label: "Holds", value: "\(items) · \(flavors)"), Row(label: "Size", value: ClipboardRawData.size(byteCount)),
                    Row(label: "SHA-256", value: fingerprint, isCode: true)]
        }
    }

    struct Flavor {
        let number: Int
        let type: NSPasteboard.PasteboardType
        let data: Data
        private let reading: ClipboardRawReading
        var typeDescription: String? { reading.typeDescription }
        var content: ClipboardRawContent { reading.content }
        var isRead: Bool { reading.isRead }

        init(number: Int, type: NSPasteboard.PasteboardType, data: Data) {
            self.number = number
            self.type = type
            self.data = data
            reading = ClipboardRawReading(data: data, type: type)
        }

        var details: [String] {
            var details = typeDescription.map { [$0] } ?? []
            details.append(ClipboardRawData.size(data.count))
            if case .text(let text) = content { details.append(text.encoding.name) }
            return details
        }
        var notes: [String] {
            switch content {
            case .empty: return ["Empty: this flavor holds no bytes."]
            case .text(let text): return text.isWhole ? [] : [text.capNote]
            case .bytes(let bytes): return bytes.notes
            }
        }
        var copy: ClipboardRawCopy? {
            switch content {
            case .empty: return nil
            case .text(let text): return text.whole(of: data).map(ClipboardRawCopy.text) ?? .bytes(type, data)
            case .bytes: return .bytes(type, data)
            }
        }
    }

    struct Item {
        let number: Int
        let flavors: [Flavor]
    }

    let overview: Overview
    let items: [Item]
    var flavors: [Flavor] { items.flatMap(\.flavors) }

    init(entry: ClipboardEntry) {
        var number = 0
        items = entry.payloads.enumerated().map { index, payload in
            Item(number: index + 1, flavors: payload.values.map { value in
                number += 1
                return Flavor(number: number, type: value.type, data: value.data)
            })
        }
        overview = Self.overview(of: entry)
    }

    static func overview(of entry: ClipboardEntry) -> Overview {
        Overview(copied: entry.fullDateTimeStamp, kind: kindName(entry), title: entry.title, itemCount: entry.payloads.count,
                 flavorCount: entry.payloads.reduce(0) { $0 + $1.values.count },
                 byteCount: entry.values.reduce(0) { $0 + $1.data.count }, fingerprint: entry.fingerprint)
    }
}

private final class ClipboardRawReading {
    let data: Data
    let type: NSPasteboard.PasteboardType
    private var read: ClipboardRawContent?
    private var described: String??

    init(data: Data, type: NSPasteboard.PasteboardType) {
        self.data = data
        self.type = type
    }
    var isRead: Bool { read != nil }
    var content: ClipboardRawContent {
        if let read { return read }
        let content = ClipboardRawData.content(of: data, type: type)
        read = content
        return content
    }
    var typeDescription: String? {
        if let described { return described }
        let name = ClipboardRawData.description(of: type)
        described = .some(name)
        return name
    }
}

enum ClipboardRawContent: Equatable {
    case empty
    case text(ClipboardRawText)
    case bytes(ClipboardRawBytes)
}

struct ClipboardRawText: Equatable {
    enum Encoding: Equatable {
        case utf8
        case utf16(bigEndian: Bool)
        var name: String {
            switch self {
            case .utf8: return "UTF-8"
            case .utf16(let bigEndian): return bigEndian ? "UTF-16 BE" : "UTF-16 LE"
            }
        }
        var stringEncoding: String.Encoding {
            switch self {
            case .utf8: return .utf8
            case .utf16(let bigEndian): return bigEndian ? .utf16BigEndian : .utf16LittleEndian
            }
        }
    }
    let encoding: Encoding
    let markLength: Int
    let shown: String
    let shownBytes: Int
    let totalBytes: Int

    var isWhole: Bool { shownBytes >= totalBytes }
    var capNote: String {
        let shownSize = ByteCountFormatter.string(fromByteCount: Int64(shownBytes), countStyle: .file)
        let totalSize = ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
        return "First \(shownSize) of \(totalSize) shown; Copy copies all."
    }
    func whole(of data: Data) -> String? {
        String(data: data.dropFirst(markLength), encoding: encoding.stringEncoding)
    }
}

struct ClipboardRawBytes: Equatable {
    let head: Data
    let totalBytes: Int
    let pictureSize: String?
    let isUndecodableText: Bool

    var remaining: Int { totalBytes - head.count }
    func dump(bytesPerRow: Int) -> String { ClipboardRawData.hexDump(head, bytesPerRow: bytesPerRow) }
    var notes: [String] {
        var notes: [String] = []
        if remaining > 0 { notes.append("… \(remaining.formatted()) more byte\(remaining == 1 ? "" : "s")") }
        if let pictureSize { notes.append(pictureSize) }
        if isUndecodableText { notes.append("Declared as text, but not valid UTF-8 or UTF-16.") }
        return notes
    }
}

enum ClipboardRawCopy: Equatable {
    case text(String)
    case bytes(NSPasteboard.PasteboardType, Data)

    @discardableResult
    func write(to pasteboard: NSPasteboard) -> Bool {
        let item = NSPasteboardItem()
        switch self {
        case .text(let text): item.setString(text, forType: .string)
        case .bytes(let type, let data): item.setData(data, forType: type)
        }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }
}

extension ClipboardRawData {
    static func content(of data: Data, type: NSPasteboard.PasteboardType) -> ClipboardRawContent {
        guard !data.isEmpty else { return .empty }
        let declared = isTextual(type)
        if let decoded = decode(data, type: type), declared || !decoded.hasControls {
            return .text(decoded.text)
        }
        let picture = ClipboardFlavors.isPicture(type) ? pictureSize(data) : nil
        return .bytes(ClipboardRawBytes(head: data.prefix(dumpCap), totalBytes: data.count, pictureSize: picture,
                                        isUndecodableText: declared))
    }

    static func isTextual(_ type: NSPasteboard.PasteboardType) -> Bool {
        if type == ClipboardFlavors.sourceURL { return true }
        guard let declared = UTType(type.rawValue) else { return false }
        return declared.conforms(to: .text) || declared.conforms(to: .url)
    }

    private static func decode(_ data: Data, type: NSPasteboard.PasteboardType) -> (text: ClipboardRawText, hasControls: Bool)? {
        let bytes = [UInt8](data.prefix(3))
        let encoding: ClipboardRawText.Encoding
        let mark: Int
        if bytes.starts(with: [0xFF, 0xFE]) { (encoding, mark) = (.utf16(bigEndian: false), 2) }
        else if bytes.starts(with: [0xFE, 0xFF]) { (encoding, mark) = (.utf16(bigEndian: true), 2) }
        else if type.rawValue == "public.utf16-plain-text" { (encoding, mark) = (.utf16(bigEndian: false), 0) }
        else if type.rawValue == "public.utf16-external-plain-text" { (encoding, mark) = (.utf16(bigEndian: true), 0) }
        else if bytes == [0xEF, 0xBB, 0xBF] { (encoding, mark) = (.utf8, 3) }
        else { (encoding, mark) = (.utf8, 0) }
        let body = data.dropFirst(mark)
        if case .utf16 = encoding, body.count % 2 != 0 { return nil }
        let scanned = scan(body, encoding: encoding)
        guard scanned.valid else { return nil }
        let end = mark + shownLength(of: body, encoding: encoding)
        guard let shown = String(data: data[data.startIndex + mark ..< data.startIndex + end], encoding: encoding.stringEncoding) else { return nil }
        return (ClipboardRawText(encoding: encoding, markLength: mark, shown: shown, shownBytes: end, totalBytes: data.count), scanned.hasControls)
    }

    private static func shownLength(of body: Data, encoding: ClipboardRawText.Encoding) -> Int {
        guard body.count > textCap else { return body.count }
        var end = textCap
        let start = body.startIndex
        switch encoding {
        case .utf8:
            while end > 0, body[start + end] & 0xC0 == 0x80 { end -= 1 }
        case .utf16(let bigEndian):
            end -= end % 2
            let unit = bigEndian ? UInt16(body[start + end - 2]) << 8 | UInt16(body[start + end - 1])
                                 : UInt16(body[start + end - 1]) << 8 | UInt16(body[start + end - 2])
            if (0xD800...0xDBFF).contains(unit) { end -= 2 }
        }
        return end
    }

    static func scan(_ bytes: Data, encoding: ClipboardRawText.Encoding) -> (valid: Bool, hasControls: Bool) {
        bytes.withUnsafeBytes { raw in
            switch encoding {
            case .utf8: return scanUTF8(raw)
            case .utf16(let bigEndian): return scanUTF16(raw, bigEndian: bigEndian)
            }
        }
    }

    private static func isControl(_ value: UInt32) -> Bool {
        (value < 0x20 && value != 0x09 && value != 0x0A && value != 0x0D) || (0x7F...0x9F).contains(value)
    }

    private static func scanUTF8(_ bytes: UnsafeRawBufferPointer) -> (valid: Bool, hasControls: Bool) {
        var controls = false, index = 0
        let count = bytes.count
        while index < count {
            let lead = bytes[index]
            if lead < 0x80 {
                if !controls, isControl(UInt32(lead)) { controls = true }
                index += 1
                continue
            }
            let length: Int, second: ClosedRange<UInt8>
            switch lead {
            case 0xC2...0xDF: (length, second) = (2, 0x80...0xBF)
            case 0xE0: (length, second) = (3, 0xA0...0xBF)
            case 0xE1...0xEC, 0xEE...0xEF: (length, second) = (3, 0x80...0xBF)
            case 0xED: (length, second) = (3, 0x80...0x9F)
            case 0xF0: (length, second) = (4, 0x90...0xBF)
            case 0xF1...0xF3: (length, second) = (4, 0x80...0xBF)
            case 0xF4: (length, second) = (4, 0x80...0x8F)
            default: return (false, controls)
            }
            guard index + length <= count, second.contains(bytes[index + 1]) else { return (false, controls) }
            for offset in 2..<length where !(0x80...0xBF).contains(bytes[index + offset]) { return (false, controls) }
            if lead == 0xC2, bytes[index + 1] <= 0x9F { controls = true }
            index += length
        }
        return (true, controls)
    }

    private static func scanUTF16(_ bytes: UnsafeRawBufferPointer, bigEndian: Bool) -> (valid: Bool, hasControls: Bool) {
        guard bytes.count % 2 == 0 else { return (false, false) }
        func unit(_ at: Int) -> UInt16 {
            bigEndian ? UInt16(bytes[at]) << 8 | UInt16(bytes[at + 1]) : UInt16(bytes[at + 1]) << 8 | UInt16(bytes[at])
        }
        var controls = false, index = 0
        while index < bytes.count {
            let value = unit(index)
            switch value {
            case 0xD800...0xDBFF:
                guard index + 4 <= bytes.count, (0xDC00...0xDFFF).contains(unit(index + 2)) else { return (false, controls) }
                index += 4
            case 0xDC00...0xDFFF: return (false, controls)
            default:
                if !controls, isControl(UInt32(value)) { controls = true }
                index += 2
            }
        }
        return (true, controls)
    }

    private static func pictureSize(_ data: Data) -> String? {
        guard let image = NSImage(data: data) else { return nil }
        if let rep = image.representations.max(by: { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }),
           rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return "\(rep.pixelsWide) × \(rep.pixelsHigh) pixels"
        }
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        return "\(Int(image.size.width.rounded())) × \(Int(image.size.height.rounded())) points"
    }

    private static let knownDescriptions: [String: String] = [
        ClipboardFlavors.sourceURL.rawValue: "the page it was copied from",
        "org.chromium.internal.source-rfh-token": "the browser's token for the frame it was copied from",
        "com.apple.WebKit.custom-pasteboard-data": "the page's own clipboard data",
        "com.apple.linkpresentation.metadata": "link preview data"
    ]
    static func description(of type: NSPasteboard.PasteboardType) -> String? {
        knownDescriptions[type.rawValue] ?? UTType(type.rawValue)?.localizedDescription
    }

    static func kindName(_ entry: ClipboardEntry) -> String {
        let kind: String
        switch entry.kind {
        case .text: kind = "Text"
        case .image: kind = "Picture"
        case .file: kind = entry.fileURLs.count == 1 ? "Finder item" : "\(entry.fileURLs.count) Finder items"
        case .link: kind = "Link"
        case .figma(let copy): kind = "Figma copy (\(copy.editor.name))"
        case .html: kind = "HTML-only text"
        case .appData(let data): kind = "App data (\(data.title))"
        case .other: kind = "Clipboard item"
        }
        if case .appData = entry.kind { return kind }
        return entry.appData.map { "\(kind), with \($0.title)" } ?? kind
    }

    static func size(_ count: Int) -> String {
        let short = ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
        return count < 1_000 ? short : "\(short) (\(count.formatted()) bytes)"
    }

    static func hexDump(_ bytes: Data, bytesPerRow: Int) -> String {
        let row = max(1, bytesPerRow)
        let values = [UInt8](bytes)
        let hexWidth = hexColumnWidth(bytesPerRow: row)
        return stride(from: 0, to: values.count, by: row).map { offset in
            let slice = values[offset ..< min(offset + row, values.count)]
            var hex = ""
            for (index, byte) in slice.enumerated() {
                if index > 0 { hex += index % 8 == 0 ? "  " : " " }
                hex += String(format: "%02x", byte)
            }
            let ascii = String(slice.map { (0x20...0x7E).contains($0) ? Character(UnicodeScalar($0)) : "." })
            return String(format: "%04x", offset) + "  " + hex.padding(toLength: hexWidth, withPad: " ", startingAt: 0) + "  |\(ascii)|"
        }.joined(separator: "\n")
    }
    static func hexLineLength(bytesPerRow: Int) -> Int {
        let row = max(1, bytesPerRow)
        return 4 + 2 + hexColumnWidth(bytesPerRow: row) + 2 + row + 2
    }
    private static func hexColumnWidth(bytesPerRow row: Int) -> Int { row * 3 - 1 + (row - 1) / 8 }
}
