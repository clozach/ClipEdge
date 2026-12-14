import AppKit

enum ClipboardSidePanelKeyboard {
    case takes, leaves
}

final class ClipboardDrawerSidePanel {
    var onClose: (() -> Void)?
    private let panel: NSPanel
    private let keyboard: ClipboardSidePanelKeyboard
    private let zoom: ClipboardZoomHost
    var textScale: () -> CGFloat = { 1 }
    private var resignObserver: NSObjectProtocol?
    var isVisible: Bool { panel.isVisible }
    var frame: NSRect { panel.frame }
    var window: NSWindow { panel }

    init(title: String, content: ClipboardSurfaceView, keyboard: ClipboardSidePanelKeyboard = .takes, panel suppliedPanel: NSPanel? = nil) {
        panel = suppliedPanel ?? ClipboardWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                                 backing: .buffered, defer: true)
        self.keyboard = keyboard
        panel.title = title
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        content.surface = .card(radius: 10)
        zoom = ClipboardZoomHost(content)
        panel.contentView = zoom
        switch keyboard {
        case .takes:
            resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: nil) { [weak self] _ in
                self?.close()
            }
        case .leaves:
            panel.becomesKeyOnlyIfNeeded = true
        }
    }
    deinit { if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) } }

    func scaled(_ size: NSSize) -> NSSize {
        zoom.scale = textScale()
        return zoom.scaled(size)
    }

    func show(at frame: NSRect, keyboardOn responder: NSView?) {
        zoom.scale = textScale()
        panel.setFrame(frame, display: true)
        zoom.frame = NSRect(origin: .zero, size: frame.size)
        zoom.layoutSubtreeIfNeeded()
        zoom.content.layoutSubtreeIfNeeded()
        switch keyboard {
        case .takes:
            panel.makeKeyAndOrderFront(nil)
            if let responder { panel.makeFirstResponder(responder) }
        case .leaves:
            panel.orderFrontRegardless()
        }
    }

    func close() {
        guard panel.isVisible else { return }
        let keyboard = ClipboardKeyboardReturn.after(.besideDrawer, holdingKeyboard: panel.isKeyWindow)
        panel.orderOut(nil)
        if keyboard == .takeBack { onClose?() }
    }
}
