import AppKit

enum ClipboardBulkActions {
    static func text(_ marked: [ClipboardEntry]) -> String {
        marked.map(\.plainTextForPaste).joined(separator: "\n")
    }

    static func unavailable(_ action: ClipboardBrowserAction, _ marked: [ClipboardEntry]) -> String? {
        reason(action, marked) { marked.contains(where: \.hasPlainTextForPaste) }
    }

    static func reasons(_ actions: [ClipboardBrowserAction], _ marked: [ClipboardEntry]) -> [ClipboardBrowserAction: String] {
        var known: Bool?
        func hasText() -> Bool {
            if let known { return known }
            let found = marked.contains(where: \.hasPlainTextForPaste)
            known = found
            return found
        }
        var reasons: [ClipboardBrowserAction: String] = [:]
        for action in actions { reasons[action] = reason(action, marked, hasText: hasText) }
        return reasons
    }

    private static func reason(_ action: ClipboardBrowserAction, _ marked: [ClipboardEntry], hasText: () -> Bool) -> String? {
        guard !marked.isEmpty else { return "Nothing is selected." }
        switch action {
        case .pickUp, .plainPaste: return hasText() ? nil : "None of the selected items has text."
        default: return nil
        }
    }

    @discardableResult
    static func copy(_ marked: [ClipboardEntry], to store: ClipboardStore) -> Bool {
        store.copyText(text(marked))
    }

    static func open(_ marked: [ClipboardEntry], with open: (ClipboardEntry, @escaping (Error?) -> Void) -> Void,
                     failed: @escaping (Error) -> Void) {
        var waiting = marked.count
        var failures: [ClipboardOpenFailures.Failure] = []
        for entry in marked {
            open(entry) { error in
                if let error { failures.append(.init(title: entry.title, reason: error.localizedDescription)) }
                waiting -= 1
                if waiting == 0, !failures.isEmpty { failed(ClipboardOpenFailures(failures: failures, of: marked.count)) }
            }
        }
    }
}

struct ClipboardOpenFailures: LocalizedError {
    struct Failure: Equatable { let title: String; let reason: String }
    let failures: [Failure]
    let of: Int
    var errorDescription: String? {
        let lead = failures.count == 1 && of == 1 ? "The item could not be opened in Preview."
            : "\(failures.count) of the \(of) selected items could not be opened in Preview."
        return ([lead] + failures.map { "\($0.title): \($0.reason)" }).joined(separator: "\n\n")
    }
}
