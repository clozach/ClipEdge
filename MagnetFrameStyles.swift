import AppKit

// Spec: ../../magnet-frame-editor/src/frame-styles.mjs and frame-kit.mjs; checks: tests/MagnetFrameTests.swift.
struct MagnetFrameOverrides: Equatable {
    var outset: CGFloat?
    var reach: CGFloat?
    var corners: [MagnetSlot: Bool] = [:]
    var sides: [MagnetSlot: Bool] = [:]
    var order: [MagnetSlot]?

    var names: [String] {
        (outset == nil ? [] : ["outset"]) + (reach == nil ? [] : ["reach"])
            + MagnetSlot.corners.filter { corners[$0] != nil }.map(\.rawValue)
            + MagnetSlot.edges.filter { sides[$0] != nil }.map(\.rawValue)
            + (order == nil ? [] : ["order"])
    }
    var isEmpty: Bool { names.isEmpty }
}

struct MagnetFrameStyles: Equatable {
    var types: [String: MagnetFrame] = [:]
    var overrides: [String: MagnetFrameOverrides] = [:]
}

struct MagnetFrameInstance: Equatable {
    let id: String
    let type: String
}

enum MagnetFrameStyling {
    static func diffFrame(_ base: MagnetFrame, _ frame: MagnetFrame) -> MagnetFrameOverrides {
        var ov = MagnetFrameOverrides()
        if frame.outset != base.outset { ov.outset = frame.outset }
        if frame.reach != base.reach { ov.reach = frame.reach }
        for c in MagnetSlot.corners where frame.enabled(c) != base.enabled(c) { ov.corners[c] = frame.enabled(c) }
        for e in MagnetSlot.edges where frame.enabled(e) != base.enabled(e) { ov.sides[e] = frame.enabled(e) }
        if frame.order != base.order { ov.order = frame.order }
        return ov
    }

    static func applyOverrides(_ base: MagnetFrame, _ ov: MagnetFrameOverrides?) -> MagnetFrame {
        guard let ov else { return base }
        var frame = base
        frame.outset = ov.outset ?? base.outset
        frame.reach = ov.reach ?? base.reach
        frame.corners.merge(ov.corners) { $1 }
        frame.sides.merge(ov.sides) { $1 }
        frame.order = ov.order ?? base.order
        return frame
    }

    static func typeFrame(_ styles: MagnetFrameStyles, _ type: String, builtIn: MagnetFrame = MagnetFrames.defaultFrame()) -> MagnetFrame {
        styles.types[type] ?? builtIn
    }

    static func effectiveFrame(_ styles: MagnetFrameStyles, _ instance: MagnetFrameInstance, builtIn: MagnetFrame = MagnetFrames.defaultFrame()) -> MagnetFrame {
        applyOverrides(typeFrame(styles, instance.type, builtIn: builtIn), styles.overrides[instance.id])
    }

    static func setInstanceFrame(_ styles: MagnetFrameStyles, _ instance: MagnetFrameInstance, _ frame: MagnetFrame,
                                 builtIn: MagnetFrame = MagnetFrames.defaultFrame()) -> MagnetFrameStyles {
        var next = styles
        let ov = diffFrame(typeFrame(styles, instance.type, builtIn: builtIn), frame)
        next.overrides[instance.id] = ov.isEmpty ? nil : ov
        return next
    }

    static func resetInstance(_ styles: MagnetFrameStyles, _ instance: MagnetFrameInstance) -> MagnetFrameStyles {
        var next = styles
        next.overrides[instance.id] = nil
        return next
    }

    static func redefineType(_ styles: MagnetFrameStyles, _ instance: MagnetFrameInstance, _ instances: [MagnetFrameInstance],
                             builtIn: MagnetFrame = MagnetFrames.defaultFrame()) -> MagnetFrameStyles {
        let base = effectiveFrame(styles, instance, builtIn: builtIn)
        let sameType = Set(instances.filter { $0.type == instance.type }.map(\.id))
        var overrides: [String: MagnetFrameOverrides] = [:]
        for (id, ov) in styles.overrides where id != instance.id {
            let kept = sameType.contains(id) ? diffFrame(base, applyOverrides(base, ov)) : ov
            if !kept.isEmpty { overrides[id] = kept }
        }
        var types = styles.types
        types[instance.type] = base
        return MagnetFrameStyles(types: types, overrides: overrides)
    }

    static func withFrame(_ styles: MagnetFrameStyles, _ frame: MagnetFrame, _ instance: MagnetFrameInstance,
                          builtIn: MagnetFrame = MagnetFrames.defaultFrame()) -> MagnetFrameStyles {
        guard styles.types[instance.type] != nil else {
            var next = styles
            next.types[instance.type] = frame
            next.overrides[instance.id] = nil
            return next
        }
        return setInstanceFrame(styles, instance, frame, builtIn: builtIn)
    }

    static func withoutFrame(_ styles: MagnetFrameStyles, _ instance: MagnetFrameInstance) -> MagnetFrameStyles {
        var next = styles
        next.types[instance.type] = nil
        next.overrides[instance.id] = nil
        return next
    }

    static func swapSlots(_ frame: MagnetFrame, _ a: MagnetSlot, _ b: MagnetSlot) -> MagnetFrame {
        guard let i = frame.order.firstIndex(of: a), let j = frame.order.firstIndex(of: b), i != j else { return frame }
        var next = frame
        next.order.swapAt(i, j)
        return next
    }

    static func nudgeSlot(_ frame: MagnetFrame, _ id: MagnetSlot, by delta: Int) -> MagnetFrame {
        let ranked = frame.ranked
        guard let i = ranked.firstIndex(of: id), ranked.indices.contains(i + delta) else { return frame }
        return swapSlots(frame, id, ranked[i + delta])
    }

    enum Preset: Int, CaseIterable {
        case all = 1, cornerOnly, leftRight, noCorners
        var label: String { ["All slots", "Corner only", "Left + right", "No corners"][rawValue - 1] }

        func apply(_ frame: MagnetFrame) -> MagnetFrame {
            var next = frame
            switch self {
            case .all:
                next = MagnetFrames.defaultFrame()
                (next.outset, next.reach, next.order) = (frame.outset, frame.reach, frame.order)
            case .cornerOnly:
                next.corners = Dictionary(uniqueKeysWithValues: MagnetSlot.corners.map { ($0, $0 == .br) })
                next.sides = Dictionary(uniqueKeysWithValues: MagnetSlot.edges.map { ($0, false) })
            case .leftRight:
                next.corners = Dictionary(uniqueKeysWithValues: MagnetSlot.corners.map { ($0, false) })
                next.sides = Dictionary(uniqueKeysWithValues: MagnetSlot.edges.map { ($0, $0.anchor?.side == .left || $0.anchor?.side == .right) })
            case .noCorners:
                next.corners = Dictionary(uniqueKeysWithValues: MagnetSlot.corners.map { ($0, false) })
            }
            return next
        }
    }
}
