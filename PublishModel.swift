import Foundation

struct PublishDifference: Equatable {
    var latestVersion: String
    var detail: String
    var nextVersion: String? = nil

    static let longestVersion = "88.88.88"

    static func shownVersion(_ value: Any?) -> String? {
        guard let text = value as? String,
              text.range(of: "^[0-9]{1,2}(\\.[0-9]{1,2}){1,2}$", options: .regularExpression) != nil else { return nil }
        return text
    }
}

struct PublishCandidate: Equatable {
    var productName: String = "ClipEdge"
    var id: String
    var version: String
    var fingerprint: String
    var archiveSHA256: String
    var changes: String
    var previousVersion: String
    var receiptSHA256: String = ""
}

enum PublishState: Equatable {
    case hidden
    case checking
    case current(version: String)
    case unknown(String)
    case rebuildRequired(String)
    case rebuildable(String)
    case rebuilding
    case different(PublishDifference)
    case preparing(PublishDifference)
    case ready(PublishCandidate, PublishDifference)
    case reviewing(PublishCandidate, PublishDifference)
    case publishing(PublishCandidate, PublishDifference)
    case verifying(PublishCandidate, PublishDifference)
    case failed(String, PublishDifference?)
    case publishFailed(String, PublishCandidate, PublishDifference)

    var needsRebuild: Bool {
        switch self {
        case .rebuildRequired, .rebuildable: return true
        default: return false
        }
    }

    var isBusy: Bool {
        switch self {
        case .checking, .rebuilding, .preparing, .reviewing, .publishing, .verifying: return true
        default: return false
        }
    }

    var presentation: PublishPresentation {
        func shown(_ title: String, _ help: String, bright: Bool = false) -> PublishPresentation {
            PublishPresentation(isVisible: true, title: title, help: help, isBusy: isBusy,
                                isEnabled: !isBusy, emphasis: bright ? .bright : .neutral)
        }
        switch self {
        case .hidden, .current:
            return PublishPresentation(isVisible: false, title: "", help: "", isBusy: false,
                                       isEnabled: false, emphasis: .neutral)
        case .checking:
            return shown("Checking release…", "Checking whether this copy matches the latest published release.")
        case .unknown(let detail):
            return shown("Check release ⇧⌘P", "Release status unavailable. \(detail) Click to retry.")
        case .rebuildRequired(let detail):
            return shown("Rebuild needed ⇧⌘P", detail)
        case .rebuildable(let detail):
            return shown("Rebuild ⇧⌘P", detail + " Click to rebuild this copy from its source. It then quits, installs the new build and reopens.")
        case .rebuilding:
            return shown("Rebuilding…", "Building this copy from its source. When the build matches the source, it quits, installs the new build and reopens.")
        case .different(let difference):
            return shown(difference.nextVersion.map { "Publish \($0)… ⇧⌘P" } ?? "Publish… ⇧⌘P", difference.detail + " Prepare and test a release for review. A published match cannot confirm another installation’s version.", bright: true)
        case .preparing:
            return shown("Preparing release…", "Freezing, testing and signing this copy. Nothing is published yet.", bright: true)
        case .ready:
            return shown("Review release… ⇧⌘P", "A frozen, tested release is ready for your decision. Nothing new will be built.", bright: true)
        case .reviewing:
            return shown("Review release…", "The tested release is waiting for your decision.", bright: true)
        case .publishing:
            return shown("Publishing…", "Uploading the exact release you approved.", bright: true)
        case .verifying:
            return shown("Verifying release…", "Checking that the latest public release matches this copy.", bright: true)
        case .failed(let detail, let difference):
            return shown("Retry release ⇧⌘P", detail + " Click to check the release again.", bright: difference != nil)
        case .publishFailed(let detail, _, _):
            return shown("Retry release ⇧⌘P", detail + " Publication is unverified. Retry checks the public release, then resumes the same frozen candidate.")
        }
    }
}

struct PublishPresentation: Equatable {
    enum Emphasis { case bright, neutral }
    var isVisible: Bool
    var title: String
    var help: String
    var isBusy: Bool
    var isEnabled: Bool
    var emphasis: Emphasis
    var progress: Double? = nil

    var percent: Int? {
        guard let progress, progress.isFinite else { return nil }
        return Int((min(max(progress, 0), 1) * 100 + 1e-9).rounded(.down))
    }
}

enum PublishFailure: LocalizedError, Equatable {
    case message(String)
    case logged(String, URL)
    case prepareAgain(String, URL?)
    var errorDescription: String? {
        switch self { case .message(let text), .logged(let text, _), .prepareAgain(let text, _): return text }
    }
    var log: URL? {
        switch self { case .message: return nil; case .logged(_, let url): return url; case .prepareAgain(_, let url): return url }
    }
    var needsNewCandidate: Bool { if case .prepareAgain = self { return true }; return false }

    /// What the failure dialog says first: the failure's opening sentence, which names what happened.
    var headline: String {
        let text = localizedDescription
        guard let end = text.range(of: ". ") else { return text.hasSuffix(".") ? String(text.dropLast()) : text }
        return String(text[..<end.lowerBound])
    }
    /// The rest of the failure: why, and what to do next. Empty when the headline says it all.
    var explanation: String {
        let text = localizedDescription
        guard let end = text.range(of: ". ") else { return "" }
        return String(text[end.upperBound...])
    }
}
