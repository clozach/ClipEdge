import AppKit

extension NSEvent.ModifierFlags {
    var chord: NSEvent.ModifierFlags { intersection([.command, .control, .option, .shift]) }
}

extension NSEvent {
    var chordModifiers: NSEvent.ModifierFlags { modifierFlags.chord }
}

struct ClipboardChord: Equatable {
    enum Key: Equatable {
        case code(UInt16)
        case character(String)
        case letter(String, position: UInt16)
    }
    enum Modifiers: Equatable {
        case exactly(NSEvent.ModifierFlags)
        case any
    }
    let key: Key
    let modifiers: Modifiers

    func matches(_ event: NSEvent) -> Bool {
        switch modifiers {
        case .exactly(let flags): guard event.chordModifiers == flags else { return false }
        case .any: guard !event.chordModifiers.contains(.command) else { return false }
        }
        let typed = event.charactersIgnoringModifiers?.lowercased()
        switch key {
        case .code(let code): return event.keyCode == code
        case .character(let character): return typed == character
        case .letter(let letter, let position):
            return typed == letter || (event.keyCode == position && typed?.unicodeScalars.contains { !$0.isASCII } == true)
        }
    }
}
