import Foundation

enum PublishLimits {
    static let releaseNotes = 125_000
    static let releaseNoteBytes = 400_000
    static let reply = 524_288

    static let statusSeconds: TimeInterval = 45
    static let rebuildSeconds: TimeInterval = 1_200
    static let silentSeconds: TimeInterval = 600
    static let ceilingSeconds: TimeInterval = 3_600
    static let heartbeatSeconds: TimeInterval = 20

    static func counted(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: number)) ?? String(number)
    }
}
