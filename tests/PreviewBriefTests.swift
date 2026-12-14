import AppKit

@main enum PreviewBriefTests {
    private static var assertions = 0
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        guard condition() else { fatalError("FAIL: \(message)") }
    }
    private typealias Values = ClipboardWebCopies.Values
    private static func entry(_ values: Values) -> ClipboardEntry {
        let summary = ClipboardSummary.make(from: [ClipboardPayload(values: values)])
        return ClipboardEntry(fingerprint: UUID().uuidString, capturedAt: Date(), payloads: [ClipboardPayload(values: values)],
                              title: summary.title, detail: summary.detail, kind: summary.kind, thumbnail: summary.thumbnail)
    }
    private static func type(_ name: String) -> NSPasteboard.PasteboardType { NSPasteboard.PasteboardType(name) }
    private static func key(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], _ characters: String = "") -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }
    private static let askKey = key(0, [.option, .command], "a")
    private static let fixedDay = Date(timeIntervalSince1970: 1_791_000_000)
    private static var day: String { ClipboardPreviewAsker.day(fixedDay) }

    private static func makeVault() -> (vault: ClipboardPreviewBriefVault, root: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ClipEdge-brief-vault-\(UUID().uuidString)", isDirectory: true)
        let tools = root.appendingPathComponent("projects/clipedge/src/tools", isDirectory: true)
        try! FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try! Data("#!/bin/bash\n".utf8).write(to: tools.appendingPathComponent("publisher.sh"))
        return (ClipboardPreviewBriefVault(publisherTool: tools.appendingPathComponent("publisher.sh"))!, root)
    }

    static func main() {
        _ = NSApplication.shared
        vaultChecks()
        slugChecks()
        contentChecks()
        writeChecks()
        attachmentChecks()
        transientCopyChecks()
        windowChecks()
        drawerChecks()
        print("PASS: \(assertions) preview-brief assertions; a temporary vault, made-up copies")
    }

    private static func vaultChecks() {
        let (vault, root) = makeVault()
        defer { try? FileManager.default.removeItem(at: root) }
        check(vault.root.standardizedFileURL == root.standardizedFileURL && vault.name == root.lastPathComponent, "the vault is the tool's ancestor holding projects/clipedge/src, named by its folder")
        check(vault.contract(slug: "iwork").path == root.standardizedFileURL.appendingPathComponent("projects/clipedge-preview-iwork/AGENTS.md").path, "a brief lives at projects/clipedge-preview-<slug>/AGENTS.md")
        check(ClipboardPreviewBriefVault(publisherTool: URL(fileURLWithPath: "/tmp/elsewhere/tools/publisher.sh")) == nil, "a tool outside projects/clipedge/src names no vault")
        check(ClipboardPreviewBriefVault(publisherTool: root.appendingPathComponent("projects/clipedge/src/publisher.sh")) == nil, "nor one at the wrong depth")
        let hollow = FileManager.default.temporaryDirectory.appendingPathComponent("ClipEdge-hollow-\(UUID().uuidString)/projects/clipedge/src/tools/publisher.sh")
        check(ClipboardPreviewBriefVault(publisherTool: hollow) == nil, "a path whose source folder does not exist names no vault")
        check(ClipboardPreviewBriefVault(publisherTool: root.appendingPathComponent("projects/clipedge/src/tools/../tools/publisher.sh")) != nil, "a path with a dot-dot inside still resolves to the same vault")
    }

    private static func slugChecks() {
        let cases: [(String, String)] = [("iWork", "iwork"), ("Notes", "notes"), ("Fixture", "fixture"), ("../../etc", "etc"), ("a/b c", "a-b-c"),
                                         ("..", "clipboard-item"), ("", "clipboard-item"), ("Ünïcode App", "n-code-app"), ("--x--", "x"),
                                         (String(repeating: "abcde-", count: 20), "abcde-abcde-abcde-abcde-abcde-abcde-abcd")]
        for (name, slug) in cases { check(ClipboardPreviewBrief.slug(name) == slug, "\(name) → \(slug) (got \(ClipboardPreviewBrief.slug(name)))") }
        check(ClipboardPreviewBrief.slug(String(repeating: "a", count: 100)).count == ClipboardPreviewBrief.slugLimit, "a long name is cut to the limit")
        check(ClipboardPreviewBrief.slug(for: entry(ClipboardWebCopies.appDataOnly)) == "fixture", "app data is named by its app")
        check(ClipboardPreviewBrief.slug(for: entry(ClipboardWebCopies.iWorkWithPicture)) == "iwork", "a picture with app data too")
        check(ClipboardPreviewBrief.slug(for: entry([(.png, ClipboardWebCopies.picture.png)])) == "image", "a plain picture is image")
        check(ClipboardPreviewBrief.slug(for: entry([(.string, Data("Fixture words".utf8))])) == "text", "text is text")
        check(ClipboardPreviewBrief.slug(for: entry([(.string, Data("https://example.com/fixture".utf8))])) == "text", "a link is text")
        check(ClipboardPreviewBrief.slug(for: entry(ClipboardWebCopies.figma())) == "figma", "Figma layers are figma")
        check(ClipboardPreviewBrief.slug(for: entry(ClipboardWebCopies.bookkeepingOnly)) == "clipboard-item", "a copy with nothing to read is clipboard-item")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ClipEdge-brief-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("fixture note.txt")
        try? Data("note".utf8).write(to: file)
        check(ClipboardPreviewBrief.slug(for: entry([(.fileURL, Data(file.absoluteString.utf8))])) == "file", "a Finder item is file")
        let (vault, root) = makeVault()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["../../etc", "a/b", "/", "..", "x\\y"] {
            let file = vault.contract(slug: ClipboardPreviewBrief.slug(name)).standardizedFileURL.path
            check(file.hasPrefix(vault.projects.standardizedFileURL.path + "/clipedge-preview-") && !file.contains("/../"), "\(name) cannot leave projects/ (\(file))")
        }
    }

    private static func contentChecks() {
        let data = entry([(ClipboardWebCopies.sketchLike, Data("clipedge-fixture-app-data".utf8) + Data(repeating: 0x5A, count: 40))])
        let brief = ClipboardPreviewBrief(entry: data, note: "  Show the layer's shape.  ")
        let document = brief.document(on: day)
        let frontmatter = """
        ---
        type: project
        aliases: [clipedge-preview-fixture]
        status: unstarted
        parked: \(day)
        created: \(day)
        bends_toward: [machines, programming]
        ---
        # A better preview for Fixture data in ClipEdge
        """
        check(document.hasPrefix(frontmatter + "\n"), "the brief opens with the project frontmatter and its title (\(document.prefix(260)))")
        for heading in ["## What was copied", "## The ask", "## Where the code lives", "## How to test", "## Definition of Done"] {
            check(document.contains("\n\(heading)\n"), "the brief has \(heading)")
        }
        let sections = document.components(separatedBy: "\n## ")
        check(sections.count == 6 && sections[1].hasPrefix("What was copied") && sections[2].hasPrefix("The ask") && sections[3].hasPrefix("Where the code lives")
              && sections[4].hasPrefix("How to test") && sections[5].hasPrefix("Definition of Done"), "in that order")
        check(sections[1].contains("- App: Fixture (its own clipboard format)") && sections[1].contains("- Formats (1):") && sections[1].contains("  `com.clipedge.fixture.sketchlike` · 65 bytes"),
              "it names the app and every format with its byte size")
        check(sections[1].contains("- Picture: no") && sections[1].contains("- Text: no") && sections[1].contains("- Quick Look today: ClipEdge's own text card"),
              "it says what is present and what Quick Look is handed today")
        check(sections[1].contains("title “Fixture data”, facts “1 format”") && sections[1].contains(ClipboardAppData.explanation), "it says what ClipEdge shows today")
        check(sections[2].hasPrefix("The ask\n\nShow the layer's shape.\n"), "Al's note is the ask, verbatim but for the spaces around it")
        check(!document.contains("clipedge-fixture-app-data") && !document.contains("ZZZZ"), "no payload bytes are in the brief")
        for name in ["ClipboardSummary.make", "ClipboardAppData", "ClipboardMaterializer.urls(for:)", "makePreview", "ClipboardHistoryCard", "ClipboardWebCopies", "AppDataTests"] {
            check(sections[3].contains(name), "the code map names \(name)")
        }
        check(sections[4].contains("ClipboardWebCopies") && sections[4].contains("--demo-web-copies") && sections[4].contains("AppDataTests") && sections[4].contains("projects/pixel-reveal/AGENTS.md § Recipe"),
              "how to test: a fixture, the suite, before/after captures")
        check(sections[5].contains("concepts/definition-of-done.md") && sections[5].contains("🏁"), "done is the vault's definition")
        check(document.hasSuffix("\n"), "the file ends with a newline")
        let silent = ClipboardPreviewBrief(entry: data, note: nil)
        check(silent.ask == ClipboardPreviewBrief.defaultAsk && ClipboardPreviewBrief(entry: data, note: "   ").ask == ClipboardPreviewBrief.defaultAsk, "without a note, the ask is the default sentence")
        let request = silent.request(on: day)
        check(request.hasPrefix("\n## Request on \(day)\n\n- App: Fixture") && request.contains("\n\(ClipboardPreviewBrief.defaultAsk)\n"), "a later request carries the formats and the note")

        let words = ClipboardPreviewBrief(entry: entry([(.string, Data("ClipEdge secret fixture words".utf8))]), note: nil).document(on: day)
        check(words.contains("# A better preview for text copies in ClipEdge") && words.contains("- Text: yes (4 words · 29 characters)") && words.contains("- Quick Look today: a text card of its words"),
              "a text copy's brief counts its words")
        check(!words.contains("secret") && words.contains("title: its first words"), "and never quotes them")
        let link = ClipboardPreviewBrief(entry: entry([(.string, Data("https://secret-fixture.example/path".utf8))]), note: nil).document(on: day)
        check(!link.contains("secret-fixture") && !link.contains("example") && link.contains("title: the address, facts: its site"), "a link's brief holds no address or site")
        let layers = ClipboardPreviewBrief(entry: entry(ClipboardWebCopies.figma(text: "Fixture caption")), note: nil).document(on: day)
        check(layers.contains("# A better preview for Figma copies in ClipEdge") && !layers.contains(ClipboardWebCopies.fileKey) && !layers.contains(ClipboardWebCopies.fileName)
              && !layers.contains("Fixture caption") && !layers.contains("figma.com/"), "a Figma copy's brief holds no file key, file name, words or link")
        check(layers.contains("title: its words, facts: where the text came from (the file's name), then “Figma Design · figma.com”"), "a text layer's brief says its title is its words")
        check(ClipboardPreviewBrief(entry: entry(ClipboardWebCopies.figma(editorType: "whiteboard", route: "board")), note: nil).document(on: day).contains("facts “FigJam · figma.com”"),
              "a FigJam copy's brief names its editor")
        let unknown = ClipboardPreviewBrief(entry: entry([(.html, Data("<p></p>".utf8))]), note: nil)
        check(unknown.slug == "clipboard-item" && unknown.document(on: day).contains("# A better preview for Clipboard item copies in ClipEdge"),
              "a copy with nothing to read is headed in ClipEdge's words, its slug still the folder's")
        let page = ClipboardPreviewBrief(entry: entry(ClipboardWebCopies.chatReply), note: nil).document(on: day)
        check(!page.contains("claude.ai") && !page.contains("chat page"), "a web copy's brief holds neither its site nor its words")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ClipEdge-brief-secret-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("secret-fixture-name.txt")
        try? Data("note".utf8).write(to: file)
        let finder = ClipboardPreviewBrief(entry: entry([(.fileURL, Data(file.absoluteString.utf8))]), note: nil).document(on: day)
        check(!finder.contains("secret-fixture-name") && !finder.contains(folder.path) && finder.contains("- Quick Look today: the Finder item itself")
              && finder.contains("# A better preview for Finder item copies in ClipEdge"), "a Finder item's brief holds no name or path, and is headed as a Finder item")
        let picture = ClipboardPreviewBrief(entry: entry(ClipboardWebCopies.iWorkWithPicture), note: nil).document(on: day)
        check(picture.contains("# A better preview for iWork data in ClipEdge") && picture.contains("- Picture: yes (96 × 64)") && picture.contains("- Quick Look today: the picture")
              && picture.contains("captioned “iWork data”"), "a picture with app data: the app named, the picture noted")
        let typed = ClipboardPreviewBrief(entry: entry([(ClipboardWebCopies.sketchLike, Data([1])), (type("public.json"), Data("{}".utf8))]), note: nil).document(on: day)
        check(typed.contains("- Quick Look today: `Clipboard.json`, its JSON format, as a typed file") && typed.contains("`public.json` · 2 bytes"), "a typed handoff is named with its file")
    }

    private static func writeChecks() {
        let (vault, root) = makeVault()
        defer { try? FileManager.default.removeItem(at: root) }
        var asker = ClipboardPreviewAsker(vault: vault, pasteboard: NSPasteboard.withUniqueName())
        asker.now = { fixedDay }
        let data = entry(ClipboardWebCopies.appDataOnly)
        guard case .written(let first) = asker.write(data, note: "Show the shape.") else { fatalError("FAIL: the first brief is written") }
        let file = vault.contract(slug: "fixture")
        check(first.path == "projects/clipedge-preview-fixture/AGENTS.md" && first.url == file && !first.appended && first.sentence == "Brief written: projects/clipedge-preview-fixture/AGENTS.md",
              "the record names the brief's place in the vault")
        let written = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        check(written == ClipboardPreviewBrief(entry: data, note: "Show the shape.").document(on: day) && first.prompt == written, "the file is the brief, and the prompt is the file")
        check(first.obsidianURL.absoluteString == "obsidian://open?vault=\(vault.name)&file=projects/clipedge-preview-fixture/AGENTS", "the Obsidian link names the vault and the note without .md")
        check(ClipboardPreviewAsker.obsidianURL(vault: "my vault", path: "projects/clipedge-preview-x/AGENTS.md").absoluteString == "obsidian://open?vault=my%20vault&file=projects/clipedge-preview-x/AGENTS", "spaces are percent-encoded")

        let again = entry([(ClipboardWebCopies.sketchLike, Data([9])), (type("public.json"), Data("{}".utf8))])
        guard case .written(let second) = asker.write(again, note: "Now with JSON.") else { fatalError("FAIL: a second ask on the same app is written") }
        let appended = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        check(second.appended && second.sentence == "Request added to: projects/clipedge-preview-fixture/AGENTS.md" && second.url == file, "the same app's project gains a request")
        check(appended.hasPrefix(written) && appended.hasSuffix(ClipboardPreviewBrief(entry: again, note: "Now with JSON.").request(on: day)) && second.prompt == appended,
              "the first brief is kept whole and the request follows it; the prompt is the whole file")
        check(appended.components(separatedBy: "\n## Request on ").count == 2 && appended.contains("`public.json` · 2 bytes") && appended.contains("Now with JSON."), "with the new formats and note")
        check((try? FileManager.default.contentsOfDirectory(atPath: vault.projects.path))?.sorted() == ["clipedge", "clipedge-preview-fixture"], "no second project for the same app")

        guard case .written(let picture) = asker.write(entry([(.png, ClipboardWebCopies.picture.png)]), note: nil) else { fatalError("FAIL: a picture's brief is written") }
        check(picture.path == "projects/clipedge-preview-image/AGENTS.md" && FileManager.default.fileExists(atPath: vault.contract(slug: "image").path), "a plain picture's brief is its own project")

        try? FileManager.default.removeItem(at: vault.projects)
        guard case .failed(let sentence) = asker.write(data, note: nil) else { fatalError("FAIL: without a projects folder nothing is written") }
        check(sentence.contains("projects folder") && !FileManager.default.fileExists(atPath: file.path), "the failure is a sentence, and nothing was written outside projects/ (\(sentence))")
        besideChecks()
    }

    private static func attachmentChecks() {
        let (vault, root) = makeVault()
        defer { try? FileManager.default.removeItem(at: root) }
        let asker = ClipboardPreviewAsker(vault: vault)
        let copy = entry(ClipboardWebCopies.appDataOnly)
        let bytes = Data("Explicit synthetic attachment".utf8)
        let attachments = [PreviewAttachment(name: "../../a](bad).txt", data: bytes), PreviewAttachment(name: "../../a](bad).txt", data: Data([2]))]
        guard case .written(let first) = asker.write(copy, note: "**Bold**\n\n- list", attachments: attachments),
              case .written(let second) = asker.write(copy, note: "Later", attachments: attachments) else { fatalError("FAIL: attachments saved") }
        let project = first.url.deletingLastPathComponent()
        let folders = (try? FileManager.default.contentsOfDirectory(at: project, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("attachments-") }) ?? []
        check(folders.count == 2 && second.appended && second.prompt.hasPrefix(first.prompt), "append preserves previous Markdown and attachments in distinct request folders")
        check(first.prompt.contains("**Bold**\n\n- list") && !first.prompt.contains("a](bad)"), "formatted ask is preserved; attachment names cannot inject Markdown")
        for folder in folders {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            check(files.count == 2 && Set(files.map(\.lastPathComponent)).count == 2, "duplicate names have unique safe paths")
            check(files.contains { (try? Data(contentsOf: $0)) == bytes }, "only explicit attachment bytes are copied intact")
            check(files.allSatisfy { second.prompt.contains("(\(folder.lastPathComponent)/\($0.lastPathComponent))") }, "every saved attachment has a local relative Markdown link")
        }
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try! FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let linked = vault.contract(slug: "text").deletingLastPathComponent()
        try! FileManager.default.createSymbolicLink(at: linked, withDestinationURL: outside)
        guard case .failed = asker.write(entry([(.string, Data("invented".utf8))]), note: nil, attachments: attachments) else { fatalError("FAIL: symlink refused") }
        check((try? FileManager.default.contentsOfDirectory(atPath: outside.path)) == [], "a symlink cannot send an attachment outside its project")
        let before = second.prompt
        try! FileManager.default.removeItem(at: second.url)
        try! FileManager.default.createSymbolicLink(at: second.url, withDestinationURL: outside.appendingPathComponent("AGENTS.md"))
        guard case .failed = asker.write(copy, note: "Refuse", attachments: attachments) else { fatalError("FAIL: linked contract refused") }
        check((try? FileManager.default.contentsOfDirectory(at: project, includingPropertiesForKeys: nil).count) == 3 && !before.isEmpty, "failed write creates no additional attachment folder or overwrites prior attachments")
    }

    private static func besideChecks() {
        let open = "---\ntype: project\naliases: [clipedge-preview-iwork]\nstatus: unstarted\nparked: 2026-10-11\n---\n# A brief\n"
        check(ClipboardPreviewAsker.isOpenBrief(open, alias: "clipedge-preview-iwork"), "an unstarted brief with its alias is open")
        check(ClipboardPreviewAsker.isOpenBrief(open.replacingOccurrences(of: "unstarted", with: "active"), alias: "clipedge-preview-iwork"), "so is an active one")
        for closed in ["completed", "abandoned"] {
            check(!ClipboardPreviewAsker.isOpenBrief(open.replacingOccurrences(of: "unstarted", with: closed), alias: "clipedge-preview-iwork"), "a \(closed) brief is closed")
        }
        check(!ClipboardPreviewAsker.isOpenBrief(open, alias: "clipedge-preview-iwork-2026-10-11"), "an alias is matched whole, never as a prefix of a dated sibling")
        check(!ClipboardPreviewAsker.isOpenBrief(open.replacingOccurrences(of: "clipedge-preview-iwork", with: "clipedge-preview-iwork-2026-10-11"), alias: "clipedge-preview-iwork"), "nor the other way round")
        check(ClipboardPreviewAsker.isOpenBrief(open.replacingOccurrences(of: "[clipedge-preview-iwork]", with: "[other, clipedge-preview-iwork]"), alias: "clipedge-preview-iwork"), "an alias among others counts")
        check(!ClipboardPreviewAsker.isOpenBrief("# No frontmatter\n", alias: "clipedge-preview-iwork") && !ClipboardPreviewAsker.isOpenBrief("---\nstatus: unstarted\n---\n", alias: "clipedge-preview-iwork"),
              "no frontmatter, or no alias, is not a ClipEdge brief")

        let (vault, root) = makeVault()
        defer { try? FileManager.default.removeItem(at: root) }
        var asker = ClipboardPreviewAsker(vault: vault, pasteboard: NSPasteboard.withUniqueName())
        asker.now = { fixedDay }
        let data = entry(ClipboardWebCopies.appDataOnly)
        let closedFile = vault.contract(slug: "fixture")
        let closedText = "---\ntype: project\naliases: [clipedge-preview-fixture]\nstatus: completed\n---\n# Done already\n"
        try! FileManager.default.createDirectory(at: closedFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(closedText.utf8).write(to: closedFile)
        guard case .written(let beside) = asker.write(data, note: "Again.") else { fatalError("FAIL: a brief is written beside a completed one") }
        let sibling = vault.contract(slug: "fixture-\(day)")
        check(!beside.appended && beside.path == "projects/clipedge-preview-fixture-\(day)/AGENTS.md" && beside.url == sibling, "past a completed brief, a dated sibling is written (\(beside.path))")
        check((try? String(contentsOf: closedFile, encoding: .utf8)) == closedText, "the completed brief is left as found")
        let written = (try? String(contentsOf: sibling, encoding: .utf8)) ?? ""
        check(written.hasPrefix("---\ntype: project\naliases: [clipedge-preview-fixture-\(day)]\nstatus: unstarted\nparked: \(day)\n") && written.contains("`projects/clipedge-preview-fixture/AGENTS.md` already exists")
              && written == ClipboardPreviewBrief(entry: data, note: "Again.").document(on: day, project: "clipedge-preview-fixture-\(day)"), "the sibling is parked under its own alias and says why it stands beside")
        guard case .written(let again) = asker.write(data, note: "And again.") else { fatalError("FAIL: a second ask the same day is written") }
        check(again.appended && again.url == sibling && !FileManager.default.fileExists(atPath: vault.contract(slug: "fixture-\(day)-2").path), "a second ask the same day joins the sibling; no -2 folder")
        let foreign = vault.contract(slug: "image")
        let foreignText = "---\ntype: project\naliases: [pictures-elsewhere]\nstatus: active\n---\n# Someone else's project\n"
        try! FileManager.default.createDirectory(at: foreign.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(foreignText.utf8).write(to: foreign)
        guard case .written(let picture) = asker.write(entry([(.png, ClipboardWebCopies.picture.png)]), note: nil) else { fatalError("FAIL: a picture's brief is written beside another project") }
        check(!picture.appended && picture.path == "projects/clipedge-preview-image-\(day)/AGENTS.md" && (try? String(contentsOf: foreign, encoding: .utf8)) == foreignText,
              "another project at the brief's place is left alone and the brief goes beside it")
        let live = vault.contract(slug: "text")
        try! FileManager.default.createDirectory(at: live.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data("---\ntype: project\naliases: [clipedge-preview-text]\nstatus: active\n---\n# Being worked\n".utf8).write(to: live)
        guard case .written(let joined) = asker.write(entry([(.string, Data("Fixture words".utf8))]), note: nil) else { fatalError("FAIL: a request joins an active brief") }
        check(joined.appended && joined.url == live && (try? String(contentsOf: live, encoding: .utf8))?.contains("## Request on \(day)") == true, "an active brief takes the request")
    }

    private static func transientCopyChecks() {
        let (vault, root) = makeVault()
        defer { try? FileManager.default.removeItem(at: root) }
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        defer { store.stop(); board.releaseGlobally() }
        board.clearContents(); board.writeObjects([ClipboardWebCopies.item([(.string, Data("Fixture words".utf8))])]); _ = store.saveNow(); store.cancelStaging()
        let before = store.entries.map(\.id)
        var asker = ClipboardPreviewAsker(vault: vault, pasteboard: board)
        asker.now = { fixedDay }
        guard case .written(let record) = asker.write(store.entries[0], note: nil) else { fatalError("FAIL: the brief is written") }
        check(asker.copyPrompt(record), "Copy prompt writes the clipboard")
        check(board.string(forType: .string) == record.prompt && board.pasteboardItems?.first?.types.contains(type("org.nspasteboard.TransientType")) == true,
              "the prompt is on the clipboard, marked transient")
        _ = store.saveNow()
        check(store.entries.map(\.id) == before, "ClipEdge's own capture skips it: the history is unchanged")
        check(!store.entries.contains { $0.plainText?.contains("clipedge-preview") == true }, "and no entry holds the brief")
    }

    private static func windowChecks() {
        check(ClipboardKeymap.window.action(for: askKey) == .ask, "⌥⌘A is the ask")
        check(ClipboardKeymap.window.action(for: key(0, .command, "a")) == nil && ClipboardKeymap.window.action(for: key(0, [.option, .command, .shift], "a")) == nil, "⌘A and ⇧⌥⌘A are not")
        let (vault, root) = makeVault()
        defer { try? FileManager.default.removeItem(at: root) }
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        func copy(_ values: Values) { board.clearContents(); board.writeObjects([ClipboardWebCopies.item(values)]); _ = store.saveNow() }
        copy([(.string, Data("Fixture words".utf8))]); copy(ClipboardWebCopies.appDataOnly)
        store.cancelStaging()
        let panel = WindowTestPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 470), styleMask: [], backing: .buffered, defer: true)
        let materializer = ClipboardMaterializer(root: ClipboardMaterializer.defaultRoot.deletingLastPathComponent().appendingPathComponent("ClipEdge-brief-window-\(UUID().uuidString)"))
        defer { materializer.removeAll(); store.stop(); board.releaseGlobally() }
        let history = ClipboardHistoryController(store: store, paster: ClipboardPaster(store: store, environment: .inert),
                                                 previewService: ClipboardPreviewService(materializer: materializer), panel: panel)
        history.prepare = { nil }
        let view = history.view
        var asked: ClipboardEntry?
        history.onAsk = { item, _ in asked = item }
        func press(_ event: NSEvent) -> Bool { history.handleKey(event) }
        var typingInSearch: Bool { (panel.firstResponder as? NSTextView)?.delegate === view.search }

        history.hotKeyPressed()
        check(!view.footer.items.map(\.title).contains { $0.hasPrefix("Ask for a preview") }, "without a maintainer vault the footer has no Ask for a preview")
        view.layoutSubtreeIfNeeded()
        let words = ceil(view.footer.hint.attributed(font: .systemFont(ofSize: 11), color: .labelColor).size().width)
        let buttonsEnd = view.footer.shownButtonFrames.map(\.maxX).max() ?? 0
        check(Set(view.footer.shownButtonFrames.map(\.minY)).count == 1 && view.footer.items.count == 7
              && view.footer.frame.height == ClipboardHistoryFooter.rowHeight
              && view.footer.hintFrame.minX >= buttonsEnd + ClipboardDesign.Gap.separate
              && view.footer.hintFrame.width >= words && view.footer.bounds.contains(view.footer.hintFrame),
              "its seven buttons share one row with the hint whole beside them (\(view.footer.hintFrame) for \(words); buttons end \(buttonsEnd) in \(view.footer.bounds.width))")
        check(press(askKey) && asked == nil && view.showsCard && typingInSearch, "⌥⌘A does nothing there")
        history.close()

        var opened: [URL] = []
        var asker = ClipboardPreviewAsker(vault: vault, pasteboard: board, open: { opened.append($0) })
        asker.now = { fixedDay }
        history.previewAsker = asker
        history.hotKeyPressed()
        let items = view.footer.items.map(\.title)
        check(items.last == "Ask for a preview ⌥⌘A" && items.count == 8, "a maintainer copy's footer ends with Ask for a preview and its key (\(items))")
        func hintShowsWhole(_ moment: String) {
            view.layoutSubtreeIfNeeded()
            let words = ceil(view.footer.hint.attributed(font: .systemFont(ofSize: 11), color: .labelColor).size().width)
            let buttons = view.footer.shownButtonFrames
            check(view.footer.hintFrame.width >= words && view.footer.frame.maxY == view.bounds.maxY && view.flip.frame.maxY <= view.footer.frame.minY
                  && view.footer.bounds.contains(view.footer.hintFrame) && buttons.allSatisfy { view.footer.bounds.insetBy(dx: 8, dy: 0).contains($0) && !$0.intersects(view.footer.hintFrame) }
                  && Set(buttons.map(\.minY)).count <= 2 && view.footer.frame.height >= ClipboardHistoryFooter.rowHeight + CGFloat(Set(buttons.map(\.minY)).count - 1) * ClipboardHistoryFooter.buttonRowStep,
                  "\(moment), every button shows whole on one or two rows and the hint “\(view.footer.hintText)” whole beside or under them, the card above the footer (\(view.footer.hintFrame) for \(words))")
        }
        hintShowsWhole("with eight buttons")
        paletteVersionChecks(view)
        _ = press(key(51, .command))
        check(view.canvas.armedID != nil && !view.footer.hintText.lowercased().contains("esc"), "⌘⌫ arms the row; the footer explains no Esc")
        hintShowsWhole("while a delete waits")
        _ = press(key(53))
        view.search.stringValue = "fixture"; history.view.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        check(!view.footer.hintText.lowercased().contains("esc"), "a search leaves the hint without Esc")
        hintShowsWhole("while searching")
        _ = press(key(53))
        check(history.selectedEntry === store.entries[0] && store.entries[0].appData != nil, "the app data is selected")
        check(press(askKey) && !history.isVisible && asked === store.entries[0], "Ask releases the palette with its original item")
        history.show()
        check(view.showsCard && typingInSearch, "palette reopens for a paste while composing")
        var pasted = ""
        history.close()
        history.prepare = { .init(localPaste: { pasted = board.string(forType: .string) ?? ""; return true }) }
        history.show()
        _ = press(key(125))
        check(press(key(36)) && pasted == "Fixture words" && asked?.appData != nil, "Return pastes into the local target and preserves the subject")
        history.show()
        asked = nil
        view.footer.items.last?.action()
        check(!history.isVisible && asked != nil, "footer also opens the independent request")
    }

    private static func frames(in view: NSView, except skipped: [NSView]) -> [NSRect] {
        view.subviews.filter { sub in !skipped.contains { $0 === sub } }.flatMap { [$0.frame] + frames(in: $0, except: skipped) }
    }
    private static func sameFrames(_ a: [NSRect], _ b: [NSRect]) -> Bool {
        let tolerance: CGFloat = 0.001
        return a.count == b.count && zip(a, b).allSatisfy { x, y in
            [x.minX - y.minX, x.minY - y.minY, x.width - y.width, x.height - y.height].allSatisfy { abs($0) < tolerance }
        }
    }
    private static func segmentedControls(in view: NSView) -> [NSSegmentedControl] {
        ((view as? NSSegmentedControl).map { [$0] } ?? []) + view.subviews.flatMap(segmentedControls(in:))
    }

    private static func paletteVersionChecks(_ view: ClipboardHistoryView) {
        let footer = view.footer, label = footer.versionLabel
        let restoreSize = view.frame.size, restoreScale = view.frame.width / max(1, view.bounds.width)
        check(segmentedControls(in: view).count == 1 && segmentedControls(in: view).allSatisfy { Swift.type(of: $0.cell!) == NSSegmentedCell.self },
              "the palette's one segmented control lets AppKit draw its segment text alone")
        check(label.superview === footer && label.stringValue == ClipboardVersionCorner.version(Bundle.main.infoDictionary)
              && label.accessibilityLabel() == ClipboardVersionCorner.spoken(label.stringValue) && label.font?.pointSize == ClipboardDesign.Text.version
              && !label.acceptsFirstResponder && !label.isSelectable, "the palette's footer carries the 6-point version label, unselectable and out of the key loop")
        var hintUnder = 0, hintBeside = 0
        for text in [70.0, 100.0, 175.0] {
            let scale = CGFloat(text / 100 * ClipboardSizes.textBase)
            for width in [view.minimumSize.width, 640, 1_200] as [CGFloat] {
                view.setFrameSize(NSSize(width: width * scale, height: 470 * scale))
                ClipboardZoom.apply(scale, to: view)
                view.needsLayout = true; footer.needsLayout = true
                view.layoutSubtreeIfNeeded()
                let hint = footer.subviews.first { $0 !== label && $0 is NSTextField && $0.frame == footer.hintFrame }!
                let beside = footer.hintFrame.maxY <= footer.shownButtonFrames.map(\.maxY).max()! + 1
                if beside { hintBeside += 1 } else { hintUnder += 1 }
                let at = "text \(text)%, \(Int(width)) wide, hint \(beside ? "beside" : "under") the buttons"
                let inset = max(ClipboardDesign.groupInset, ceil(ClipboardDesign.Radius.palette / scale))
                check(abs(label.frame.maxX - (footer.bounds.maxX - inset)) < 0.5 && label.frame.maxY == footer.bounds.maxY
                      && footer.frame.maxY == view.bounds.maxY && abs(footer.frame.maxX - view.bounds.maxX) < 0.001,
                      "\(at): the version sits at the palette's bottom right, clear of its rounded corner (\(label.frame) in \(footer.bounds))")
                let inView = view.convert(label.frame, from: footer)
                let others = footer.shownButtonFrames.map { view.convert($0, from: footer) } + [view.convert(footer.hintFrame, from: footer),
                              view.canvas.enclosingScrollView!.frame, view.search.frame, view.tabs.frame, view.selectButton.frame, view.publishControl.frame]
                check(others.allSatisfy { !$0.intersects(inView) } && (view.flip.isHidden || !view.flip.frame.intersects(inView)),
                      "\(at): it touches no button, hint or list")
                if !beside {
                    check(abs(footer.hintFrame.maxX - (label.frame.minX - ClipboardDesign.Gap.related)) < 0.5,
                          "\(at): the right-aligned hint ends 8 points short of the version")
                }
                let withLabel = frames(in: view, except: [label, hint]), hintWith = footer.hintFrame
                label.removeFromSuperview()
                view.needsLayout = true; footer.needsLayout = true
                view.layoutSubtreeIfNeeded()
                check(sameFrames(frames(in: view, except: [label, hint]), withLabel) && (!beside || footer.hintFrame == hintWith),
                      "\(at): nothing else moves or resizes for the version label")
                footer.addSubview(label)
            }
        }
        let lone = ClipboardHistoryFooter()
        lone.items = footer.items
        lone.hint = footer.hint + " · " + footer.hint
        for width in stride(from: CGFloat(360), through: 1_400, by: 40) {
            lone.frame = NSRect(x: 0, y: 0, width: width, height: lone.preferredHeight(for: width))
            lone.needsLayout = true
            lone.layoutSubtreeIfNeeded()
            let buttons = lone.shownButtonFrames, version = lone.versionLabel.frame
            let beside = lone.hintFrame.maxY <= buttons.map(\.maxY).max()! + 1
            if beside { hintBeside += 1; continue }
            hintUnder += 1
            check(abs(lone.hintFrame.maxX - (version.minX - ClipboardDesign.Gap.related)) < 0.5 && !lone.hintFrame.intersects(version)
                  && buttons.allSatisfy { !$0.intersects(version) } && version.maxY == lone.bounds.maxY,
                  "\(Int(width)) wide with the hint under the buttons, it ends 8 points short of the version (\(lone.hintFrame), \(version))")
            let withLabel = lone.shownButtonFrames
            lone.versionLabel.removeFromSuperview()
            lone.needsLayout = true
            lone.layoutSubtreeIfNeeded()
            check(lone.shownButtonFrames == withLabel && lone.frame.height == lone.preferredHeight(for: width)
                  && lone.hintFrame.maxX == lone.bounds.maxX - ClipboardDesign.groupInset,
                  "\(Int(width)) wide: only the hint's right end gives way to the version; buttons and footer height stay")
            lone.addSubview(lone.versionLabel)
        }
        check(hintUnder > 0 && hintBeside > 0, "the checks cover a footer with its hint beside the buttons (\(hintBeside)) and under them (\(hintUnder))")
        view.setFrameSize(restoreSize)
        ClipboardZoom.apply(restoreScale, to: view)
        view.needsLayout = true; footer.needsLayout = true
        view.layoutSubtreeIfNeeded()
    }

    private static func drawerChecks() {
        let (vault, root) = makeVault()
        defer { try? FileManager.default.removeItem(at: root) }
        let board = NSPasteboard.withUniqueName()
        let store = ClipboardStore(pasteboard: board, persistenceURL: nil)
        board.clearContents(); board.writeObjects([ClipboardWebCopies.item(ClipboardWebCopies.appDataOnly)]); _ = store.saveNow(); store.cancelStaging()
        let magnet = ClipboardMagnetController(panel: DrawerTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), commandClickEnabled: false)
        let drawer = ClipboardDrawerController(store: store, magnetController: magnet,
                                               panel: DrawerTestPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: true), defaults: nil)
        defer { drawer.stop(); store.stop(); board.releaseGlobally() }
        let listed = ClipboardPreviewAsker(vault: vault, pasteboard: board, open: { _ in })
        check(!ClipboardTileTooltip.rows(.drawer, asker: nil).contains { $0.0 == "Ask for a preview" } && !ClipboardTileTooltip.legendText(.drawer, asker: nil).contains("⌥⌘A"), "an ordinary copy's tile help has no such key")
        check(ClipboardTileTooltip.rows(.drawer, asker: listed).last! == ("Ask for a preview", "⌥⌘A") && ClipboardTileTooltip.legendText(.drawer, asker: listed).hasSuffix("Ask for a preview ← ⌥⌘A"), "a maintainer copy's tile help lists it")
        drawer.show(on: NSScreen.main!)
        func cardsHelp() -> [String] { drawer.browser.canvas.tiles.compactMap { $0.accessibilityHelp() } }
        check(!cardsHelp().isEmpty && cardsHelp().allSatisfy { !$0.contains("Ask for a preview") }, "without an asker, the drawer's cards say nothing of ⌥⌘A")
        drawer.browser.layoutSubtreeIfNeeded()
        check(drawer.browser.canvas.selected?.entry.appData != nil, "the app data is selected")
        check(!drawer.handleDrawerKey(askKey) && drawer.isVisible, "without a maintainer vault ⌥⌘A is not the drawer's")
        var asker = ClipboardPreviewAsker(vault: vault, pasteboard: board, open: { _ in })
        asker.now = { fixedDay }
        drawer.previewAsker = asker
        check(cardsHelp().allSatisfy { $0.hasSuffix("Ask for a preview: " + ClipboardKeymap.drawer.spoken(.ask)!) }, "given one, the drawer's cards list ⌥⌘A at once, with nothing else to set")
        drawer.previewAsker = nil
        check(cardsHelp().allSatisfy { !$0.contains("Ask for a preview") }, "and taking it away takes the key from their help")
        drawer.previewAsker = asker
        var asked: ClipboardEntry?
        drawer.onAsk = { item, _ in asked = item }
        check(drawer.handleDrawerKey(askKey) && !drawer.isVisible && asked === store.entries[0], "drawer hands off the selected copy and closes")
    }
}

private final class WindowTestPanel: NSPanel {
    private var fixtureVisible = false
    override var isVisible: Bool { fixtureVisible }
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override func orderFrontRegardless() { fixtureVisible = true }
    override func makeKeyAndOrderFront(_ sender: Any?) { fixtureVisible = true }
    override func orderOut(_ sender: Any?) { fixtureVisible = false }
    override func makeKey() {}
    override func resignKey() {}
}

private final class DrawerTestPanel: NSPanel {
    private var fixtureVisible = false
    override var isVisible: Bool { fixtureVisible }
    override var isKeyWindow: Bool { true }
    override func orderFrontRegardless() { fixtureVisible = true }
    override func orderOut(_ sender: Any?) { fixtureVisible = false }
    override func makeKey() {}
    override func resignKey() {}
}
