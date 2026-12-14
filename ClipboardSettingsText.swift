import Foundation

// Spec: design-system.md § Words; checks: tests/RevealTests.swift.
enum ClipboardSettingsText {
    typealias Choice = ClipboardPictographChoices.Choice

    static let groups = ["Drawer", "Sizes", "Shortcuts", "Magnets", "Updates"]
    static let edge = "Edge", opensOn = "Opens on"
    static let availability: [(ClipboardDrawerAvailability, Choice)] = [
        (.visibleTab, Choice(story: .tab, name: "Tab", spoken: "The tab at the screen edge opens the drawer.")),
        (.hiddenTab, Choice(story: .noTab, name: "No tab", spoken: "No tab shows; the edge where it sat still opens the drawer.")),
        (.disabled, Choice(story: .off, name: "Off", spoken: "The drawer is off.")),
    ]
    static let modes: [(ClipboardRevealMode, Choice)] = [
        (.instant, Choice(story: .touch, name: "Touch", spoken: "The drawer opens as the pointer reaches the tab.")),
        (.delayed, Choice(story: .pause, name: "Pause", spoken: "The drawer opens once the pointer rests on the tab.")),
        (.click, Choice(story: .click, name: "Click", spoken: "The drawer opens on a click on the tab.")),
    ]
    static let sources: [(ClipboardMagnetSource, Choice)] = [
        (.copy, Choice(story: .copy, name: "Copy", spoken: "A copy in any app rides beside the pointer.")),
        (.drawer, Choice(story: .drawer, name: "Drawer", spoken: "An item picked in the drawer rides beside the pointer.")),
        (.window, Choice(story: .palette, name: "Palette", spoken: "An item copied in the Palette with ⌘C rides beside the pointer.")),
    ]
    static let pause = "Pause", closeDelay = "Close delay", slideIn = "Slide in", slideOut = "Slide out"
    static let text = "Text", thumbnails = "Thumbnails", preview = "Preview"
    static let drawerShortcut = "Drawer", quickLookShortcut = "Quick Look"
    static let magnets = "Cursor magnets"
    static let paletteRow = "Palette size and place"
    static let paletteHome = Choice(story: .paletteHome, name: "Reset", spoken: "Reset the Palette's size and place")
    static let automatic = "Update automatically"

    static let rowLabels = [edge, opensOn, pause, closeDelay, slideIn, slideOut, text, thumbnails, preview,
                            drawerShortcut, quickLookShortcut, magnets, paletteRow, automatic, paletteHome.name]
        + availability.map(\.1.name) + modes.map(\.1.name) + sources.map(\.1.name)

    enum Info {
        static let edge = "Tab: the tab opens the drawer. No tab: the screen edge where it sat still does. Off: the drawer stays shut; the Palette and Quick Look still work. The menu and shortcut open the drawer unless it is off."
        static let opensOn = "Touch opens the drawer as the pointer reaches the tab. Pause waits for the pointer to rest there. Click waits for a click; with no tab, touching the edge opens it."
        static let closeDelay = "After the drawer opens from the edge, moving away closes it after this delay, shortening to none 200 points away. Opened from the menu or shortcut, it stays until you close it."
        static let sizes = "Text enlarges everything ClipEdge shows, Settings too. Thumbnails are the pictures at the start of each row; icons keep their size. Preview sizes drawer and cursor previews. Palette Quick Look uses the screen. The Images grid keeps its own slider."
        static let shortcuts = "Click a shortcut, then press the new keys with ⌃, ⌥ or ⌘. While you record, ClipEdge's own shortcuts pause."
        static let magnets = "A magnet shows what you are holding beside the pointer. Without one, a copy still joins the history, a pick goes straight onto the clipboard, and Quick Look still opens."
    }

    enum Why {
        static let pauseUnused = "Used by Pause, under Opens on."
        static let drawerOff = "The drawer is off."
        static let clickNeedsTab = "Click needs the tab; with no tab, touching the edge opens the drawer."
        static let atHome = "The Palette is at its default size and place."
    }
}
