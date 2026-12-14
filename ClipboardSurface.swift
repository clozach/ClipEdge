import AppKit

struct ClipboardSurface {
    struct Fill {
        var color: NSColor
        var opacity: CGFloat?
        var resolved: NSColor { opacity.map(color.withAlphaComponent) ?? color }
    }
    var fill: Fill?
    var rim: NSColor?
    var radius: CGFloat = 0
    var clips = false

    static func card(radius: CGFloat, opacity: CGFloat? = nil, clips: Bool = false) -> Self {
        Self(fill: Fill(color: .windowBackgroundColor, opacity: opacity), rim: .separatorColor, radius: radius, clips: clips)
    }

    static func glassGround(radius: CGFloat) -> Self {
        Self(fill: Fill(color: .windowBackgroundColor, opacity: glassGroundOpacity), radius: radius)
    }
    static let glassGroundOpacity: CGFloat = 0.86

    func paint(_ layer: CALayer) {
        layer.backgroundColor = fill?.resolved.cgColor
        layer.borderColor = rim?.cgColor
        layer.borderWidth = rim == nil ? 0 : 1
        layer.cornerRadius = radius
        layer.masksToBounds = clips
    }
}

class ClipboardSurfaceView: NSView {
    var surface = ClipboardSurface() { didSet { repaint() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        repaint()
    }

    private func repaint() {
        guard let layer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance { surface.paint(layer) }
    }
}
