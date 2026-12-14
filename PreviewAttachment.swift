import Foundation

struct PreviewAttachment: Decodable {
    let name: String
    let data: Data

    static func save(_ attachments: [PreviewAttachment], in project: URL) throws -> (folder: URL?, links: [String]) {
        guard !attachments.isEmpty else { return (nil, []) }
        let fm = FileManager.default
        let folder = project.appendingPathComponent("attachments-" + UUID().uuidString.lowercased(), isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            var links: [String] = []
            for (index, attachment) in attachments.enumerated() {
                let leaf = attachment.name.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? "attachment"
                let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._"))
                let safe = String(String.UnicodeScalarView(leaf.unicodeScalars.map { allowed.contains($0) && $0.isASCII ? $0 : "_" })).prefix(120)
                let filename = "\(index + 1)-" + (safe.isEmpty ? "attachment" : String(safe))
                try attachment.data.write(to: folder.appendingPathComponent(filename), options: .withoutOverwriting)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: folder.appendingPathComponent(filename).path)
                links.append("[\(filename)](\(folder.lastPathComponent)/\(filename))")
            }
            return (folder, links)
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }
}
