import AppKit

enum ClipboardMarking: Equatable {
    case off
    case on(marked: [UUID], anchor: UUID?)

    enum Step {
        case newer, older
        var offset: Int { self == .newer ? -1 : 1 }
    }

    var isOn: Bool { self != .off }
    var marked: [UUID] {
        if case .on(let marked, _) = self { return marked }
        return []
    }
    var anchor: UUID? {
        if case .on(_, let anchor) = self { return anchor }
        return nil
    }
    func isMarked(_ id: UUID) -> Bool { marked.contains(id) }
    func markedEntries(_ shown: [ClipboardEntry]) -> [ClipboardEntry] {
        let marks = Set(marked)
        return shown.filter { marks.contains($0.id) }
    }

    var switched: ClipboardMarking { isOn ? .off : .on(marked: [], anchor: nil) }

    func toggling(_ id: UUID, shown: [UUID]) -> ClipboardMarking {
        guard shown.contains(id) else { return pruned(to: shown) }
        var marks = Set(marked)
        if marks.remove(id) == nil { marks.insert(id) }
        return Self.on(marks, anchor: id, shown: shown)
    }

    func markingRange(to id: UUID, shown: [UUID]) -> ClipboardMarking {
        guard let end = shown.firstIndex(of: id) else { return pruned(to: shown) }
        let start = anchor.flatMap { shown.firstIndex(of: $0) } ?? end
        let range = shown[min(start, end)...max(start, end)]
        return Self.on(Set(marked).union(range), anchor: id, shown: shown)
    }

    func extending(from chosen: UUID, _ step: Step, shown: [UUID]) -> (marking: ClipboardMarking, chosen: UUID) {
        guard let index = shown.firstIndex(of: chosen) else { return (pruned(to: shown), chosen) }
        let next = shown[min(max(index + step.offset, 0), shown.count - 1)]
        return (Self.on(Set(marked).union([chosen, next]), anchor: next, shown: shown), next)
    }

    func togglingAll(shown: [UUID]) -> ClipboardMarking {
        let everything = !shown.isEmpty && Set(shown).isSubset(of: Set(marked))
        return Self.on(everything ? [] : Set(shown), anchor: anchor, shown: shown)
    }

    func pruned(to shown: [UUID]) -> ClipboardMarking {
        guard isOn else { return .off }
        return Self.on(Set(marked), anchor: anchor, shown: shown)
    }

    private static func on(_ marks: Set<UUID>, anchor: UUID?, shown: [UUID]) -> ClipboardMarking {
        .on(marked: shown.filter(marks.contains), anchor: anchor.flatMap { shown.contains($0) ? $0 : nil })
    }
}

enum ClipboardMarkClick: Equatable {
    case toggle, range

    init?(_ modifiers: NSEvent.ModifierFlags) {
        let chord = modifiers.intersection([.command, .control, .option, .shift])
        if chord == .command { self = .toggle }
        else if chord == .shift { self = .range }
        else { return nil }
    }
}
