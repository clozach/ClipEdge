import Foundation
import CryptoKit

struct AppVersion: Comparable, Hashable, CustomStringConvertible {
    let parts: [Int]

    init?(_ text: String) {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") { trimmed.removeFirst() }
        let pieces = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard !pieces.isEmpty, pieces.count <= 4 else { return nil }
        var parts: [Int] = []
        for piece in pieces {
            guard !piece.isEmpty, piece.count <= 9, piece.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Int(piece) else { return nil }
            parts.append(value)
        }
        while parts.count > 1, parts.last == 0 { parts.removeLast() }
        self.parts = parts
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        for index in 0..<max(lhs.parts.count, rhs.parts.count) {
            let left = index < lhs.parts.count ? lhs.parts[index] : 0
            let right = index < rhs.parts.count ? rhs.parts[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    var description: String {
        (parts.count == 1 ? parts + [0] : parts).map(String.init).joined(separator: ".")
    }
}

enum UpdatePreference: String, Codable { case unasked, automatic, manual }

struct UpdateRelease: Equatable {
    let version: AppVersion
    let archive: URL
    let archiveBytes: Int
    let page: URL?
    var archiveName: String? = nil
    var manifest: URL? = nil
    var signature: URL? = nil
    var signed: SignedRelease? = nil
}

struct SignedRelease: Equatable {
    let archiveBytes: Int
    let archiveSHA256: String
    let sourceDigest: String
}

enum PublisherKey: Equatable {
    case absent
    case key(Data)
    case damaged

    static func parse(_ value: Any?) -> PublisherKey {
        guard let value else { return .absent }
        guard let text = value as? String, let data = Data(base64Encoded: text), data.count == ReleaseSignature.keyBytes,
              (try? Curve25519.Signing.PublicKey(rawRepresentation: data)) != nil else { return .damaged }
        return .key(data)
    }
}

struct ReleaseTrust: Equatable {
    var key: PublisherKey
    var bundleIdentifier: String
    static let unkeyed = ReleaseTrust(key: .absent, bundleIdentifier: "")
}

struct ReleaseManifest: Equatable {
    let product: String
    let version: String
    let archiveName: String
    let archiveBytes: Int
    let archiveSHA256: String
    let sourceDigest: String
}

enum ReleaseSignature {
    static let schema = 2
    static let infoKeySuffix = "UpdateSigningKey"
    static let keyBytes = 32
    static let signatureBytes = 64
    static let manifestLimit = 65_536
    static let signatureLimit = 1_024

    static func manifestName(_ product: String) -> String { product + "-manifest.json" }
    static func signatureName(_ product: String) -> String { manifestName(product) + ".sig" }

    static func damagedKey(_ product: String) -> String {
        "this copy's check for the \(product) publisher's signature is damaged. Download \(product) again from its release page"
    }
    static func unsigned(_ product: String) -> String { "the release has no signature from the \(product) publisher" }
    static func wrongSignature(_ product: String) -> String { "its signature is not the \(product) publisher's" }
    static let unreadable = "its signed description could not be read"
    static let otherRelease = "its signed description is for another app or version"
    static let otherArchive = "its signed description names a different download"
    static let changedArchive = "the downloaded file differs from the signed release"

    static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    static func isDigest(_ text: String) -> Bool {
        text.count == 64 && text.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    static func signatureBytes(fromAsset data: Data) -> Data? {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let bytes = Data(base64Encoded: text), bytes.count == signatureBytes else { return nil }
        return bytes
    }

    static func isValid(signatureAsset: Data, for manifest: Data, key: Data) -> Bool {
        guard let signature = signatureBytes(fromAsset: signatureAsset),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key) else { return false }
        return publicKey.isValidSignature(signature, for: manifest)
    }

    static func manifest(from data: Data) -> ReleaseManifest? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["schema"] as? Int == schema,
              let product = object["product"] as? String, let version = object["version"] as? String,
              let archiveName = object["archiveName"] as? String, let archiveBytes = object["archiveBytes"] as? Int,
              let archiveSHA256 = object["archiveSHA256"] as? String, isDigest(archiveSHA256),
              let sourceDigest = object["sourceDigest"] as? String, isDigest(sourceDigest) else { return nil }
        return ReleaseManifest(product: product, version: version, archiveName: archiveName, archiveBytes: archiveBytes,
                               archiveSHA256: archiveSHA256, sourceDigest: sourceDigest)
    }

    static func check(manifest data: Data, signatureAsset: Data, key: Data, productName: String,
                      bundleIdentifier: String, version: AppVersion, archiveName: String?, archiveBytes: Int) -> Result<SignedRelease, UpdateFailure> {
        guard isValid(signatureAsset: signatureAsset, for: data, key: key) else { return .failure(.notClipEdge(wrongSignature(productName))) }
        guard let manifest = manifest(from: data) else { return .failure(.notClipEdge(unreadable)) }
        guard manifest.product == bundleIdentifier, AppVersion(manifest.version) == version else { return .failure(.notClipEdge(otherRelease)) }
        guard manifest.archiveName == archiveName, manifest.archiveBytes == archiveBytes else { return .failure(.notClipEdge(otherArchive)) }
        return .success(SignedRelease(archiveBytes: manifest.archiveBytes, archiveSHA256: manifest.archiveSHA256, sourceDigest: manifest.sourceDigest))
    }

    static func requireMatch(_ archive: Data, _ signed: SignedRelease) throws {
        guard archive.count == signed.archiveBytes, sha256(archive) == signed.archiveSHA256 else {
            throw UpdateFailure.notClipEdge(changedArchive)
        }
    }
}

enum UpdateBlocker: Equatable {
    case maintainerCopy
    case builtFromSource
    case unsigned
    case movedByMacOS
    case folderLocked(String)
}

enum UpdateAvailability: Equatable {
    case available(feed: URL)
    case blocked(UpdateBlocker)

    static func resolve(bundle: URL, feedText: String?, isAdHoc: () -> Bool, folderWritable: () -> Bool, preservesMaintainerBuild: Bool = false) -> UpdateAvailability {
        if preservesMaintainerBuild { return .blocked(.maintainerCopy) }
        guard let feedText, let feed = URL(string: feedText), feed.scheme == "https" || feed.isFileURL else {
            return .blocked(.builtFromSource)
        }
        if isAdHoc() { return .blocked(.unsigned) }
        if bundle.path.contains("/AppTranslocation/") { return .blocked(.movedByMacOS) }
        if !folderWritable() { return .blocked(.folderLocked(bundle.deletingLastPathComponent().path)) }
        return .available(feed: feed)
    }
}

enum UpdateFailure: Error, Equatable, Codable {
    case offline(String)
    case feedUnreadable(String)
    case noArchive
    case archiveTooLarge(Int)
    case unsafeArchive(String)
    case notClipEdge(String)
    case signatureMismatch(String)
    case versionMismatch(expected: String, found: String)
    case historyNotSaved
    case installFailed(String)
    case cannotGoBack(String)
}

enum UpdateCheck: Equatable, Codable {
    case current(Date)
    case failed(Date, UpdateFailure)

    var date: Date {
        switch self { case .current(let date), .failed(let date, _): return date }
    }
}

struct StagedUpdate: Equatable {
    let release: UpdateRelease
    let app: URL
}

enum UpdatePhase: Equatable {
    case resting(UpdateCheck?)
    case checking
    case downloading(UpdateRelease)
    case ready(StagedUpdate)
}

struct UpdateRecord: Codable, Equatable {
    let from: String
    let to: String
    let date: Date
    let receipt: URL
    let page: URL?
}

enum UpdateFeed {
    static let archiveLimit = 100 * 1024 * 1024

    static let listQuery = "?per_page=12"
    static let metadataLimit = 1_048_576

    static func stableRelease(_ data: Data, archiveTemplate: String, repository: String) throws -> [String: Any] {
        guard data.count <= metadataLimit,
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              rows.count <= 12 else { throw UpdateFailure.feedUnreadable("invalid stable release list") }
        var selected: (version: AppVersion, row: [String: Any])?
        for row in rows {
            guard row["draft"] as? Bool == false, row["prerelease"] as? Bool == false,
                  let tag = row["tag_name"] as? String,
                  tag.range(of: #"^v(0|[1-9][0-9]{0,7})\.(0|[1-9][0-9]{0,7})\.(0|[1-9][0-9]{0,7})$"#,
                            options: .regularExpression) != nil, let version = AppVersion(tag),
                  let assets = row["assets"] as? [[String: Any]] else { continue }
            let name = archiveTemplate.replacingOccurrences(of: "{version}", with: String(tag.dropFirst()))
            let matches = assets.filter { $0["name"] as? String == name }
            guard !matches.isEmpty else { continue }
            guard matches.count == 1, let asset = matches.first,
                  asset["state"] as? String == "uploaded",
                  let size = asset["size"] as? Int, (1...archiveLimit).contains(size),
                  asset["browser_download_url"] as? String == "https://github.com/\(repository)/releases/download/\(tag)/\(name)"
            else { throw UpdateFailure.feedUnreadable("invalid or ambiguous stable app archive") }
            if selected == nil || selected!.version < version {
                selected = (version, row)
            }
        }
        guard let selected else { throw UpdateFailure.noArchive }
        return selected.row
    }

    static func release(from data: Data, allowLocal: Bool = false, assetPrefix: String = "ClipEdge", exactName: String? = nil) -> Result<UpdateRelease, UpdateFailure> {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.feedUnreadable("the release list was not readable"))
        }
        guard let tag = object["tag_name"] as? String, let version = AppVersion(tag) else {
            return .failure(.feedUnreadable("the release has no version number"))
        }
        func link(_ value: Any?) -> URL? {
            guard let text = value as? String, let url = URL(string: text) else { return nil }
            return url.scheme == "https" || (allowLocal && url.isFileURL) ? url : nil
        }
        let assets = object["assets"] as? [[String: Any]] ?? []
        func named(_ wanted: String) -> URL? {
            let matches = assets.filter { $0["name"] as? String == wanted }
            return matches.count == 1 ? link(matches[0]["browser_download_url"]) : nil
        }
        for asset in assets {
            guard let name = asset["name"] as? String, name.hasPrefix(assetPrefix), name.hasSuffix(".zip"), exactName == nil || name == exactName,
                  let archive = link(asset["browser_download_url"]) else { continue }
            let bytes = asset["size"] as? Int ?? 0
            guard bytes <= archiveLimit else { return .failure(.archiveTooLarge(bytes)) }
            return .success(UpdateRelease(version: version, archive: archive, archiveBytes: bytes,
                                          page: link(object["html_url"]), archiveName: name,
                                          manifest: named(ReleaseSignature.manifestName(assetPrefix)),
                                          signature: named(ReleaseSignature.signatureName(assetPrefix))))
        }
        return .failure(.noArchive)
    }
}

enum UpdateArchive {
    static func unsafeEntry(in entries: [String], bundleName: String) -> String? {
        entries.first { entry in
            let parts = entry.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            if entry.hasPrefix("/") || entry.contains("\\") || parts.contains("..") { return true }
            return parts.first != bundleName && parts.first != "__MACOSX"
        }
    }
}

enum UpdateSchedule {
    static let checkEvery: TimeInterval = 24 * 60 * 60
    static let retryAfter: TimeInterval = 60 * 60
    static let quietSeconds: TimeInterval = 120

    static func isDue(last: UpdateCheck?, now: Date) -> Bool {
        guard let last else { return true }
        let elapsed = now.timeIntervalSince(last.date)
        if elapsed < 0 { return true }
        switch last {
        case .current: return elapsed >= checkEvery
        case .failed: return elapsed >= retryAfter
        }
    }
}
