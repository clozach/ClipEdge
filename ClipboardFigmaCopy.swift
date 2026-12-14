import Foundation

struct ClipboardFigmaCopy: Equatable {
    enum Editor: Equatable {
        case design, figJam, slides, devMode, sites, buzz, make, draw, other

        init(editorType: String?) {
            switch editorType {
            case "design": self = .design
            case "whiteboard": self = .figJam
            case "slides": self = .slides
            case "dev_handoff": self = .devMode
            case "sites": self = .sites
            case "cooper": self = .buzz
            case "figmake": self = .make
            case "illustration": self = .draw
            default: self = .other
            }
        }
        var name: String {
            switch self {
            case .design: return "Figma Design"
            case .figJam: return "FigJam"
            case .slides: return "Figma Slides"
            case .devMode: return "Figma Dev Mode"
            case .sites: return "Figma Sites"
            case .buzz: return "Figma Buzz"
            case .make: return "Figma Make"
            case .draw: return "Figma Draw"
            case .other: return "Figma"
            }
        }
        var route: (segment: String, mode: String?) {
            switch self {
            case .design, .other: return ("design", nil)
            case .figJam: return ("board", nil)
            case .slides: return ("slides", nil)
            case .devMode: return ("design", "dev")
            case .sites: return ("site", nil)
            case .buzz: return ("buzz", nil)
            case .make: return ("make", nil)
            case .draw: return ("design", "draw")
            }
        }
    }

    enum Selection: Equatable {
        case layers(first: String, more: [String])
        case cut
        case otherData
    }

    enum Elsewhere: Equatable {
        case nothing
        case text(String)

        init(text: String?) {
            if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self = .text(text) } else { self = .nothing }
        }
    }

    let editor: Editor
    let host: String
    let slug: String?
    let selection: Selection
    let elsewhere: Elsewhere
    let link: URL

    init?(html: Data, sourceURL: String?, elsewhere: Elsewhere) {
        guard let meta = Self.figmeta(in: html),
              let fileKey = meta["fileKey"] as? String, Self.isFileKey(fileKey),
              let host = (meta["environment"] as? String)?.lowercased(), Self.isFigmaHost(host) else { return nil }
        let selection: Selection
        if meta["dataType"] == nil || (meta["dataType"] as? String) == "scene" {
            guard let nodes = meta["selectedNodeData"] as? String, let layers = Self.selection(nodes) else { return nil }
            selection = layers
        } else { selection = .otherData }
        let editor = Editor(editorType: meta["editorType"] as? String)
        let slug = Self.slug(sourceURL: sourceURL, fileKey: fileKey)
        guard let link = Self.link(host: host, editor: editor, fileKey: fileKey, slug: slug, selection: selection) else { return nil }
        self.editor = editor
        self.host = host
        self.slug = slug
        self.selection = selection
        self.elsewhere = elsewhere
        self.link = link
    }

    var fileName: String? {
        guard let slug else { return nil }
        let name = slug.components(separatedBy: "---")
            .map { $0.replacingOccurrences(of: "-", with: " ") }
            .joined(separator: " - ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.isEmpty ? nil : name
    }
    var site: String { ClipboardFlavors.site(host) }
    var layerCount: Int? { if case .layers(_, let more) = selection { return 1 + more.count }; return nil }
    var carriedText: String? { if case .text(let text) = elsewhere { return text }; return nil }

    private var from: String { fileName.map { " from \($0)" } ?? "" }
    private var layersTitle: String {
        switch selection {
        case .layers(_, let more): return more.isEmpty ? "1 Figma layer\(from)" : "\(1 + more.count) Figma layers\(from)"
        case .cut: return fileName.map { "Figma layers cut from \($0)" } ?? "Figma layers, cut"
        case .otherData: return "Figma clipboard data\(from)"
        }
    }
    var title: String { carriedText.map(ClipboardSummary.title) ?? layersTitle }
    var origin: String {
        if carriedText != nil, case .layers(_, let more) = selection, more.isEmpty { return "Figma text\(from)" }
        return layersTitle
    }
    var facts: [String] { (carriedText == nil ? [] : [origin]) + [editor.name, site] }
    var explanation: String {
        let carriesText = carriedText != nil
        switch selection {
        case .cut:
            return "Cut from the file. Paste into Figma to put the layers back; "
                + (carriesText ? "other apps receive their text. Send to › Open in opens a link to the file." : "a plain-text paste gives a link to the file.")
        case .otherData:
            return "Paste into Figma to use it; "
                + (carriesText ? "other apps receive its text. Send to › Open in opens a link to the file." : "a plain-text paste gives a link to the file.")
        case .layers(_, let more):
            let (layers, them, their) = more.isEmpty ? ("this layer", "it", "its") : ("these layers", "them", "their")
            return carriesText
                ? "Paste into Figma to get \(layers) back, editable. Other apps receive \(their) text; Send to › Open in opens a link to \(them)."
                : "Paste into Figma to get \(layers) back, editable. Other apps receive nothing from \(them); a plain-text paste gives a link to \(them) instead."
        }
    }
    var shortNote: String {
        let several = (layerCount ?? 1) > 1
        switch (selection, carriedText != nil) {
        case (.cut, false): return "Cut. Paste into Figma to put it back."
        case (.cut, true): return "Cut. Paste into Figma to put it back; ⌃⌘V pastes its text."
        case (.otherData, true): return "Paste into Figma to use it. ⌃⌘V pastes its text."
        case (.layers, true): return several ? "Paste into Figma for the layers. ⌃⌘V pastes their text." : "Paste into Figma for the layer. ⌃⌘V pastes its text."
        case (.layers, false), (.otherData, false): return "Paste into Figma. ⌃⌘V pastes a link."
        }
    }
    var summary: String { "\(carriedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? title)\n\(explanation)" }
    var searchTerms: [String] { [fileName ?? "", "Figma", editor.name, site] }

    static let markerWindow = 8 << 10
    static let figmetaLimit = 1 << 20

    private static func figmeta(in html: Data) -> [String: Any]? {
        let start = html.startIndex
        guard let open = html.range(of: Data("(figmeta)".utf8), in: start..<min(html.endIndex, start + markerWindow)),
              let close = html.range(of: Data("(/figmeta)".utf8), in: open.upperBound..<min(html.endIndex, open.upperBound + figmetaLimit)),
              html.range(of: Data("<!--(figma)".utf8), in: close.upperBound..<min(html.endIndex, close.upperBound + markerWindow)) != nil,
              let json = Data(base64Encoded: Data(html[open.upperBound..<close.lowerBound])) else { return nil }
        return (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
    }
    private static func isFileKey(_ key: String) -> Bool {
        (22...128).contains(key.count) && key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
    static func isFigmaHost(_ host: String) -> Bool {
        (host == "figma.com" || host.hasSuffix(".figma.com"))
            && host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }
    private static func selection(_ nodes: String) -> Selection? {
        if nodes.isEmpty { return .cut }
        let ids = nodes.split(separator: ",").compactMap { entry -> String? in
            let id = entry.prefix { $0 != "|" }.trimmingCharacters(in: .whitespaces)
            return id.isEmpty ? nil : id
        }
        guard let first = ids.first else { return nil }
        return .layers(first: first, more: Array(ids.dropFirst()))
    }
    private static func slug(sourceURL: String?, fileKey: String) -> String? {
        guard let sourceURL, let url = URL(string: sourceURL), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host?.lowercased(), isFigmaHost(host) else { return nil }
        let segments = url.pathComponents.filter { $0 != "/" }
        guard segments.count >= 3, segments[1] == fileKey, !segments[2].isEmpty, !segments[2].contains("/") else { return nil }
        return segments[2]
    }
    private static func link(host: String, editor: Editor, fileKey: String, slug: String?, selection: Selection) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/" + ([editor.route.segment, fileKey] + (slug.map { [$0] } ?? [])).joined(separator: "/")
        var query: [URLQueryItem] = []
        if case .layers(let first, _) = selection { query.append(URLQueryItem(name: "node-id", value: first.replacingOccurrences(of: ":", with: "-"))) }
        if let mode = editor.route.mode { query.append(URLQueryItem(name: "m", value: mode)) }
        components.queryItems = query.isEmpty ? nil : query
        return components.url
    }
}

extension ClipboardFigmaCopy: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String {
        let what: String
        switch selection {
        case .layers(_, let more): what = more.isEmpty ? "1 layer" : "\(1 + more.count) layers"
        case .cut: what = "cut"
        case .otherData: what = "other data"
        }
        return "Figma copy (\(editor.name), \(what))"
    }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: ["editor": editor.name, "layers": layerCount as Any]) }
}
