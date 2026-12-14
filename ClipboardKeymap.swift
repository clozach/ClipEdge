import AppKit

enum ClipboardBrowserAction: Hashable {
    case newer, older, previousRow, nextRow
    case primary
    case plainPaste, pickUp, sendTo, open, delete
    case find, pinsOnly, togglePin, toggleUrgency
    case tab(ClipboardBrowserTab)
    case ask
    case quickLook, settings, escape
    case ignore
    case selecting, markAll, extendNewer, extendOlder
    case flip
    case copyFlavor(Int)
    case selectRawText, pageUp, pageDown

    func step(columns: Int) -> Int? {
        switch self {
        case .newer: return -1
        case .older: return 1
        case .previousRow: return -columns
        case .nextRow: return columns
        default: return nil
        }
    }
    var waitsForNextPress: Bool { [.quickLook, .settings, .selecting, .markAll, .flip, .selectRawText, .delete, .pinsOnly, .togglePin, .toggleUrgency].contains(self) }
}

enum ClipboardKeyReach {
    case anywhere
    case outsideText
    case cards
    case withoutSearchText
}

struct ClipboardKeyBinding {
    let chord: ClipboardChord
    let action: ClipboardBrowserAction
    let reach: ClipboardKeyReach
    let label: ClipboardKeyLabel?

    init(_ key: ClipboardChord.Key, _ modifiers: ClipboardChord.Modifiers, _ action: ClipboardBrowserAction,
         _ reach: ClipboardKeyReach, _ shown: String? = nil, spoken: String? = nil) {
        chord = ClipboardChord(key: key, modifiers: modifiers)
        self.action = action
        self.reach = reach
        label = shown.map { ClipboardKeyLabel(shown: $0, spoken: spoken ?? $0) }
    }
}

struct ClipboardKeymap {
    let bindings: [ClipboardKeyBinding]

    func action(for event: NSEvent, reaching reach: Set<ClipboardKeyReach> = [.anywhere, .outsideText, .cards, .withoutSearchText]) -> ClipboardBrowserAction? {
        let matching = bindings.filter { reach.contains($0.reach) && $0.chord.matches(event) }
        let exact = matching.first { if case .exactly = $0.chord.modifiers { return true }; return false }
        return (exact ?? matching.first)?.action
    }

    func label(_ action: ClipboardBrowserAction) -> String? {
        joined(bindings.filter { $0.action == action }.compactMap { $0.label?.shown })
    }
    func spoken(_ action: ClipboardBrowserAction) -> String? {
        joined(bindings.filter { $0.action == action }.compactMap { $0.label?.spoken })
    }
    func keyed(_ name: String, _ action: ClipboardBrowserAction) -> ClipboardKeyedTitle {
        ClipboardKeyedTitle(name: name, key: key(action))
    }
    func key(_ action: ClipboardBrowserAction) -> ClipboardKeyLabel? {
        label(action).map { ClipboardKeyLabel(shown: $0, spoken: spoken(action) ?? $0) }
    }
    func titled(_ name: String, _ action: ClipboardBrowserAction) -> String { keyed(name, action).plain }
    func help(_ name: String, _ action: ClipboardBrowserAction) -> String {
        label(action).map { "\(name) ← \($0)" } ?? name
    }
    var tabRange: String? {
        guard let first = ClipboardBrowserTab.allCases.first.flatMap({ label(.tab($0)) }),
              let last = ClipboardBrowserTab.allCases.last.flatMap({ label(.tab($0)) }) else { return nil }
        return "\(first)–\(last)"
    }
    private func joined(_ keys: [String]) -> String? { keys.isEmpty ? nil : keys.joined(separator: " or ") }
}

extension ClipboardKeymap {
    private static let pinShortcuts: [ClipboardKeyBinding] = [
        .init(.letter("p", position: 35), .exactly([.command]), .pinsOnly, .anywhere, "⌘P", spoken: "Command-P"),
        .init(.letter("p", position: 35), .exactly([.option, .command]), .togglePin, .anywhere, "⌥⌘P", spoken: "Option-Command-P"),
        .init(.letter("p", position: 35), .exactly([.control, .command]), .toggleUrgency, .anywhere, "⌃⌘P", spoken: "Control-Command-P")
    ]

    static let drawer = ClipboardKeymap(bindings: pinShortcuts + [
        .init(.code(53), .exactly([]), .escape, .anywhere, "Esc", spoken: "Escape"),
        .init(.code(53), .any, .escape, .cards),
        .init(.letter("a", position: 0), .exactly([.option, .command]), .ask, .anywhere, "⌥⌘A", spoken: "Option-Command-A"),
        .init(.code(49), .exactly([]), .quickLook, .outsideText, "Space"),
        .init(.code(123), .exactly([]), .newer, .outsideText), .init(.code(124), .exactly([]), .older, .outsideText),
        .init(.code(126), .exactly([]), .previousRow, .outsideText), .init(.code(125), .exactly([]), .nextRow, .outsideText),
        .init(.code(123), .any, .newer, .cards), .init(.code(124), .any, .older, .cards),
        .init(.code(126), .any, .previousRow, .cards), .init(.code(125), .any, .nextRow, .cards),
        .init(.code(36), .any, .primary, .cards, "Return"),
        .init(.code(76), .any, .primary, .cards),
        .init(.code(48), .exactly([]), .sendTo, .cards, "Tab"),
        .init(.code(51), .exactly([]), .delete, .cards, "⌫", spoken: "Delete"),
        .init(.code(117), .exactly([]), .delete, .cards),
        .init(.code(51), .exactly([.command]), .delete, .cards, "⌘⌫", spoken: "Command-Delete"),
        .init(.letter("o", position: 31), .exactly([.command]), .open, .cards, "⌘O", spoken: "Command-O"),
        .init(.letter("c", position: 8), .exactly([.command]), .pickUp, .cards, "⌘C", spoken: "Command-C"),
        .init(.character("/"), .exactly([]), .find, .cards, "/", spoken: "slash"),
        .init(.character("/"), .exactly([.shift]), .find, .cards),
        .init(.letter("f", position: 3), .exactly([.command]), .find, .cards),
        .init(.letter("s", position: 1), .exactly([]), .selecting, .cards, "S"),
        .init(.letter("a", position: 0), .exactly([]), .markAll, .cards, "A"),
        .init(.code(126), .exactly([.shift]), .extendNewer, .cards, "⇧↑", spoken: "Shift-Up Arrow"),
        .init(.code(125), .exactly([.shift]), .extendOlder, .cards, "⇧↓", spoken: "Shift-Down Arrow"),
        .init(.code(123), .exactly([.shift]), .extendNewer, .cards), .init(.code(124), .exactly([.shift]), .extendOlder, .cards),
        .init(.letter("i", position: 34), .exactly([]), .flip, .cards, "I"),
        .init(.letter("i", position: 34), .exactly([.command]), .flip, .cards),
        .init(.letter("t", position: 17), .exactly([]), .selectRawText, .cards, "T"),
        .init(.letter("t", position: 17), .exactly([.command]), .selectRawText, .cards)
    ] + rawPages(.outsideText) + flavorCopies(.outsideText) + tabs(.exactly([]), .cards, shown: { $0 }, spoken: { $0 }) + [
        .init(.character(","), .exactly([]), .settings, .cards, ",", spoken: "comma"),
        .init(.character(","), .exactly([.shift]), .settings, .cards)
    ])

    static let window = ClipboardKeymap(bindings: pinShortcuts + [
        .init(.code(123), .exactly([]), .newer, .withoutSearchText), .init(.code(124), .exactly([]), .older, .withoutSearchText),
        .init(.code(126), .exactly([]), .previousRow, .anywhere), .init(.code(125), .exactly([]), .nextRow, .anywhere),
        .init(.code(36), .exactly([]), .primary, .anywhere, "⏎", spoken: "Return"),
        .init(.code(76), .exactly([]), .primary, .anywhere),
        .init(.code(36), .exactly([.control, .command]), .plainPaste, .anywhere, "⌃⌘⏎", spoken: "Control-Command-Return"),
        .init(.code(76), .exactly([.control, .command]), .plainPaste, .anywhere),
        .init(.code(36), .any, .ignore, .anywhere), .init(.code(76), .any, .ignore, .anywhere),
        .init(.code(36), .exactly([.command]), .ignore, .anywhere), .init(.code(76), .exactly([.command]), .ignore, .anywhere),
        .init(.code(48), .exactly([]), .sendTo, .anywhere, "⇥", spoken: "Tab"),
        .init(.code(48), .exactly([.shift]), .ignore, .anywhere),
        .init(.code(53), .exactly([]), .escape, .anywhere, "esc", spoken: "Escape"),
        .init(.code(51), .exactly([.command]), .delete, .anywhere, "⌘⌫", spoken: "Command-Delete"),
        .init(.letter("a", position: 0), .exactly([.option, .command]), .ask, .anywhere, "⌥⌘A", spoken: "Option-Command-A")
    ] + tabs(.exactly([.command]), .anywhere, shown: { "⌘\($0)" }, spoken: { "Command-\($0)" }) + [
        .init(.letter("c", position: 8), .exactly([.command]), .pickUp, .anywhere, "⌘C", spoken: "Command-C"),
        .init(.letter("o", position: 31), .exactly([.command]), .open, .anywhere, "⌘O", spoken: "Command-O"),
        .init(.letter("f", position: 3), .exactly([.command]), .find, .anywhere, "⌘F", spoken: "Command-F"),
        .init(.letter("s", position: 1), .exactly([.command]), .selecting, .anywhere, "⌘S", spoken: "Command-S"),
        .init(.letter("a", position: 0), .exactly([.shift, .command]), .markAll, .anywhere, "⇧⌘A", spoken: "Shift-Command-A"),
        .init(.code(126), .exactly([.shift]), .extendNewer, .anywhere, "⇧↑", spoken: "Shift-Up Arrow"),
        .init(.code(125), .exactly([.shift]), .extendOlder, .anywhere, "⇧↓", spoken: "Shift-Down Arrow"),
        .init(.letter("i", position: 34), .exactly([.command]), .flip, .anywhere, "⌘I", spoken: "Command-I"),
        .init(.letter("t", position: 17), .exactly([.command]), .selectRawText, .anywhere, "⌘T", spoken: "Command-T")
    ] + rawPages(.anywhere) + flavorCopies(.anywhere))

    private static func rawPages(_ reach: ClipboardKeyReach) -> [ClipboardKeyBinding] {
        [ClipboardKeyBinding(.code(116), .exactly([]), .pageUp, reach, "⇞", spoken: "Page Up"),
         ClipboardKeyBinding(.code(121), .exactly([]), .pageDown, reach, "⇟", spoken: "Page Down")]
    }

    private static func flavorCopies(_ reach: ClipboardKeyReach) -> [ClipboardKeyBinding] {
        let row: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25], keypad: [UInt16] = [83, 84, 85, 86, 87, 88, 89, 91, 92]
        return (1...9).flatMap { number in [
            ClipboardKeyBinding(.code(row[number - 1]), .exactly([.option]), .copyFlavor(number), reach, "⌥\(number)", spoken: "Option-\(number)"),
            ClipboardKeyBinding(.code(keypad[number - 1]), .exactly([.option]), .copyFlavor(number), reach)
        ] }
    }

    private static func tabs(_ modifiers: ClipboardChord.Modifiers, _ reach: ClipboardKeyReach,
                             shown: (String) -> String, spoken: (String) -> String) -> [ClipboardKeyBinding] {
        ClipboardBrowserTab.allCases.flatMap { tab in [
            ClipboardKeyBinding(.code(tab.keyCodes.row), modifiers, .tab(tab), reach, shown(tab.numberKey), spoken: spoken(tab.numberKey)),
            ClipboardKeyBinding(.code(tab.keyCodes.keypad), modifiers, .tab(tab), reach)
        ] }
    }
}
