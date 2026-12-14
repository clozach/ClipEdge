import AppKit

// Spec: design-system.md § Shortcut tips; checks: tests/MagnetFrameTests.swift, tests/ShortcutTipTests.swift.
enum ClipboardTipKind: String, CaseIterable {
    case button, tile, field, tabs

    var name: String { ["Buttons", "Tile pins", "Search fields", "Tab bars"][Self.allCases.firstIndex(of: self)!] }

    var builtInOrder: [MagnetSlot] {
        self == .tabs ? [.topCenter, .bottomCenter] : [.topRight, .bottomRight, .rightMiddle, .leftMiddle]
    }

    var builtIn: MagnetFrame {
        var frame = MagnetFrame()
        frame.corners = Dictionary(uniqueKeysWithValues: MagnetSlot.corners.map { ($0, false) })
        frame.sides = Dictionary(uniqueKeysWithValues: MagnetSlot.edges.map { ($0, builtInOrder.contains($0)) })
        frame.order = MagnetFrames.parseOrder(builtInOrder.map(\.rawValue))
        return frame
    }

    var insideFollows: MagnetSlot? { self == .field ? .bottomRight : nil }
}

struct ClipboardTipInstance: Equatable {
    let kind: ClipboardTipKind
    let key: String

    var id: String { "\(kind.rawValue):\(key)" }
    var styled: MagnetFrameInstance { MagnetFrameInstance(id: id, type: kind.rawValue) }

    static func styled(id: String) -> MagnetFrameInstance {
        MagnetFrameInstance(id: id, type: String(id.prefix { $0 != ":" }))
    }
}

final class ClipboardTipFrameStore {
    static let defaultsKey = "ClipEdgeMagnetFrames"
    private let defaults: UserDefaults?
    private(set) var styles: MagnetFrameStyles

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        let data = defaults?.data(forKey: Self.defaultsKey)
        styles = MagnetFrameStyling.parseStyles(data.flatMap { try? JSONSerialization.jsonObject(with: $0) })
    }

    func frame(for instance: ClipboardTipInstance) -> MagnetFrame {
        MagnetFrameStyling.effectiveFrame(styles, instance.styled, builtIn: instance.kind.builtIn)
    }

    func save(_ next: MagnetFrameStyles) {
        styles = next
        guard let defaults else { return }
        if next == MagnetFrameStyles() { return defaults.removeObject(forKey: Self.defaultsKey) }
        if let data = try? JSONSerialization.data(withJSONObject: MagnetFrameStyling.encode(next), options: [.sortedKeys]) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}

enum ClipboardTipFrames {
    static var store = ClipboardTipFrameStore(defaults: nil)

    static func candidates(size: NSSize, control: NSRect, inside: NSRect?, gap: CGFloat,
                           frame: MagnetFrame, insideFollows: MagnetSlot?) -> [(frame: NSRect, placement: ClipboardTipPlacement)] {
        let rect = MagnetFrames.frameRect(control, outset: frame.outset), clear = MagnetFrames.keepClear(control, frame)
        var list: [(frame: NSRect, placement: ClipboardTipPlacement)] = []
        for id in frame.order {
            if frame.enabled(id) {
                let slot = MagnetFrames.Slot(id: id, box: MagnetFrames.slotBox(rect, frame, id, size: size, gap: gap))
                if !MagnetFrames.covers(slot, clear) { list.append((slot.box, .slot(id))) }
            }
            if id == insideFollows, let inside {
                list.append((NSRect(x: inside.maxX - size.width, y: inside.midY - size.height / 2, width: size.width, height: size.height), .inside))
            }
        }
        return list
    }

    static func rowCandidates(sizes: [NSSize], controls: [NSRect], gap: CGFloat, frame: MagnetFrame) -> [(frames: [NSRect], placement: ClipboardTipPlacement)] {
        guard let top = controls.map(\.maxY).max(), let bottom = controls.map(\.minY).min() else { return [] }
        let spans = controls.map { NSRect(x: $0.minX, y: bottom, width: $0.width, height: top - bottom) }
        return frame.ranked.compactMap { id in
            let slots = zip(sizes, spans).map { size, span in
                (MagnetFrames.Slot(id: id, box: MagnetFrames.slotBox(MagnetFrames.frameRect(span, outset: frame.outset), frame, id, size: size, gap: gap)), span)
            }
            guard !slots.contains(where: { MagnetFrames.covers($0.0, MagnetFrames.keepClear($0.1, frame)) }) else { return nil }
            return (slots.map(\.0.box), .slot(id))
        }
    }
}
