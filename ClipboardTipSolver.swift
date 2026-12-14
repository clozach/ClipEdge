import AppKit

// Spec: design-system.md § Shortcut tips; checks: tests/ShortcutTipTests.swift, tests/TipCoverageTests.swift.
enum ClipboardTipSolver {
    struct Request {
        var keys: [ClipboardKeyLabel]
        var controls: [NSRect]
        let inside: NSRect?
        let scale: CGFloat
        let owner: NSView
        let sharesRow: Bool
        var instance: ClipboardTipInstance
        var frame: MagnetFrame
    }
    struct Placed {
        let key: ClipboardKeyLabel
        let frame: NSRect
        let scale: CGFloat
        let placement: ClipboardTipPlacement
    }
    struct Option {
        let frames: [NSRect]
        let placement: ClipboardTipPlacement
    }

    static func requests(_ anchors: [(view: NSView, anchor: ClipboardTipAnchor)], in layer: NSView,
                         frames: ClipboardTipFrameStore = ClipboardTipFrames.store) -> [Request] {
        var requests: [Request] = []
        for (view, anchor) in anchors where anchor.rect.height > 0 {
            let control = layer.convert(anchor.rect, from: view)
            guard control.height > 0 else { continue }
            let sharesRow = (view as? ClipboardTipSource)?.tipsShareRow == true
            if sharesRow, let index = requests.firstIndex(where: { $0.owner === view }) {
                requests[index].keys.append(anchor.key)
                requests[index].controls.append(control)
            } else {
                let kind = (view as? ClipboardTipSource)?.tipKind ?? .button
                let instance = ClipboardTipInstance(kind: kind, key: sharesRow ? "row" : anchor.key.shown)
                let scale = control.height / anchor.rect.height
                requests.append(Request(keys: [anchor.key], controls: [control], inside: anchor.inside.map { layer.convert($0, from: view) },
                                        scale: scale, owner: view, sharesRow: sharesRow, instance: instance, frame: frames.frame(for: instance)))
            }
        }
        return requests
    }

    static func options(for request: Request, room: NSRect, obstacles: [ClipboardTipObstacle.Placed]) -> [Option] {
        let sizes = request.keys.map { key -> NSSize in
            let size = ClipboardTipDrawing.size(key.shown)
            return NSSize(width: size.width * request.scale, height: size.height * request.scale)
        }
        let gap = ClipboardDesign.Gap.tip * request.scale
        let all: [Option] = request.sharesRow
            ? ClipboardTipPlacement.rowCandidates(sizes: sizes, controls: request.controls, gap: gap, frame: request.frame.scaled(by: request.scale))
                .map { Option(frames: $0.frames, placement: $0.placement) }
            : ClipboardTipPlacement.candidates(size: sizes[0], control: request.controls[0], inside: request.inside, gap: gap,
                                               kind: request.instance.kind, frame: request.frame.scaled(by: request.scale))
                .map { Option(frames: [$0.frame], placement: $0.placement) }
        let blocking = obstacles.filter { !$0.belongs(to: request.owner) }
        return all.filter { option in
            option.frames.allSatisfy { frame in
                room.insetBy(dx: -0.01, dy: -0.01).contains(frame) && !blocking.contains { $0.rect.intersection(frame).hasArea }
            }
        }
    }

    static func layout(_ requests: [Request], room: NSRect, obstacles: [ClipboardTipObstacle.Placed]) -> [Placed] {
        let options = requests.map { options(for: $0, room: room, obstacles: obstacles) }
        let ranks = requests.map { request in (-(request.controls.map(\.maxY).max() ?? 0), request.controls.map(\.minX).min() ?? 0) }
        let chosen = solve(options, ranks: ranks)
        return requests.indices.flatMap { index -> [Placed] in
            guard let choice = chosen[index] else { return [] }
            let option = options[index][choice]
            return zip(requests[index].keys, option.frames).map { Placed(key: $0, frame: $1, scale: requests[index].scale, placement: option.placement) }
        }
    }

    static func solve(_ options: [[Option]], ranks: [(CGFloat, CGFloat)], budget: Int = 5_000) -> [Int?] {
        let order = options.indices.sorted { a, b in
            options[a].count != options[b].count ? options[a].count < options[b].count
                : ranks[a].0 != ranks[b].0 ? ranks[a].0 < ranks[b].0 : ranks[a].1 < ranks[b].1
        }
        let placeable = options.filter { !$0.isEmpty }.count
        var chosen = [Int?](repeating: nil, count: options.count), best = chosen, bestCount = -1, steps = 0
        var placed: [NSRect] = []
        func clear(_ frames: [NSRect]) -> Bool {
            frames.allSatisfy { frame in placed.allSatisfy { !$0.insetBy(dx: -1, dy: -1).intersection(frame).hasArea } }
        }
        func visit(_ position: Int, _ count: Int) -> Bool {
            steps += 1
            if count + (order.count - position) <= bestCount { return false }
            if position == order.count {
                best = chosen
                bestCount = count
                return count == placeable
            }
            if steps > budget { return true }
            let unit = order[position]
            for (index, option) in options[unit].enumerated() where clear(option.frames) {
                chosen[unit] = index
                placed += option.frames
                if visit(position + 1, count + 1) { return true }
                placed.removeLast(option.frames.count)
                chosen[unit] = nil
            }
            return visit(position + 1, count)
        }
        _ = visit(0, 0)
        return best
    }
}

extension NSRect {
    var hasArea: Bool { !isNull && width > 0.01 && height > 0.01 }
}
