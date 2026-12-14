import Foundation

struct ClipboardTunerSpec: Equatable {
    let label: String
    let accessibilityLabel: String
    let unit: String
    let minimum: Double
    let maximum: Double
    let step: Double
    let defaultValue: Double
    let symbol: String
    let glyph: String

    static func duration(_ label: String, spoken: String? = nil, standard: Double) -> ClipboardTunerSpec {
        ClipboardTunerSpec(label: label, accessibilityLabel: "\(spoken ?? label) in milliseconds", unit: "ms", minimum: 0, maximum: 1500,
                           step: 10, defaultValue: standard, symbol: "clock", glyph: "◷")
    }

    static func seconds(_ label: String, maximum: Double, standard: Double) -> ClipboardTunerSpec {
        ClipboardTunerSpec(label: label, accessibilityLabel: "\(label) in seconds", unit: "s", minimum: 0, maximum: maximum,
                           step: 0.05, defaultValue: standard, symbol: "clock", glyph: "◷")
    }

    static func percent(_ label: String, spoken: String? = nil, range: ClosedRange<Double>, symbol: String, glyph: String) -> ClipboardTunerSpec {
        ClipboardTunerSpec(label: label, accessibilityLabel: "\(spoken ?? label) in percent", unit: "%", minimum: range.lowerBound,
                           maximum: range.upperBound, step: 5, defaultValue: 100, symbol: symbol, glyph: glyph)
    }

    var decimals: Int { max(0, Int(ceil(-log10(step) - 1e-9))) }

    func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return defaultValue }
        let scale = pow(10, Double(decimals))
        return min(maximum, max(minimum, (value * scale).rounded() / scale))
    }

    func text(_ value: Double) -> String {
        var number = String(format: "%.\(decimals)f", value)
        if decimals > 0, number.contains(".") {
            while number.hasSuffix("0") { number.removeLast() }
            if number.hasSuffix(".") { number.removeLast() }
        }
        return number + unit
    }

    func parsed(_ typed: String) -> Double? {
        var cleaned = ""
        var pointed = false
        for character in typed {
            if character.isASCII, character.isNumber { cleaned.append(character) }
            else if character == "." || (character == "," && decimals > 0) { if pointed { break }; pointed = true; cleaned.append(".") }
            else if character == "-", cleaned.isEmpty { cleaned.append(character) }
        }
        return Double(cleaned).map(clamped)
    }

    func nudged(_ value: Double, by presses: Int, large: Bool) -> Double {
        clamped(value + Double(presses) * step * (large ? 10 : 1))
    }

    func scrubbed(from start: Double, points: CGFloat) -> Double {
        clamped(start + Double(points) * step)
    }
}

struct ClipboardTunerHistory: Equatable {
    private(set) var current: Double
    private(set) var past: [Double] = []
    private(set) var undone: [Double] = []
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !undone.isEmpty }

    init(current: Double) { self.current = current }

    mutating func submit(_ value: Double) {
        guard value != current else { return }
        past.append(current)
        current = value
        undone = []
    }

    mutating func load(_ value: Double) { current = value }

    mutating func amend(_ value: Double) {
        guard value != current else { return }
        current = value
        undone = []
        if past.last == value { past.removeLast() }
    }

    mutating func undo() -> Bool {
        guard let previous = past.popLast() else { return false }
        undone.append(current)
        current = previous
        return true
    }

    mutating func redo() -> Bool {
        guard let next = undone.popLast() else { return false }
        past.append(current)
        current = next
        return true
    }
}
