import Foundation

struct RebuildSpec: Decodable {
    var build: String
    var app: String
    var reinstall: String
}

struct PublisherProduct: Decodable {
    var name: String
    var repository: String
    var bundleIdentifier: String
    var infoPrefix: String
    var identityAlgorithm: String
    var identityPrefixes: [String]
    var identityExact: [String]
    var exportScript: String
    var testScripts: [String]
    var releaseScript: String
    var archiveTemplate: String
    var appTemplate: String
    var allowInitialRelease: Bool
    var preserveLatestTag: String? = nil
    var excludePrefixes: [String]? = nil
    var sourceMappings: [String: String]? = nil
    var rebuild: RebuildSpec? = nil
    var updateSigningKey: String? = nil
    var signingKeyScript: String? = nil
    static var current = PublisherProduct(name: "ClipEdge", repository: "clozach/ClipEdge", bundleIdentifier: "local.codex.ClipEdge",
        infoPrefix: "ClipEdge", identityAlgorithm: "clipedge-content-v1", identityPrefixes: [],
        identityExact: ["Resources/AppIcon.icns", "tools/build.sh", "tools/publisher/Identity.swift", "tools/publisher/IdentityMain.swift", "tools/publisher/ProductSpec.swift", "tools/release-kit-sources.sh"],
        exportScript: "tools/export-source.sh", testScripts: ["tools/test.sh", "tools/test-install.sh", "tools/test-update.sh"],
        releaseScript: "tools/release.sh", archiveTemplate: ".build/releases/ClipEdge-{version}-macOS-universal.zip",
        appTemplate: ".build/releases/ClipEdge-{version}.app", allowInitialRelease: false,
        rebuild: RebuildSpec(build: "tools/build.sh", app: ".build/ClipEdge.app", reinstall: "tools/reinstall.sh"),
        updateSigningKey: "77DVLXV6EBNmN257V+5RN9bxlMcUJCG3XgKneddcTlU=",
        signingKeyScript: "tools/release-key.sh")

    static func configure(root: URL) throws {
        let file = root.appendingPathComponent("release-product.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let product = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        let scripts = [product.exportScript, product.releaseScript] + product.testScripts
            + (product.rebuild.map { [$0.build, $0.app, $0.reinstall] } ?? []) + (product.signingKeyScript.map { [$0] } ?? [])
        guard !product.name.isEmpty, !product.repository.isEmpty,
              scripts.allSatisfy({ !$0.hasPrefix("/") && !$0.split(separator: "/").contains("..") && !$0.contains("\\") }),
              !product.archiveTemplate.hasPrefix("/"), !product.appTemplate.hasPrefix("/"),
              !product.archiveTemplate.split(separator: "/").contains(".."), !product.appTemplate.split(separator: "/").contains(".."),
              product.updateSigningKey == nil || (product.signingKeyScript != nil && Self.isPublicKey(product.updateSigningKey!)) else {
            throw NSError(domain: "Release product", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid release product configuration."])
        }
        current = product
    }
    func archive(_ version: String) -> String { archiveTemplate.replacingOccurrences(of: "{version}", with: version) }
    func app(_ version: String) -> String { appTemplate.replacingOccurrences(of: "{version}", with: version) }
    var bundleName: String { name + ".app" }
    var manifestName: String { name + "-manifest.json" }
    var signatureName: String { manifestName + ".sig" }
    var signsReleases: Bool { updateSigningKey != nil }
    static let publicKeyBytes = 32
    static func isPublicKey(_ text: String) -> Bool { Data(base64Encoded: text)?.count == publicKeyBytes }
}
