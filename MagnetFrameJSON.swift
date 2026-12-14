import AppKit

// Spec: ../../magnet-frame-editor/src/frame-model.mjs and frame-styles.mjs (parse*); checks: tests/MagnetFrameTests.swift.
extension MagnetFrames {
    static func parseOrder(_ raw: Any?) -> [MagnetSlot] {
        var given: [MagnetSlot] = []
        for id in (raw as? [Any] ?? []).compactMap({ ($0 as? String).flatMap(MagnetSlot.init(rawValue:)) }) where !given.contains(id) { given.append(id) }
        return given + MagnetSlot.defaultOrder.filter { !given.contains($0) }
    }

    static func parseFrame(_ raw: Any?) -> MagnetFrame {
        var frame = defaultFrame()
        guard let raw = raw as? [String: Any] else { return frame }
        frame.outset = finite(raw["outset"]) ?? frame.outset
        frame.reach = finite(raw["reach"]) ?? frame.reach
        frame.corners = flags(MagnetSlot.corners, raw["corners"])
        frame.sides = flags(MagnetSlot.edges, raw["sides"])
        frame.order = parseOrder(raw["order"])
        return frame
    }

    static func finite(_ value: Any?) -> CGFloat? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite else { return nil }
        return CGFloat(number.doubleValue)
    }

    static func flags(_ keys: [MagnetSlot], _ raw: Any?) -> [MagnetSlot: Bool] {
        let given = raw as? [String: Any] ?? [:]
        return Dictionary(uniqueKeysWithValues: keys.map { key in (key, boolean(given[key.rawValue]) ?? true) })
    }

    static func boolean(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    static func encode(_ frame: MagnetFrame) -> [String: Any] {
        ["outset": Double(frame.outset), "reach": Double(frame.reach),
         "corners": Dictionary(uniqueKeysWithValues: MagnetSlot.corners.map { ($0.rawValue, frame.enabled($0)) }),
         "sides": Dictionary(uniqueKeysWithValues: MagnetSlot.edges.map { ($0.rawValue, frame.enabled($0)) }),
         "order": frame.order.map(\.rawValue)]
    }
}

extension MagnetFrameStyling {
    static func parseStyles(_ raw: Any?) -> MagnetFrameStyles {
        guard let raw = raw as? [String: Any] else { return MagnetFrameStyles() }
        var styles = MagnetFrameStyles()
        for (type, frame) in raw["types"] as? [String: Any] ?? [:] { styles.types[type] = MagnetFrames.parseFrame(frame) }
        for (id, ov) in raw["overrides"] as? [String: Any] ?? [:] {
            let clean = parseOverrides(ov)
            if !clean.isEmpty { styles.overrides[id] = clean }
        }
        return styles
    }

    static func parseOverrides(_ raw: Any?) -> MagnetFrameOverrides {
        let raw = raw as? [String: Any] ?? [:]
        var ov = MagnetFrameOverrides(outset: MagnetFrames.finite(raw["outset"]), reach: MagnetFrames.finite(raw["reach"]))
        let corners = raw["corners"] as? [String: Any] ?? [:], sides = raw["sides"] as? [String: Any] ?? [:]
        for c in MagnetSlot.corners { ov.corners[c] = MagnetFrames.boolean(corners[c.rawValue]) }
        for e in MagnetSlot.edges { ov.sides[e] = MagnetFrames.boolean(sides[e.rawValue]) }
        if raw["order"] is [Any] { ov.order = MagnetFrames.parseOrder(raw["order"]) }
        return ov
    }

    static func encode(_ styles: MagnetFrameStyles) -> [String: Any] {
        ["types": styles.types.mapValues(MagnetFrames.encode), "overrides": styles.overrides.mapValues(encode)]
    }

    static func encode(_ ov: MagnetFrameOverrides) -> [String: Any] {
        var out: [String: Any] = [:]
        if let outset = ov.outset { out["outset"] = Double(outset) }
        if let reach = ov.reach { out["reach"] = Double(reach) }
        if !ov.corners.isEmpty { out["corners"] = Dictionary(uniqueKeysWithValues: ov.corners.map { ($0.rawValue, $1) }) }
        if !ov.sides.isEmpty { out["sides"] = Dictionary(uniqueKeysWithValues: ov.sides.map { ($0.rawValue, $1) }) }
        if let order = ov.order { out["order"] = order.map(\.rawValue) }
        return out
    }
}
