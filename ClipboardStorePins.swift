import Foundation

extension ClipboardStore {
    @discardableResult
    func setPinned(_ pinned: Bool, for entry: ClipboardEntry) -> Bool {
        guard entries.contains(where: { $0 === entry }) else { return false }
        return applyPinChanges([(entry, pinned ? entry.pin ?? .regular : nil)])
    }

    @discardableResult
    func setUrgent(_ urgent: Bool, for entry: ClipboardEntry) -> Bool {
        guard entry.isPinned, entries.contains(where: { $0 === entry }) else { return false }
        guard urgent != entry.isUrgent else { return true }
        if !urgent { return applyPinChanges([(entry, .regular)]) }
        return saveUrgentOrder([entry] + orderedUrgentPins)
    }

    @discardableResult
    func moveUrgent(_ entry: ClipboardEntry, relativeTo target: ClipboardEntry, after: Bool) -> Bool {
        var ordered = orderedUrgentPins
        guard let from = ordered.firstIndex(where: { $0 === entry }),
              ordered.contains(where: { $0 === target }) else { return false }
        guard entry !== target else { return true }
        ordered.remove(at: from)
        guard let to = ordered.firstIndex(where: { $0 === target }) else { return false }
        ordered.insert(entry, at: after ? to + 1 : to)
        return saveUrgentOrder(ordered)
    }

    private var orderedUrgentPins: [ClipboardEntry] {
        ClipboardPin.sorted(entries.filter(\.isUrgent))
    }

    private func saveUrgentOrder(_ entries: [ClipboardEntry]) -> Bool {
        applyPinChanges(entries.enumerated().map { ($0.element, .urgent($0.offset)) })
    }
}
