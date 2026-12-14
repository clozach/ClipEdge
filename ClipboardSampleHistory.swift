import AppKit

enum ClipboardHistorySource: String {
    case real, sample

    static let defaultsKey = "ClipEdgeHistorySource"

    static var directory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ClipEdge", isDirectory: true)
    }

    func url(in directory: URL? = Self.directory) -> URL? {
        switch self {
        case .real: return directory?.appendingPathComponent("History.plist", isDirectory: false)
        case .sample: return directory?.appendingPathComponent("Sample", isDirectory: true)
            .appendingPathComponent("History.plist", isDirectory: false)
        }
    }

    var other: Self { self == .real ? .sample : .real }

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .real
    }

    func save(in defaults: UserDefaults = .standard) { defaults.set(rawValue, forKey: Self.defaultsKey) }
}

enum ClipboardSampleHistory {
    static let capacity = 50
    static let seedLimits: [(kind: String, count: Int)] = [("prose", 6), ("figma", 4), ("link", 4), ("image", 4)]

    static func isProse(_ entry: ClipboardEntry) -> Bool {
        switch entry.kind {
        case .text, .html: break
        default: return false
        }
        guard entry.swatchColor == nil, let text = entry.plainText?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.count <= 2_000 else { return false }
        let words = text.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) }
        return words.count >= 6
    }

    static func seedKind(_ entry: ClipboardEntry) -> String? {
        switch entry.kind {
        case .figma: return "figma"
        case .link: return "link"
        case .image: return "image"
        default: return isProse(entry) ? "prose" : nil
        }
    }

    static func seed(from entries: [ClipboardEntry]) -> [ClipboardEntry] {
        var taken: [String: Int] = [:]
        return entries.filter { entry in
            guard let kind = seedKind(entry), let limit = seedLimits.first(where: { $0.kind == kind })?.count,
                  taken[kind, default: 0] < limit else { return false }
            taken[kind, default: 0] += 1
            return true
        }
    }

    static func seedRecords(from entries: [ClipboardEntry]) -> [ClipboardHistoryFile.Record] {
        seed(from: entries).map { entry in
            var record = ClipboardHistoryFile.record(entry)
            record.pin = nil
            return record
        }
    }

    static func adding(_ record: ClipboardHistoryFile.Record, to records: [ClipboardHistoryFile.Record]) -> [ClipboardHistoryFile.Record] {
        var newest = record
        newest.pin = records.first { $0.fingerprint == record.fingerprint }?.pin
        let updated = [newest] + records.filter { $0.fingerprint != newest.fingerprint }
        let pinnedCount = updated.filter { $0.pin != nil }.count
        var slots = max(newest.pin == nil ? 1 : 0, capacity - pinnedCount)
        return updated.filter { entry in
            if entry.pin != nil { return true }
            guard slots > 0 else { return false }
            slots -= 1
            return true
        }
    }

    static func moving(_ records: [ClipboardHistoryFile.Record], from: Int, to: Int) -> [ClipboardHistoryFile.Record]? {
        guard records.indices.contains(from - 1), records.indices.contains(to - 1) else { return nil }
        var moved = records
        moved.insert(moved.remove(at: from - 1), at: to - 1)
        return moved
    }

    static func removing(_ records: [ClipboardHistoryFile.Record], at position: Int) -> [ClipboardHistoryFile.Record]? {
        guard records.indices.contains(position - 1) else { return nil }
        var kept = records
        kept.remove(at: position - 1)
        return kept
    }

    static func menuLabel(_ title: String) -> String {
        let flat = title.split(whereSeparator: \.isNewline).first.map(String.init) ?? title
        guard flat.count > 32 else { return flat }
        let cut = flat.prefix(32)
        let word = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return word.trimmingCharacters(in: .whitespaces) + "…"
    }
}
