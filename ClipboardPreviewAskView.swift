import AppKit
import WebKit

final class ClipboardPreviewAskView: NSView, WKNavigationDelegate, WKUIDelegate {
    enum Stage: Equatable { case loading, asking, saving, written(ClipboardPreviewBriefRecord), failed(String) }
    private(set) var stage = Stage.loading { didSet { reflectStage() } }
    let entry: ClipboardEntry
    let asker: ClipboardPreviewAsker
    let editor: WKWebView
    private let page: URL?
    private let status = NSTextField(wrappingLabelWithString: "")
    private let copied = NSTextField(labelWithString: "")
    private static let submit = ClipboardKeyLabel(shown: "⌘⏎", spoken: "Command-Return")
    private lazy var writeButton = button("🤖", Self.submit, .primary, "Request new preview type", #selector(write))
    private lazy var attachButton = button("Attach…", .init(shown: "⌥⌘A", spoken: "Option-Command-A"), .plain, "Attach files", #selector(attach))
    private lazy var openButton = button("Open in Obsidian", Self.submit, .primary, "Open the brief in Obsidian", #selector(open))
    private lazy var copyButton = button("Copy prompt", .init(shown: "⌥⌘C", spoken: "Option-Command-C"), .plain, "Copy the brief as text", #selector(copyPrompt))
    private var buttons: [ClipboardButton] { [writeButton, attachButton, openButton, copyButton] }
    var shownButtons: [String] { buttons.filter { !$0.isHidden }.map(\.name) }
    override var isFlipped: Bool { true }

    init(entry: ClipboardEntry, asker: ClipboardPreviewAsker, page: URL?) {
        self.page = page
        self.entry = entry
        self.asker = asker
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        editor = WKWebView(frame: .zero, configuration: configuration)
        super.init(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        status.font = .systemFont(ofSize: 13)
        status.isSelectable = true
        status.lineBreakMode = .byWordWrapping
        copied.textColor = .secondaryLabelColor
        [editor, status, copied].forEach(addSubview)
        buttons.forEach(addSubview)
        editor.navigationDelegate = self
        editor.uiDelegate = self
        editor.underPageBackgroundColor = .windowBackgroundColor
        reflectStage()
        guard let page else { status.stringValue = "The editor is missing. Rebuild the maintainer copy."; return }
        editor.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }
    required init?(coder: NSCoder) { fatalError() }

    private func button(_ title: String, _ key: ClipboardKeyLabel, _ variant: ClipboardButton.Variant,
                        _ help: String, _ action: Selector) -> ClipboardButton {
        let button = ClipboardButton(title, shortcut: key, variant: variant, target: self, action: action)
        button.toolTip = help
        button.spokenLabel = "\(help) (\(key.spoken))"
        return button
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        editor.evaluateJavaScript("Boolean(window.ask)") { [weak self] value, _ in
            guard let self else { return }
            guard value as? Bool == true else { self.status.stringValue = "The editor failed to load."; return }
            self.stage = .asking
            if self.window?.isKeyWindow == true { self.focus() }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url == page && action.targetFrame?.isMainFrame == true ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        guard let window else { completionHandler(nil); return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.beginSheetModal(for: window) { result in completionHandler(result == .OK ? panel.urls : nil) }
    }

    var editable: Bool {
        switch stage { case .asking, .failed: return true; default: return false }
    }

    func focus() {
        guard editable else { return }
        window?.makeFirstResponder(editor)
        editor.evaluateJavaScript("ask.focus()")
    }

    @objc func attach() { if editable { editor.evaluateJavaScript("ask.pick()") } }
    @objc func write() {
        guard editable else { return }
        stage = .saving
        editor.callAsyncJavaScript("return await ask.request()", arguments: [:], in: nil, in: .page) { [weak self] response in
            guard let self, self.stage == .saving else { return }
            do {
                let value = try response.get()
                if let message = value as? String { self.stage = .failed(message); return }
                let draft = try PreviewDraft.decode(value)
                switch self.asker.write(self.entry, note: draft.text, attachments: draft.files) {
                case .written(let record): self.stage = .written(record)
                case .failed(let sentence): self.stage = .failed(sentence)
                }
            } catch {
                self.stage = .failed("Couldn’t read the prompt or an attachment. Check your files and retry.")
            }
        }
    }
    @objc func open() {
        if case .written(let record) = stage { asker.openInObsidian(record) }
    }
    @objc func copyPrompt() {
        guard case .written(let record) = stage else { return }
        copied.stringValue = asker.copyPrompt(record) ? "Prompt copied. Paste it into a chat." : "The prompt could not be copied."
    }

    private func reflectStage() {
        let written: Bool = { if case .written = stage { return true }; return false }()
        editor.isHidden = written
        status.toolTip = nil
        writeButton.isHidden = written
        attachButton.isHidden = written
        writeButton.isEnabled = editable
        attachButton.isEnabled = editable
        openButton.isHidden = !written
        copyButton.isHidden = !written
        copied.isHidden = !written
        status.textColor = .secondaryLabelColor
        switch stage {
        case .loading: status.stringValue = "Opening the editor…"
        case .asking: status.stringValue = "The brief saves your prompt, files and the item’s formats and sizes. Add the original only if you want to share it."
        case .saving: status.stringValue = "Saving your request…"
        case .failed(let message):
            status.stringValue = message
            status.toolTip = message
            status.textColor = .systemRed
            editor.evaluateJavaScript("document.body.inert = false; ask.focus()")
        case .written(let record): status.stringValue = record.sentence; status.textColor = .labelColor
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let inset: CGFloat = 18, width = bounds.width - inset * 2
        let row = ClipboardDesign.Height.control
        let bottom = bounds.height - row - inset
        let header = max(48, ceil(status.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 1000)).height ?? 0) + 8)
        status.frame = NSRect(x: inset, y: 0, width: width, height: header)
        editor.frame = NSRect(x: inset, y: header, width: width, height: max(0, bottom - header - 10))
        copied.frame = NSRect(x: inset, y: header + 6, width: width, height: 24)
        for button in buttons where !button.isHidden {
            let w = ceil(button.intrinsicContentSize.width)
            button.frame = NSRect(x: button.variant == .primary ? bounds.width - inset - w : inset, y: bottom, width: w, height: row)
        }
    }
}

private struct PreviewDraft: Decodable {
    let text: String
    let files: [PreviewAttachment]
    static func decode(_ value: Any?) throws -> Self {
        let data = try JSONSerialization.data(withJSONObject: value ?? [:])
        return try JSONDecoder().decode(Self.self, from: data)
    }
}
