import Foundation

enum UpdateMenuRow: Equatable {
    case status(String)
    case automatic(isOn: Bool)
    case check(enabled: Bool)
    case install(String)
    case copyReviewPrompt
    case whatsNew(String)
    case goBack(String)
    case getRelease
    case separator
}

enum UpdateStatus {
    struct Snapshot {
        var productName: String = "ClipEdge"
        var version: AppVersion
        var availability: UpdateAvailability
        var preference: UpdatePreference
        var phase: UpdatePhase
        var lastUpdate: UpdateRecord?
        var canGoBack: Bool
        var now: Date
    }

    static func when(_ date: Date, now: Date) -> String {
        let formatter = DateFormatter()
        formatter.doesRelativeDateFormatting = true
        formatter.dateStyle = .medium
        formatter.timeStyle = Calendar.current.isDate(date, inSameDayAs: now) ? .short : .none
        formatter.formattingContext = .middleOfSentence
        return formatter.string(from: date)
    }

    static func message(for failure: UpdateFailure, productName: String = "ClipEdge") -> String {
        switch failure {
        case .offline(let detail): return detail
        case .feedUnreadable(let detail): return "GitHub's release list could not be read (\(detail))."
        case .noArchive: return "The newest release has no \(productName) download attached."
        case .archiveTooLarge(let bytes): return "The download is an unexpected size (\(bytes / 1_048_576) MB), so it was not used."
        case .unsafeArchive(let entry): return "The download was not used: it holds something unexpected (\(entry))."
        case .notClipEdge(let detail): return "The download was not used: \(detail)."
        case .signatureMismatch(let detail): return "The download was not installed: \(detail)."
        case .versionMismatch(let expected, let found): return "The download was not installed: it is \(productName) \(found), not the \(expected) the release names."
        case .historyNotSaved: return "\(productName) could not save your data, so it did not restart."
        case .installFailed(let detail): return "The new version could not be put in place, so the one you have was kept (\(detail))."
        case .cannotGoBack(let detail): return "The earlier version could not be brought back (\(detail))."
        }
    }

    static func line(_ snapshot: Snapshot) -> String {
        let product = snapshot.productName
        let name = "\(product) \(snapshot.version)"
        switch snapshot.availability {
        case .blocked(.maintainerCopy): return "\(name) is your maintainer copy. Rebuild it to update; public releases won’t replace it."
        case .blocked(.builtFromSource): return "\(name) was built on this Mac. It changes when it is rebuilt."
        case .blocked(.unsigned): return "\(name) can't update itself: this copy has no developer signature."
        case .blocked(.movedByMacOS): return "\(name) can't update itself from here. Move it to your Applications folder, then open it again."
        case .blocked(.folderLocked(let folder)): return "\(name) can't update itself: this account can't change \(folder)."
        case .available: break
        }
        let off = snapshot.preference == .automatic ? "" : " Automatic updates are off."
        switch snapshot.phase {
        case .checking: return "Looking for a newer version…"
        case .downloading(let release): return "Downloading \(product) \(release.version)…"
        case .ready(let staged):
            return snapshot.preference == .automatic
                ? "\(product) \(staged.release.version) is ready. It installs when \(product) is not in use."
                : "\(product) \(staged.release.version) is ready to install."
        case .resting(nil):
            switch snapshot.preference {
            case .unasked: return "\(name). Automatic updates are off."
            case .automatic: return "\(name). The first check runs within a minute."
            case .manual: return "\(name).\(off)"
            }
        case .resting(.current(let date)):
            return "\(name) is the newest version. Checked \(when(date, now: snapshot.now)).\(off)"
        case .resting(.failed(let date, let failure)):
            let retry = snapshot.preference == .automatic ? " \(product) tries again within the hour." : ""
            return "\(name). The last check (\(when(date, now: snapshot.now))) did not finish: \(message(for: failure, productName: product))\(retry)"
        }
    }

    static func badge(_ snapshot: Snapshot) -> String? {
        guard case .available = snapshot.availability else { return nil }
        if case .ready(let staged) = snapshot.phase { return "\(staged.release.version) ready" }
        if let record = currentRecord(snapshot), snapshot.now.timeIntervalSince(record.date) < 7 * 24 * 60 * 60 {
            return "updated to \(record.to)"
        }
        return nil
    }

    static func rows(_ snapshot: Snapshot) -> [UpdateMenuRow] {
        var rows: [UpdateMenuRow] = [.status(line(snapshot))]
        switch snapshot.availability {
        case .available:
            rows += [.separator, .automatic(isOn: snapshot.preference == .automatic)]
            switch snapshot.phase {
            case .ready(let staged):
                rows.append(.install("Install \(snapshot.productName) \(staged.release.version) and Reopen"))
                if snapshot.preference != .automatic { rows.append(.copyReviewPrompt) }
            case .resting: rows.append(.check(enabled: true))
            case .checking, .downloading: rows.append(.check(enabled: false))
            }
        case .blocked(.builtFromSource), .blocked(.unsigned):
            rows += [.separator, .getRelease]
        case .blocked:
            break
        }
        if let record = currentRecord(snapshot) {
            var extra: [UpdateMenuRow] = []
            if record.page != nil { extra.append(.whatsNew("What's New in \(snapshot.productName) \(record.to)")) }
            if snapshot.canGoBack { extra.append(.goBack("Go Back to \(snapshot.productName) \(record.from)…")) }
            if !extra.isEmpty { rows += [.separator] + extra }
        }
        return rows
    }

    static let reviewPromptTitle = "Copy Review Prompt"

    static func releaseTag(_ version: AppVersion) -> String {
        let parts = version.parts + Array(repeating: 0, count: max(0, 3 - version.parts.count))
        return "v" + parts.map(String.init).joined(separator: ".")
    }

    static func compareLink(page: URL?, from installed: AppVersion, to target: AppVersion) -> URL? {
        guard let page, page.scheme == "https", page.host == "github.com" else { return nil }
        let parts = page.path.split(separator: "/")
        guard parts.count >= 3, parts[2] == "releases" else { return nil }
        return URL(string: "https://github.com/\(parts[0])/\(parts[1])/compare/\(releaseTag(installed))...\(releaseTag(target))")
    }

    static func reviewPrompt(productName: String, installed: AppVersion, staged: StagedUpdate) -> String {
        let release = staged.release
        let signed = release.signed
        let unknown = "not recorded by this copy"
        let signature = signed == nil
            ? "not checked. This copy has no publisher key, so it relies on Apple's code signature alone."
            : "checked and valid. The release description is signed by the \(productName) publisher, and the downloaded archive matches it."
        return [
            "I use \(productName) on my Mac. It offers to update itself from version \(installed) to version \(release.version).",
            "Please review this update and answer in plain language. Start with \"Install\" or \"Do not install\", then explain why in one short paragraph.",
            "",
            "Release page: \(release.page?.absoluteString ?? "not given")",
            "Changes since my version: \(compareLink(page: release.page, from: installed, to: release.version)?.absoluteString ?? "not available")",
            "SHA-256 of the downloaded app archive: \(signed?.archiveSHA256 ?? unknown)",
            "Source digest recorded by the publisher: \(signed?.sourceDigest ?? unknown)",
            "Publisher's signature: \(signature)",
            "",
            "Look through the changes for anything that sends my information somewhere new, asks for new permissions, installs other software, or does something the release notes do not mention. If you cannot open the links, say so instead of guessing.",
        ].joined(separator: "\n")
    }

    private static func currentRecord(_ snapshot: Snapshot) -> UpdateRecord? {
        guard snapshot.availability != .blocked(.maintainerCopy), let record = snapshot.lastUpdate, AppVersion(record.to) == snapshot.version else { return nil }
        return record
    }
}
