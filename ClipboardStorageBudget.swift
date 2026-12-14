import Foundation

struct ClipboardStorageBudget: Equatable {
    let totalBytes: Int64
    let freeBytes: Int64

    static let share = 0.01
    static let lowLimit: Int64 = 1_000_000_000
    static let ceiling = 20_000

    var limit: Int64 { Int64(Double(max(0, freeBytes)) * Self.share) }
    var isLow: Bool { limit < Self.lowLimit }

    static func measure(at url: URL) -> ClipboardStorageBudget? {
        var probe = url
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 { probe.deleteLastPathComponent() }
        guard let values = try? probe.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = values.volumeTotalCapacity, let free = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return ClipboardStorageBudget(totalBytes: Int64(total), freeBytes: free)
    }
}

struct ClipboardStorageReport: Equatable {
    let budget: ClipboardStorageBudget
    let usedBytes: Int64

    var isLow: Bool { budget.isLow }

    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    private static func percent(_ part: Int64, of whole: Int64) -> String {
        guard whole > 0 else { return "0%" }
        let share = Double(part) / Double(whole) * 100
        return share < 0.1 && part > 0 ? "under 0.1%" : String(format: share < 10 ? "%.1f%%" : "%.0f%%", share)
    }

    var shares: (used: Double, clipEdge: Double, free: Double) {
        let total = Double(max(1, budget.totalBytes))
        let free = min(1, max(0, Double(budget.freeBytes) / total))
        let clipEdge = min(1 - free, max(0, Double(usedBytes) / total))
        return (1 - free - clipEdge, clipEdge, free)
    }

    var bytes: (used: Int64, clipEdge: Int64, free: Int64) {
        let free = max(0, min(budget.totalBytes, budget.freeBytes))
        let clipEdge = max(0, min(budget.totalBytes - free, usedBytes))
        return (max(0, budget.totalBytes - free - clipEdge), clipEdge, free)
    }
    static func roundedSize(_ bytes: Int64) -> String {
        let gb = Double(bytes) / 1_000_000_000
        if gb.rounded() >= 1 { return "\(Int(gb.rounded())) GB" }
        let mb = (Double(bytes) / 1_000_000).rounded()
        return bytes > 0 && mb < 1 ? "<1 MB" : "\(Int(mb)) MB"
    }
    static func roundedPercent(_ share: Double) -> String {
        let percent = share * 100
        if percent <= 0 { return "0%" }
        if percent >= 1 { return "\(Int(percent.rounded()))%" }
        if percent < 0.01 { return "<0.01%" }
        return String(format: "%.1g%%", percent)
    }
    var usage: (used: String, clipEdge: String, free: String) {
        let b = bytes, s = shares
        func line(_ size: Int64, _ share: Double) -> String { "\(Self.roundedSize(size)) | \(Self.roundedPercent(share))" }
        return (line(b.used, s.used), line(b.clipEdge, s.clipEdge), line(b.free, s.free))
    }

    static let heading = "This Mac is low on space"
    static let advice = "Free up space, or add storage, so ClipEdge can keep more of your history."
    var summary: String {
        let total = budget.totalBytes, used = max(0, total - budget.freeBytes)
        return "Disk \(Self.size(total)): used \(Self.size(used)) (\(Self.percent(used, of: total))), "
            + "free \(Self.size(budget.freeBytes)) (\(Self.percent(budget.freeBytes, of: total))). "
            + "ClipEdge's history \(Self.size(usedBytes)) (\(Self.percent(usedBytes, of: total)) of the disk), "
            + "\(Self.percent(usedBytes, of: budget.limit)) of the \(Self.size(budget.limit)) it may keep, 1% of free space."
    }
}
