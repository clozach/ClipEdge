import AppKit

enum ClipboardWebCopies {
    typealias Values = [(type: NSPasteboard.PasteboardType, data: Data)]

    static let fileKey = "CLIPEDGEFIXTURE0000001"
    static let fileName = "ClipEdge Fixture Board"
    static let frameToken = NSPasteboard.PasteboardType("org.chromium.internal.source-rfh-token")

    static func figma(editorType: String = "design", route: String = "design", nodes: String = "1:2|31|0|0", dataType: String = "scene",
                      slug: String = "ClipEdge-Fixture-Board", source: Bool = true, text: String? = nil, figmeta: String? = nil) -> Values {
        let description = #"{"fileKey":"\#(fileKey)","pasteID":271828,"dataType":"\#(dataType)","editorType":"\#(editorType)","environment":"www.figma.com","selectedNodeData":"\#(nodes)","imageHashes":{}}"#
        let meta = figmeta ?? Data(description.utf8).base64EncodedString()
        let buffer = (Data("fig-kiwi".utf8) + Data([106, 0, 0, 0]) + Data(repeating: 0x2A, count: 48)).base64EncodedString()
        let html = "<meta charset='utf-8'><meta charset=\"utf-8\"><span data-metadata=\"<!--(figmeta)\(meta)(/figmeta)-->\"></span>"
            + "<span data-buffer=\"<!--(figma)\(buffer)(/figma)-->\"></span><span style=\"white-space:pre-wrap;\">\(text ?? "")</span>"
        var values: Values = [(.html, Data(html.utf8)), (frameToken, Data(repeating: 7, count: 24))]
        if source {
            let address = "https://www.figma.com/\(route)/\(fileKey)/\(slug)?node-id=9-9&t=fixture&viewport=-120%2C40%2C0.5"
            values.append((ClipboardFlavors.sourceURL, Data(address.utf8)))
        }
        if let text { values.append((.string, Data(text.utf8))) }
        return sorted(values)
    }
    static func html(_ html: String, source: String? = nil) -> Values {
        var values: Values = [(.html, Data(html.utf8))]
        if let source { values += [(ClipboardFlavors.sourceURL, Data(source.utf8)), (frameToken, Data(repeating: 8, count: 24))] }
        return sorted(values)
    }
    static func rtf(_ text: String) -> Values { [(.rtf, Data("{\\rtf1\\ansi \(text)}".utf8))] }
    static let chatReply: Values = sorted([(.string, Data("ClipEdge fixture reply from a chat page".utf8)),
                                           (.html, Data("<p>ClipEdge fixture reply from a chat page</p>".utf8)),
                                           (ClipboardFlavors.sourceURL, Data("https://claude.ai/chat/clipedge-fixture".utf8)),
                                           (frameToken, Data(repeating: 8, count: 24))])

    static let plainHTML = "<p>ClipEdge <b>fixture</b> &amp; HTML-only copy</p><script>ignored()</script><style>.x{}</style>"

    static let sketchLike = NSPasteboard.PasteboardType("com.clipedge.fixture.sketchlike")
    static let iWorkLike = NSPasteboard.PasteboardType("com.apple.iWork.pasteboard")
    private static let appBytes = Data("clipedge-fixture-app-data".utf8) + Data(repeating: 0x5A, count: 40)
    static let appDataOnly: Values = [(sketchLike, appBytes)]
    static let appDataWithPicture: Values = sorted([(sketchLike, appBytes), (.png, picture.png)])
    static let iWorkWithPicture: Values = sorted([(iWorkLike, appBytes), (.tiff, picture.tiff)])
    static let bookkeepingOnly: Values = sorted([
        (NSPasteboard.PasteboardType("com.apple.WebKit.custom-pasteboard-data"), Data([0])),
        (NSPasteboard.PasteboardType("com.apple.linkpresentation.metadata"), Data([0])),
        (ClipboardFlavors.sourceURL, Data("https://example.com/fixture-page".utf8)), (frameToken, Data(repeating: 9, count: 24))
    ])
    static let picture: (png: Data, tiff: Data) = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(red: 0.96, green: 0.75, blue: 0.35, alpha: 1).setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: 96, height: 64)).fill()
        NSColor(red: 0.25, green: 0.2, blue: 0.1, alpha: 1).setFill(); NSBezierPath(rect: NSRect(x: 12, y: 26, width: 72, height: 12)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return (rep.representation(using: .png, properties: [:])!, rep.representation(using: .tiff, properties: [:])!)
    }()

    static let demo: [(name: String, values: Values)] = [
        ("Figma Design layer", figma()),
        ("Five Figma layers", figma(nodes: "1:2|23|0|0,1:3|23|0|0,1:4|6|0|0,1:6|23|0|0,1:5|23|0|0")),
        ("Figma cut", figma(nodes: "")),
        ("FigJam layer", figma(editorType: "whiteboard", route: "board", nodes: "4:7|6|0|0")),
        ("Figma layer without an address", figma(source: false)),
        ("Figma layer with empty text", figma(text: "")),
        ("Figma text layer", figma(nodes: "1:9|31|0|0", text: "ClipEdge fixture caption")),
        ("Damaged Figma description", figma(figmeta: "not-base64-json")),
        ("HTML-only text", html(plainHTML)),
        ("HTML-only color", html("<span>#F6C0A6</span>")),
        ("HTML with nothing to read", html("<span style=\"color:red\"></span><!-- nothing -->")),
        ("Rich text only", rtf("ClipEdge fixture rich note")),
        ("App data only", appDataOnly),
        ("App data with a picture", appDataWithPicture),
        ("iWork-style copy with a picture", iWorkWithPicture),
        ("Bookkeeping types only", bookkeepingOnly),
        ("Text from a chat page", chatReply)
    ]

    static func item(_ values: Values) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        for value in values { item.setData(value.data, forType: value.type) }
        return item
    }
    private static func sorted(_ values: Values) -> Values { values.sorted { $0.type.rawValue < $1.type.rawValue } }
}

extension ClipboardWebCopies {
    static func finderPDF(in folder: URL) throws -> Values {
        let url = folder.appendingPathComponent("Coastal survey.pdf")
        var box = CGRect(x: 0, y: 0, width: 480, height: 340)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        for (index, title) in ["Harbor at dawn", "Tide pools", "Harbor at dusk"].enumerated() {
            pdf.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: false)
            let ink = NSColor(srgbRed: 0.06, green: 0.22, blue: 0.27, alpha: 1)
            func line(_ words: String, _ y: CGFloat, _ size: CGFloat) {
                (words as NSString).draw(at: NSPoint(x: 34, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: ink])
            }
            line("COASTAL SURVEY     /     0\(index + 1)", 286, 15)
            line(title, 228, 38)
            for bar in 0..<12 {
                let height = 78 + 55 * sin(Double(bar) / 2 + Double(index) * 2)
                pdf.setFillColor(NSColor(srgbRed: 0.06, green: 0.52, blue: 0.57, alpha: 1).cgColor)
                pdf.fill(CGRect(x: 34 + bar * 35, y: 68, width: 24, height: Int(height)))
            }
            line("Water level by hour", 28, 17)
            NSGraphicsContext.restoreGraphicsState()
            pdf.endPDFPage()
        }
        pdf.closePDF()
        return [(.fileURL, Data(url.absoluteString.utf8)), (.string, Data(url.path.utf8))]
    }
}
