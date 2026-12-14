import AppKit

struct ClipboardPreviewBriefVault: Equatable {
    let root: URL
    private static let toolSuffix = ["projects", "clipedge", "src", "tools", "publisher.sh"]

    init?(publisherTool: URL) {
        let tool = publisherTool.standardizedFileURL
        let components = tool.pathComponents
        guard components.count > Self.toolSuffix.count, Array(components.suffix(Self.toolSuffix.count)) == Self.toolSuffix else { return nil }
        var ancestor = tool
        for _ in Self.toolSuffix { ancestor.deleteLastPathComponent() }
        var isDirectory: ObjCBool = false
        let source = ancestor.appendingPathComponent("projects/clipedge/src", isDirectory: true)
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
        self.root = ancestor
    }
    var name: String { root.lastPathComponent }
    var projects: URL { root.appendingPathComponent("projects", isDirectory: true) }
    func contract(slug: String) -> URL {
        projects.appendingPathComponent("clipedge-preview-\(slug)", isDirectory: true).appendingPathComponent("AGENTS.md")
    }
}

struct ClipboardPreviewBriefRecord: Equatable {
    /// "projects/clipedge-preview-iwork/AGENTS.md", as the vault reads it.
    let path: String
    let url: URL
    let obsidianURL: URL
    let prompt: String
    let appended: Bool
    var sentence: String { "\(appended ? "Request added to" : "Brief written"): \(path)" }
}

enum ClipboardPreviewBriefResult: Equatable {
    case written(ClipboardPreviewBriefRecord)
    case failed(String)
}

struct ClipboardPreviewAsker {
    let vault: ClipboardPreviewBriefVault
    var now: () -> Date = Date.init
    var pasteboard: NSPasteboard = .general
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    func write(_ entry: ClipboardEntry, note: String?, attachments: [PreviewAttachment] = []) -> ClipboardPreviewBriefResult {
        write(ClipboardPreviewBrief(entry: entry, note: note), attachments: attachments)
    }

    static func isOpenBrief(_ text: String, alias: String) -> Bool {
        guard text.hasPrefix("---\n"), let end = text.range(of: "\n---\n") else { return false }
        let lines = text[text.startIndex..<end.lowerBound].split(separator: "\n")
        func value(_ key: String) -> String? { lines.first { $0.hasPrefix(key) }.map { $0.dropFirst(key.count).trimmingCharacters(in: .whitespaces) } }
        let aliases = (value("aliases:") ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "[]")).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let status = value("status:") ?? ""
        return aliases.contains(alias) && status != "completed" && status != "abandoned"
    }

    func write(_ brief: ClipboardPreviewBrief, attachments: [PreviewAttachment] = []) -> ClipboardPreviewBriefResult {
        let fm = FileManager.default
        var file = vault.contract(slug: brief.slug)
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: vault.projects.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .failed("The vault's projects folder is not at \(vault.projects.path), so no brief was written.")
        }
        guard file.standardizedFileURL.path.hasPrefix(vault.projects.standardizedFileURL.path + "/clipedge-preview-") else {
            return .failed("The brief's place is outside the vault's projects folder, so it was not written.")
        }
        let day = Self.day(now())
        var name = "clipedge-preview-\(brief.slug)", appended = false, extra = 0
        while fm.fileExists(atPath: file.path) {
            guard Self.safeDestination(file, projects: vault.projects) else {
                return .failed("The brief destination contains a symbolic link, so nothing was written.")
            }
            if let text = try? String(contentsOf: file, encoding: .utf8), Self.isOpenBrief(text, alias: name) { appended = true; break }
            extra += 1
            let dated = "\(brief.slug)-\(day)" + (extra > 1 ? "-\(extra)" : "")
            name = "clipedge-preview-\(dated)"
            file = vault.contract(slug: dated)
        }
        var attachmentFolder: URL?
        do {
            guard Self.safeDestination(file, projects: vault.projects) else {
                return .failed("The brief destination contains a symbolic link, so nothing was written.")
            }
            let project = file.deletingLastPathComponent()
            try fm.createDirectory(at: project, withIntermediateDirectories: true)
            let saved = try PreviewAttachment.save(attachments, in: project)
            attachmentFolder = saved.folder
            let addition = appended ? brief.request(on: day, attachmentLinks: saved.links)
                : brief.document(on: day, project: name, attachmentLinks: saved.links)
            let prompt = appended ? try String(contentsOf: file, encoding: .utf8) + addition : addition
            try Data(prompt.utf8).write(to: file, options: appended ? .atomic : .withoutOverwriting)
            let path = "projects/\(name)/AGENTS.md"
            return .written(ClipboardPreviewBriefRecord(path: path, url: file, obsidianURL: Self.obsidianURL(vault: vault.name, path: path),
                                                        prompt: prompt, appended: appended))
        } catch {
            if let attachmentFolder { try? fm.removeItem(at: attachmentFolder) }
            return .failed("The brief could not be written to \(file.path): \(error.localizedDescription)")
        }
    }

    private static func safeDestination(_ file: URL, projects: URL) -> Bool {
        let base = projects.standardizedFileURL
        for url in [base, file.deletingLastPathComponent(), file] {
            if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { return false }
        }
        return file.standardizedFileURL.path.hasPrefix(base.path + "/")
    }

    @discardableResult
    func copyPrompt(_ record: ClipboardPreviewBriefRecord) -> Bool {
        let item = NSPasteboardItem()
        item.setString(record.prompt, forType: .string)
        item.setData(Data(), forType: Self.transientType)
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    func openInObsidian(_ record: ClipboardPreviewBriefRecord) { open(record.obsidianURL) }

    static func obsidianURL(vault: String, path: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._/"))
        let note = path.hasSuffix(".md") ? String(path.dropLast(3)) : path
        let file = note.addingPercentEncoding(withAllowedCharacters: allowed) ?? note
        let name = vault.addingPercentEncoding(withAllowedCharacters: allowed) ?? vault
        return URL(string: "obsidian://open?vault=\(name)&file=\(file)")!
    }

    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
