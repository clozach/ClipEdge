import Foundation

enum ClipboardBrowserTab: Int, CaseIterable {
    case all, text, images, colors
    var title: String { switch self { case .all: return "All"; case .images: return "Images"; case .text: return "Text"; case .colors: return "Colors" } }
    var numberKey: String { String(rawValue) }
    var keyCodes: (row: UInt16, keypad: UInt16) {
        ([29, 18, 19, 20, 21, 23, 22, 26, 28, 25][rawValue], [82, 83, 84, 85, 86, 87, 88, 89, 91, 92][rawValue])
    }
    func includes(_ entry: ClipboardEntry) -> Bool {
        switch self {
        case .all: return true
        case .images: return entry.isImage
        case .text:
            switch entry.kind {
            case .text, .link, .html: return true
            case .figma(let copy): return copy.carriedText != nil
            case .image, .file, .appData, .other: return false
            }
        case .colors: return entry.swatchColor != nil
        }
    }
    func visible(_ entries: [ClipboardEntry], query: String) -> [ClipboardEntry] {
        entries.filter { entry in
            guard includes(entry) else { return false }
            if self == .colors, !query.isEmpty, let color = entry.swatchColor {
                return entry.matches(query, also: ClipboardColor.hexLabel(color))
            }
            return entry.matches(query)
        }
    }
}
