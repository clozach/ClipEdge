import AppKit
import UniformTypeIdentifiers

struct ClipboardTypedPreview: Equatable {
    let type: NSPasteboard.PasteboardType
    let ext: String
    var fileName: String { "Clipboard.\(ext)" }
    var formatName: String { ext.uppercased() }
    var fact: String { "Quick Look shows its \(formatName) format" }

    static let preferred: [NSPasteboard.PasteboardType] = [
        .rtf, .init("public.json"), .init("net.daringfireball.markdown"), .init("public.comma-separated-values-text"),
        .init("public.tab-separated-values-text"), .init("public.xml"), .init("com.apple.property-list")
    ]
    static let webRendered: Set<String> = ["public.html", "public.xhtml", "com.apple.webarchive", "public.svg-image"]
    static let plainTextTypes: Set<String> = ["public.plain-text", "public.text"]

    static func choice(for entry: ClipboardEntry) -> ClipboardTypedPreview? {
        guard entry.fileURLs.isEmpty else { return nil }
        let values = entry.values
        guard !values.contains(where: { ClipboardFlavors.isPicture($0.type) }) else { return nil }
        let types = values.map(\.type)
        for type in preferred where types.contains(type) {
            if let ext = fileExtension(of: type) { return ClipboardTypedPreview(type: type, ext: ext) }
        }
        let others = types.compactMap { type in fileExtension(of: type).map { (type, $0) } }
        if let code = others.first(where: { UTType($0.0.rawValue)?.conforms(to: .sourceCode) == true }) { return ClipboardTypedPreview(type: code.0, ext: code.1) }
        return others.first.map { ClipboardTypedPreview(type: $0.0, ext: $0.1) }
    }

    static func fileExtension(of type: NSPasteboard.PasteboardType) -> String? {
        let id = type.rawValue
        guard !webRendered.contains(id), !plainTextTypes.contains(id), let declared = UTType(id), declared.isDeclared,
              !declared.conforms(to: .html), !declared.conforms(to: .image), !declared.conforms(to: .pdf),
              let ext = declared.preferredFilenameExtension, !ext.isEmpty else { return nil }
        return ext
    }
}
