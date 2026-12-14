import AppKit

extension ClipboardCanvas {
    func bindPins(to store: ClipboardStore) {
        onTogglePin = { [weak store] entry in
            guard let store else { return }
            if !store.setPinned(!entry.isPinned, for: entry) { NSSound.beep() }
        }
        onToggleUrgency = { [weak store] entry in
            guard let store, entry.isPinned else { return }
            if !store.setUrgent(!entry.isUrgent, for: entry) { NSSound.beep() }
        }
        onMoveUrgent = { [weak store] moving, relativeTo, after in
            guard let store, let entry = store.entries.first(where: { $0.id == moving }),
                  let target = store.entries.first(where: { $0.id == relativeTo }) else { return }
            if !store.moveUrgent(entry, relativeTo: target, after: after) { NSSound.beep() }
        }
    }
}
