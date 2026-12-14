import AppKit

enum ClipboardPickup {
    enum Result { case held, madeCurrent, unchanged }

    @discardableResult
    static func pick(_ entry: ClipboardEntry, from source: ClipboardMagnetSource, showsMagnet: Bool, store: ClipboardStore) -> Result {
        if showsMagnet { store.selectForPaste(entry, from: source); return .held }
        return store.makeCurrent(entry) ? .madeCurrent : .unchanged
    }
}

enum ClipboardErrorAlert {
    static func show(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "ClipEdge"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}

extension ClipboardDeletion {
    static func remove(_ entry: ClipboardEntry, from store: ClipboardStore, choosingIn cards: ClipboardCanvas, failed: (Error) -> Void) {
        remove([entry], from: store, choosingIn: cards, failed: failed)
    }

    static func remove(_ marked: [ClipboardEntry], from store: ClipboardStore, choosingIn cards: ClipboardCanvas, failed: (Error) -> Void) {
        guard !marked.isEmpty else { return }
        let ids = Set(marked.map(\.id))
        let index = cards.tiles.firstIndex { ids.contains($0.entry.id) } ?? 0
        let saved = store.remove(marked)
        let remaining = cards.tiles
        if !remaining.isEmpty { cards.choose(remaining[min(index, remaining.count - 1)].entry.id) }
        if !saved { failed(ClipEdgeError.cannotDelete) }
    }

    static func removeAll(from store: ClipboardStore, failed: (Error) -> Void) {
        store.clear()
        if !store.saveNow() { failed(ClipEdgeError.cannotDelete) }
    }
}

enum ClipEdgeError: LocalizedError {
    case cannotDelete
    var errorDescription: String? { "ClipEdge could not save the deletion. Keep the app open and try Save History Now again." }
}
