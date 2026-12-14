import Foundation
import UniformTypeIdentifiers

struct ClipboardAppData: Equatable {
    let name: String
    let formats: [String]

    init?(types: [String]) {
        guard let first = types.first(where: { Self.role(of: $0) == .app }) else { return nil }
        name = Self.name(forType: first)
        formats = types.filter { Self.role(of: $0) != .bookkeeping }
    }

    var title: String { "\(name) data" }
    var formatsFact: String { formats.count == 1 ? "1 format" : "\(formats.count) formats" }
    var facts: [String] { [title, formatsFact] }
    static let explanation = "Pastes back into the app it came from, exactly as copied."
    static let shortNote = "Pastes back into its app. ⌃⌘V pastes its name and formats."
    var summary: String { "\(title)\n\(Self.explanation)" }
    var formatList: String { formats.joined(separator: "\n") }
    var pasteText: String { ([title] + formats).joined(separator: "\n") }
    var searchTerms: [String] { [title, "app data"] + formats }

    enum Role: Equatable { case known, bookkeeping, app }

    static let knownTypes: Set<String> = [
        "public.utf8-plain-text", "public.utf16-external-plain-text", "public.utf16-plain-text", "com.apple.traditional-mac-plain-text",
        "public.rtf", "com.apple.flat-rtfd", "public.html", "com.apple.webarchive", "com.adobe.pdf",
        "com.apple.property-list",
        "public.file-url", "public.url", "public.url-name", "com.apple.icns", "com.apple.finder.node",
        "NSFilenamesPboardType", "Apple files promise pasteboard type", "Apple URL pasteboard type", "WebURLsWithTitlesPboardType"
    ]
    static let knownPrefixes = ["public.", "com.apple.finder.", "CorePasteboardFlavorType "]
    static let bookkeepingTypes: Set<String> = [
        "com.apple.WebKit.custom-pasteboard-data", "com.apple.linkpresentation.metadata", "NeXT smart paste pasteboard type",
        "com.apple.NSFilePromiseItemMetaData"
    ]
    static let bookkeepingPrefixes = ["org.chromium.", "org.mozilla.", "org.nspasteboard.", "com.apple.pasteboard.", "dyn."]

    static func role(of type: String) -> Role {
        if bookkeepingTypes.contains(type) || bookkeepingPrefixes.contains(where: type.hasPrefix) { return .bookkeeping }
        if knownTypes.contains(type) || knownPrefixes.contains(where: type.hasPrefix) { return .known }
        if let declared = UTType(type), declared.conforms(to: .image) || declared.conforms(to: .text) { return .known }
        return .app
    }

    private static let genericLabels: Set<String> = ["internal", "pasteboard", "clipboard", "data", "private", "custom"]

    static func name(forType type: String) -> String {
        let labels = type.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return "App" }
        let vendor = labels[1]
        let app = labels.count >= 3 ? labels[2] : nil
        if let app, isWord(app), !genericLabels.contains(app.lowercased()) { return capitalized(app) }
        return isWord(vendor) ? capitalized(vendor) : "App"
    }
    private static func isWord(_ label: String) -> Bool {
        guard let first = label.first, first.isLetter else { return false }
        return label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
    private static func capitalized(_ label: String) -> String {
        label.contains(where: \.isUppercase) ? label : label.prefix(1).uppercased() + label.dropFirst()
    }
}
