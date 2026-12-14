import AppKit

struct ClipboardSizes: Equatable {
    var text: Double
    var thumbnails: Double
    var preview: Double

    static let standard = ClipboardSizes(text: 100, thumbnails: 100, preview: 100)
    static let textBase = 1.15
    static let thumbnailBase = 1.6
    static let textRange: ClosedRange<Double> = 70...175
    static let thumbnailRange: ClosedRange<Double> = 30...190
    static let previewRange: ClosedRange<Double> = 50...200

    var textScale: CGFloat { CGFloat(text / 100 * Self.textBase) }
    var thumbnailScale: CGFloat { CGFloat(thumbnails / 100 * Self.thumbnailBase) }
    var previewScale: CGFloat { CGFloat(preview / 100) }

    static func fit(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        value.isFinite ? min(range.upperBound, max(range.lowerBound, (value / 5).rounded() * 5)) : 100
    }
    var valid: ClipboardSizes {
        ClipboardSizes(text: Self.fit(text, Self.textRange), thumbnails: Self.fit(thumbnails, Self.thumbnailRange),
                       preview: Self.fit(preview, Self.previewRange))
    }

    enum Saved { case text, thumbnails }
    static func rebased(_ old: Double, _ saved: Saved) -> Double {
        switch saved {
        case .text: return fit(old / textBase, textRange)
        case .thumbnails: return fit(old / thumbnailBase, thumbnailRange)
        }
    }
}

enum ClipboardLeadingSlot: Equatable {
    case thumbnail
    case icon

    static let iconHold: CGFloat = 1.6
    static let iconFollow: CGFloat = 2.0 / 3.0

    func side(thumbnail: CGFloat, base: CGFloat) -> CGFloat {
        switch self {
        case .thumbnail: return thumbnail
        case .icon:
            let hold = base * Self.iconHold
            if thumbnail <= base { return thumbnail }
            return thumbnail <= hold ? base : base + (thumbnail - hold) * Self.iconFollow
        }
    }
}

enum ClipboardZoom {
    static func apply(_ scale: CGFloat, to view: NSView) {
        let scale = scale.isFinite && scale > 0 ? scale : 1
        let size = NSSize(width: view.frame.width / scale, height: view.frame.height / scale)
        let wasScale = view.bounds.width > 0 ? view.frame.width / view.bounds.width : 1
        if view.bounds.size != size { view.setBoundsSize(size) }
        if view.bounds.origin != .zero { view.setBoundsOrigin(.zero) }
        if abs(wasScale - scale) > 0.001 { refreshTracking(in: view) }
    }

    static func refreshTracking(in view: NSView) {
        view.updateTrackingAreas()
        view.window?.invalidateCursorRects(for: view)
        view.subviews.forEach(refreshTracking)
    }
}

final class ClipboardZoomHost: NSView {
    let content: NSView
    var scale: CGFloat = 1 { didSet { needsLayout = true } }

    init(_ content: NSView) {
        self.content = content
        super.init(frame: .zero)
        addSubview(content)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func scaled(_ size: NSSize) -> NSSize { NSSize(width: ceil(size.width * scale), height: ceil(size.height * scale)) }

    override func layout() {
        super.layout()
        ClipboardZoom.apply(scale, to: self)
        content.frame = bounds
    }
}
