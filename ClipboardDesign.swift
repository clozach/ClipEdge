import AppKit

// Spec: projects/clipedge/design-system.md; checks: tests/DesignTests.swift.
enum ClipboardDesign {
    enum Gap {
        static let label: CGFloat = 2
        static let tip: CGFloat = 3
        static let caption: CGFloat = 4
        static let related: CGFloat = 8
        static let separate: CGFloat = 16
        static let tipRoom: CGFloat = 20
    }
    static let groupInset: CGFloat = 12

    enum Height {
        static let control: CGFloat = 22
        static let tip: CGFloat = 16
        static let tabBar: CGFloat = 28
    }
    static let pictograph = NSSize(width: 64, height: 44)

    enum Radius {
        static let group: CGFloat = 10
        static let control: CGFloat = 6
        static let tip: CGFloat = 4
        static let minimum: CGFloat = 4
        static let palette: CGFloat = 12
        static let drawer: CGFloat = 26
        static func concentric(outer: CGFloat, inset: CGFloat) -> CGFloat { max(minimum, outer - inset) }
    }

    enum Padding {
        static let button: CGFloat = Radius.control
        static let tip: CGFloat = 4
    }

    enum Text {
        static let label: CGFloat = 13
        static let caption: CGFloat = 11
        static let version: CGFloat = 6
        static let versionInk = NSColor.secondaryLabelColor
    }

    enum Fill {
        static let button = (light: CGFloat(0.07), dark: CGFloat(0.12))
        static let hover: CGFloat = 0.05
        static let press: CGFloat = 0.10
        static let group = (light: CGFloat(0.04), dark: CGFloat(0.06))

        static func label(_ opacity: (light: CGFloat, dark: CGFloat), adding extra: CGFloat = 0) -> NSColor {
            NSColor(name: nil) { appearance in
                isDark(appearance) ? NSColor.white.withAlphaComponent(opacity.dark + extra)
                    : NSColor.black.withAlphaComponent(opacity.light + extra)
            }
        }
        static func isDark(_ appearance: NSAppearance) -> Bool {
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        }
    }

    enum Motion {
        static let stateChange: TimeInterval = 0.2
        static let commandHold: TimeInterval = 0.4
        static let story: TimeInterval = 1.4
    }

    static let pictographStroke: CGFloat = 1.5

    // Spec: design-system.md § Settings.
    enum Settings {
        static let width: CGFloat = 460
        static let margin: CGFloat = Gap.separate
        static let titleLine: CGFloat = 16
        static let rowLabel: CGFloat = 16
        static let info: CGFloat = 16
        static let chosenRim: CGFloat = 2
    }

    enum Linktip {
        static let width: CGFloat = 240
        static let padding: CGFloat = 8
        static let opens: TimeInterval = 0.1
        static let grace: TimeInterval = 0.15
    }
}

// Spec: design-system.md § Version corner; checks: tests/BrowserTests.swift (drawer), tests/PreviewBriefTests.swift (palette).
enum ClipboardVersionCorner {
    static let fixture = "unversioned fixture"

    static func version(_ info: [String: Any]?) -> String { info?["CFBundleShortVersionString"] as? String ?? fixture }
    static func spoken(_ version: String) -> String { "Version \(version)" }

    static func make(identifier: String, info: [String: Any]? = Bundle.main.infoDictionary) -> ClipboardVersionLabel {
        let shown = version(info)
        let label = ClipboardVersionLabel(labelWithString: shown)
        label.font = .systemFont(ofSize: ClipboardDesign.Text.version)
        label.textColor = ClipboardDesign.Text.versionInk
        label.alignment = .right
        label.isSelectable = false
        label.refusesFirstResponder = true
        label.setAccessibilityLabel(spoken(shown))
        label.setAccessibilityIdentifier(identifier)
        return label
    }

    static func rightInset(clearingCornerOfScreenRadius radius: CGFloat, in view: NSView) -> CGFloat {
        let scale = view.convert(NSSize(width: 1, height: 1), to: nil).width
        return max(ClipboardDesign.groupInset, ceil(radius / max(0.01, abs(scale))))
    }

    static func frame(of label: NSTextField, inFlipped bounds: NSRect, rightInset inset: CGFloat, footAbove lift: CGFloat) -> NSRect {
        let size = label.fittingSize
        let width = ceil(size.width), height = ceil(size.height)
        return NSRect(x: bounds.maxX - inset - width, y: bounds.maxY - lift - height, width: width, height: height)
    }
}

final class ClipboardVersionLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
