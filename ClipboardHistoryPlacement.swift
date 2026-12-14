import AppKit

// Behaviour: tests/PaletteResizeTests.swift; the Palette's flex rules: AGENTS.md, History window.
struct ClipboardHistoryPlacement: Codable, Equatable {
    private static let key = "ClipEdge.historyWindowPosition"
    static let didChange = Notification.Name("ClipEdge.historyPlacementDidChange")

    struct Size: Codable, Equatable {
        let width: CGFloat
        let height: CGFloat
        init(_ size: NSSize) { width = size.width; height = size.height }
    }

    let display: String
    let horizontal: CGFloat
    let vertical: CGFloat
    let size: Size?

    init(frame: NSRect, visible: NSRect, display: String, size: Size? = nil) {
        let usable = Self.usable(visible)
        self.display = display
        self.size = size
        func fraction(_ offset: CGFloat, _ range: CGFloat) -> CGFloat {
            range > 0 ? min(1, max(0, offset / range)) : 0.5
        }
        horizontal = fraction(frame.minX - usable.minX, usable.width - frame.width)
        vertical = fraction(frame.minY - usable.minY, usable.height - frame.height)
    }

    static func usable(_ visible: NSRect) -> NSRect { visible.insetBy(dx: 8, dy: 8) }

    func origin(for size: NSSize, in visible: NSRect) -> NSPoint {
        let usable = Self.usable(visible)
        return NSPoint(x: (usable.minX + max(0, usable.width - size.width) * min(1, max(0, horizontal))).rounded(),
                       y: (usable.minY + max(0, usable.height - size.height) * min(1, max(0, vertical))).rounded())
    }

    static func frame(in visible: NSRect, scale: CGFloat, defaultSize: NSSize, minimum: NSSize = .zero,
                      placement: Self? = nil) -> NSRect {
        let usable = usable(visible)
        func fit(_ wanted: CGFloat, _ least: CGFloat, _ room: CGFloat) -> CGFloat { min(max(wanted, least), room) }
        let chosen = placement?.size.map { NSSize(width: ($0.width * scale).rounded(), height: ($0.height * scale).rounded()) }
        let wanted = chosen ?? NSSize(width: floor(defaultSize.width * scale), height: floor(defaultSize.height * scale))
        let size = NSSize(width: floor(fit(wanted.width, ceil(minimum.width * scale), usable.width)),
                          height: floor(fit(wanted.height, ceil(minimum.height * scale), usable.height)))
        if let placement { return NSRect(origin: placement.origin(for: size, in: visible), size: size) }
        let y = min(usable.midY - size.height / 2 + usable.height * 0.06, usable.maxY - size.height)
        return NSRect(x: floor(usable.midX - size.width / 2), y: floor(y), width: size.width, height: size.height)
    }

    static func identifier(for screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    static func saved(in defaults: UserDefaults?) -> Self? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func isDefault(in defaults: UserDefaults?) -> Bool { saved(in: defaults) == nil }

    func save(in defaults: UserDefaults?) {
        guard let defaults, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
        NotificationCenter.default.post(name: Self.didChange, object: defaults)
    }

    static func reset(in defaults: UserDefaults?) {
        guard let defaults, defaults.object(forKey: key) != nil else { return }
        defaults.removeObject(forKey: key)
        NotificationCenter.default.post(name: didChange, object: defaults)
    }
}

final class ClipboardHistoryDragArea: NSView {
    var willDrag: (() -> Void)?
    override func mouseDown(with event: NSEvent) {
        willDrag?()
        window?.performDrag(with: event)
    }
}
