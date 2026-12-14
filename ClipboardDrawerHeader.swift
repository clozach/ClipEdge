import AppKit

final class ClipboardDrawerHeader: NSView, ClipboardTipObstacleSource {
    static let height: CGFloat = 36
    let settingsButton = ClipboardButton("", image: ClipboardIcons.symbol("gearshape", description: "Settings"))
    let publishControl = ClipboardPublishControl()
    private let title = NSTextField(labelWithString: "ClipEdge")
    private let icon = NSImageView()
    var onSettings: (() -> Void)?
    var hasAppIcon: Bool { icon.image != nil }
    override var isFlipped: Bool { true }

    init(appIcon: NSImage? = ClipboardDrawerHeader.bundledApplicationIcon(), keymap: ClipboardKeymap = .drawer) {
        super.init(frame: .zero)
        icon.image = appIcon
        icon.imageScaling = .scaleProportionallyDown
        icon.isHidden = appIcon == nil
        icon.setAccessibilityElement(false)
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        settingsButton.target = self
        settingsButton.action = #selector(openSettings)
        settingsButton.keyEquivalent = ","
        settingsButton.keyEquivalentModifierMask = [.command]
        settingsButton.toolTip = keymap.help("Settings", .settings)
        settingsButton.shortcutKey = keymap.key(.settings)
        settingsButton.spokenLabel = keymap.spoken(.settings).map { "Settings, \($0)" } ?? "Settings"
        [icon, title, settingsButton, publishControl].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("Use init(appIcon:)") }

    func install(above browser: NSView, in host: NSView) {
        host.addSubview(self)
        host.addSubview(browser)
        translatesAutoresizingMaskIntoConstraints = true
        browser.translatesAutoresizingMaskIntoConstraints = true
        installed = (host, browser)
        host.postsFrameChangedNotifications = true
        host.postsBoundsChangedNotifications = true
        for name in [NSView.frameDidChangeNotification, NSView.boundsDidChangeNotification] {
            hostObservers.append(NotificationCenter.default.addObserver(forName: name, object: host, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.placeInHost() }
            })
        }
        placeInHost()
    }
    private var installed: (host: NSView, browser: NSView)?
    private var hostObservers: [NSObjectProtocol] = []
    deinit { hostObservers.forEach(NotificationCenter.default.removeObserver) }

    private func placeInHost() {
        guard let (host, browser) = installed else { return }
        let bounds = host.bounds, height = min(Self.height, bounds.height)
        let headerY = host.isFlipped ? bounds.minY : bounds.maxY - height
        let browserY = host.isFlipped ? bounds.minY + height : bounds.minY
        let header = NSRect(x: bounds.minX, y: headerY, width: bounds.width, height: height)
        let below = NSRect(x: bounds.minX, y: browserY, width: bounds.width, height: max(0, bounds.height - height))
        if frame != header { frame = header }
        if browser.frame != below { browser.frame = below }
    }

    override func layout() {
        super.layout()
        icon.frame = NSRect(x: 16, y: 8, width: 20, height: 20)
        let titleX: CGFloat = hasAppIcon ? 44 : 16
        let margin = ClipboardDesign.Gap.separate, control = ClipboardDesign.Height.control
        let y = round((Self.height - control) / 2)
        publishControl.sizeToFit()
        publishControl.frame = NSRect(x: bounds.width - margin - publishControl.frame.width, y: y,
                                      width: publishControl.frame.width, height: control)
        let gear = max(control, settingsButton.intrinsicContentSize.width)
        let gearX = publishControl.isHidden ? bounds.width - margin - gear : publishControl.frame.minX - ClipboardDesign.Gap.related - gear
        settingsButton.frame = NSRect(x: gearX, y: y, width: gear, height: control)
        title.frame = NSRect(x: titleX, y: 9, width: max(0, settingsButton.frame.minX - ClipboardDesign.Gap.related - titleX), height: 20)
    }

    var hairline: NSRect { NSRect(x: 16, y: bounds.height - 0.5, width: max(0, bounds.width - 32), height: 0.5) }
    var tipObstacles: [ClipboardTipObstacle] {
        [ClipboardTipObstacle(rect: hairline.insetBy(dx: 0, dy: -1), owner: self, kind: .outline)]
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.withAlphaComponent(0.5).setFill()
        hairline.fill()
    }

    @objc private func openSettings() { onSettings?() }

    private static func bundledApplicationIcon() -> NSImage? {
        guard let declared = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String else { return nil }
        let name = declared as NSString
        let ext = name.pathExtension.isEmpty ? "icns" : name.pathExtension
        let stem = name.pathExtension.isEmpty ? declared : name.deletingPathExtension
        guard let url = Bundle.main.url(forResource: stem, withExtension: ext),
              let image = NSImage(contentsOf: url) else { return nil }
        return image
    }
}
