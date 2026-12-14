import AppKit

// Spec: design-system.md § Pictures and motion; the stories in words: evidence/2026-11-30-design-love/settings.md.
enum ClipboardPictographStory: String, CaseIterable {
    case tab, noTab, off, touch, pause, click, copy, drawer, palette, paletteHome

    static let canvas = ClipboardDesign.pictograph

    struct Ink {
        let line: NSColor, strong: NSColor, accent: NSColor, ground: NSColor
        static var standard: Ink { Ink(line: .secondaryLabelColor, strong: .labelColor, accent: .controlAccentColor, ground: .controlBackgroundColor) }
    }

    func draw(at t: CGFloat, in rect: NSRect, ink: Ink = .standard) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let move = NSAffineTransform()
        move.translateX(by: rect.minX, yBy: rect.minY)
        move.scaleX(by: rect.width / Self.canvas.width, yBy: rect.height / Self.canvas.height)
        move.concat()
        let pen = Pen(ink: ink, t: min(1, max(0, t)))
        pen.menuBar()
        switch self {
        case .tab, .noTab, .off, .touch, .pause, .click: pen.edge(self)
        case .copy, .drawer, .palette: pen.magnet(self)
        case .paletteHome: pen.home()
        }
    }
}

private struct Pen {
    let ink: ClipboardPictographStory.Ink
    let t: CGFloat
    static let start = NSPoint(x: 16, y: 14), spot = NSPoint(x: 57.5, y: 25), pointerScale: CGFloat = 0.72

    func phase(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
        let x = min(1, max(0, (t - from) / (to - from)))
        return x * x * (3 - 2 * x)
    }
    func mix(_ a: NSPoint, _ b: NSPoint, _ f: CGFloat) -> NSPoint { NSPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f) }
    func mix(_ a: NSRect, _ b: NSRect, _ f: CGFloat) -> NSRect {
        NSRect(x: a.minX + (b.minX - a.minX) * f, y: a.minY + (b.minY - a.minY) * f,
               width: a.width + (b.width - a.width) * f, height: a.height + (b.height - a.height) * f)
    }
    func stroke(_ path: NSBezierPath, _ color: NSColor, width: CGFloat = ClipboardDesign.pictographStroke) {
        color.setStroke(); path.lineWidth = width; path.lineCapStyle = .round; path.lineJoinStyle = .round; path.stroke()
    }
    func line(_ a: NSPoint, _ b: NSPoint, _ color: NSColor, width: CGFloat = ClipboardDesign.pictographStroke) {
        let path = NSBezierPath(); path.move(to: a); path.line(to: b); stroke(path, color, width: width)
    }
    func box(_ rect: NSRect, radius: CGFloat, _ color: NSColor, fill: CGFloat = 0.08, dashed: Bool = false) {
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        if fill > 0 { color.withAlphaComponent(fill).setFill(); path.fill() }
        if dashed { path.setLineDash([2, 1.6], count: 2, phase: 0) }
        stroke(path, color)
    }

    func menuBar() {
        ink.line.withAlphaComponent(0.14).setFill()
        NSRect(x: 0, y: 40, width: 64, height: 4).fill()
    }

    func pointer(at tip: NSPoint, alpha: CGFloat = 1) {
        let points = [(0.0, 0.0), (0.0, -10.5), (2.8, -7.9), (4.7, -11.8), (6.4, -11.0), (4.6, -7.2), (8.2, -7.2)]
        let path = NSBezierPath()
        for (index, point) in points.enumerated() {
            let p = NSPoint(x: tip.x + point.0 * Self.pointerScale, y: tip.y + point.1 * Self.pointerScale)
            if index == 0 { path.move(to: p) } else { path.line(to: p) }
        }
        path.close()
        ink.strong.withAlphaComponent(alpha).setFill(); path.fill()
        stroke(path, ink.ground.withAlphaComponent(alpha), width: 1)
    }

    enum Tab { case shown(NSColor), dashed, none }
    func drawer(open: CGFloat, tab: Tab, lifted: CGFloat = 0) {
        let x = 64 - 24 * open, body = NSRect(x: x, y: 7, width: 28, height: 30)
        ink.ground.setFill()
        NSBezierPath(roundedRect: body, xRadius: 3, yRadius: 3).fill()
        box(body, radius: 3, ink.line)
        for (index, y) in [30.0, 24.0, 18.0].enumerated() {
            let color = index == 0 && lifted > 0 ? ink.line.withAlphaComponent(0.35 * (1 - lifted) + 0.12) : ink.line.withAlphaComponent(0.45)
            line(NSPoint(x: x + 5, y: y), NSPoint(x: x + 18, y: y), color)
        }
        let spot = NSRect(x: x - 4.5, y: 15, width: 3.5, height: 12)
        switch tab {
        case .shown(let color):
            color.setFill(); NSBezierPath(roundedRect: spot, xRadius: 1.75, yRadius: 1.75).fill()
        case .dashed: box(spot, radius: 1.75, ink.accent, fill: 0, dashed: true)
        case .none: break
        }
    }

    func edge(_ story: ClipboardPictographStory) {
        let travel = phase(0.05, 0.42)
        let tip = mix(Self.start, Self.spot, travel)
        switch story {
        case .tab: drawer(open: phase(0.45, 0.8), tab: .shown(ink.accent))
        case .noTab: drawer(open: phase(0.45, 0.8), tab: .dashed)
        case .off:
            let shown = phase(0.5, 0.75)
            let mark = NSBezierPath(ovalIn: NSRect(x: 45.5, y: 26.5, width: 9, height: 9))
            stroke(mark, ink.accent.withAlphaComponent(shown))
            line(NSPoint(x: 47, y: 28), NSPoint(x: 53, y: 34), ink.accent.withAlphaComponent(shown))
        case .touch:
            let trail = NSBezierPath()
            trail.move(to: Self.start)
            trail.line(to: tip)
            trail.setLineDash([1.5, 2.5], count: 2, phase: 0)
            stroke(trail, ink.accent)
            drawer(open: phase(0.44, 0.76), tab: .shown(ink.line))
        case .pause:
            drawer(open: phase(0.72, 0.92), tab: .shown(ink.line))
            let filled = min(1, max(0, (t - 0.42) / 0.28))
            if filled > 0 {
                let ring = NSBezierPath()
                ring.appendArc(withCenter: tip, radius: 5.5, startAngle: 90, endAngle: 90 - 360 * filled, clockwise: true)
                stroke(ring, ink.accent)
            }
        case .click:
            drawer(open: phase(0.6, 0.85), tab: .shown(ink.line))
            let burst = phase(0.45, 0.55)
            for angle in [100.0, 140.0, 180.0, 220.0] {
                let r = angle * .pi / 180, near = 4.0, far = 4.0 + 3.0 * burst
                line(NSPoint(x: tip.x + cos(r) * near, y: tip.y + sin(r) * near), NSPoint(x: tip.x + cos(r) * far, y: tip.y + sin(r) * far),
                     ink.accent.withAlphaComponent(burst))
            }
        default: break
        }
        pointer(at: tip)
    }

    func card(at tip: NSPoint, alpha: CGFloat) {
        guard alpha > 0 else { return }
        let rect = NSRect(x: tip.x + 3, y: tip.y - 19, width: 13, height: 9)
        ink.ground.withAlphaComponent(alpha).setFill(); NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
        box(rect, radius: 2, ink.accent.withAlphaComponent(alpha), fill: 0.12 * alpha)
        line(NSPoint(x: rect.minX + 3, y: rect.midY + 1.5), NSPoint(x: rect.maxX - 3, y: rect.midY + 1.5), ink.accent.withAlphaComponent(alpha), width: 1)
        line(NSPoint(x: rect.minX + 3, y: rect.midY - 1.5), NSPoint(x: rect.maxX - 5, y: rect.midY - 1.5), ink.accent.withAlphaComponent(alpha), width: 1)
    }

    func magnet(_ story: ClipboardPictographStory) {
        let lift = phase(0.15, 0.3), carry = phase(0.35, 0.85)
        switch story {
        case .copy:
            let cap = NSRect(x: 5, y: 27, width: 16, height: 9)
            let flash = max(0, 1 - abs(t - 0.2) / 0.12)
            box(cap, radius: 2, flash > 0 ? ink.accent : ink.line, fill: 0.08 + 0.3 * flash)
            ("⌘C" as NSString).draw(at: NSPoint(x: cap.minX + 2.6, y: cap.minY + 0.6),
                                    withAttributes: [.font: NSFont.systemFont(ofSize: 6.5, weight: .medium), .foregroundColor: ink.line])
            let tip = mix(NSPoint(x: 30, y: 26), NSPoint(x: 42, y: 30), carry)
            card(at: tip, alpha: phase(0.25, 0.4))
            pointer(at: tip)
        case .drawer:
            drawer(open: 1, tab: .shown(ink.line), lifted: lift)
            let tip = mix(NSPoint(x: 50, y: 33), NSPoint(x: 22, y: 34), carry)
            card(at: tip, alpha: lift)
            pointer(at: tip)
        default:
            let window = NSRect(x: 5, y: 7, width: 30, height: 28)
            box(window, radius: 3, ink.line)
            line(NSPoint(x: 9, y: 30), NSPoint(x: 31, y: 30), ink.line.withAlphaComponent(0.3))
            for y in [24.0, 19.0, 14.0] { line(NSPoint(x: 9, y: y), NSPoint(x: 24, y: y), ink.line.withAlphaComponent(0.45)) }
            let tip = mix(NSPoint(x: 21, y: 26), NSPoint(x: 42, y: 34), carry)
            card(at: tip, alpha: lift)
            pointer(at: tip)
        }
    }

    static let away = NSRect(x: 5, y: 5, width: 22, height: 14), home = NSRect(x: 16, y: 9, width: 32, height: 22)
    func home() {
        let travel = phase(0.15, 0.85)
        let target = 1 - phase(0.85, 1)
        if target > 0 { box(Self.home, radius: 3, ink.accent.withAlphaComponent(target), fill: 0, dashed: true) }
        let rect = mix(Self.away, Self.home, travel)
        box(rect, radius: 3, ink.line)
        line(NSPoint(x: rect.minX + 3, y: rect.maxY - 4), NSPoint(x: rect.maxX - 3, y: rect.maxY - 4), ink.line.withAlphaComponent(0.35), width: 1)
    }
}
