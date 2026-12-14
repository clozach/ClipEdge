import AppKit
import ApplicationServices

enum ClickPasteTarget {
    struct Node: Equatable {
        var role = ""
        var enabled: Bool? = nil
        var valueWritable = false
        var selectedTextWritable = false
        var hasTextSelection = false
        var bounds: CGRect? = nil

        var writable: Bool { valueWritable || selectedTextWritable }
        var fieldRole: Bool { ["AXTextArea", "AXTextField", "AXComboBox"].contains(role) }
        var textLike: Bool { hasTextSelection || fieldRole }
        var boundary: Bool { ["AXWindow", "AXApplication", "AXSystemWide"].contains(role) }
        var chrome: Bool {
            ["AXMenuBar", "AXMenuBarItem", "AXMenu", "AXMenuItem", "AXButton", "AXPopUpButton",
             "AXCheckBox", "AXRadioButton", "AXSlider", "AXToolbar", "AXDockItem", "AXTabGroup",
             "AXTab", "AXLink", "AXScrollBar", "AXIncrementor", "AXSplitter"].contains(role)
        }
        var commandMeaningful: Bool {
            ["AXLink", "AXRow", "AXCell", "AXOutline", "AXList", "AXTable", "AXDockItem",
             "AXMenuBarItem", "AXMenuExtra"].contains(role)
        }
    }

    static func keepsCommand(_ hitPath: [Node], at point: CGPoint, timedOut: Bool = false) -> Bool {
        for node in hitPath {
            if node.writable { return false }
            if node.commandMeaningful || node.chrome { return true }
            if node.boundary {
                guard node.role == "AXWindow", let frame = node.bounds,
                      let interior = windowInterior(of: frame) else { return false }
                return !interior.contains(point)
            }
        }
        return timedOut
    }

    static let hitPathDepth = 12

    static func windowInterior(of frame: CGRect) -> CGRect? {
        guard frame.width > 16, frame.height > 72 else { return nil }
        return CGRect(x: frame.minX + 8, y: frame.minY + 64, width: frame.width - 16, height: frame.height - 72)
    }

    enum Assessment: Equatable {
        case ready
        case retry(String)
        case reject(String)
    }

    struct Snapshot {
        var trusted = false
        var hitOwnedByTarget = false
        var focusOwnedByTarget = false
        var hitPath: [Node] = []
        var focused: Node? = nil
        var focusInHitPath = false
        var sameWindow = false
        var point = CGPoint.zero
        var pasteEnabled: Bool? = nil
        var windowInterior: CGRect? = nil
        var focusHidden = false
        var hitInFrontWindow = false

        var assessment: Assessment {
            guard trusted else { return .reject("accessibility-denied") }
            guard hitOwnedByTarget else { return .retry("hit-unavailable") }
            for node in hitPath {
                if node.enabled == false { return .reject("disabled-hit") }
                if node.chrome { return .reject("control-click") }
                if node.writable || node.fieldRole { break }
                if node.boundary { break }
            }
            guard let focused else {
                return focusHidden && hitInFrontWindow ? windowFallback : .retry("focus-unavailable")
            }
            guard focusOwnedByTarget else { return .retry("focus-unavailable") }
            guard focused.enabled != false else { return .reject("disabled-focus") }
            if focused.role == "AXWindow", focusInHitPath, sameWindow { return windowFallback }
            guard !focused.chrome, !focused.boundary else { return .retry("focus-not-content") }
            guard sameWindow else { return .retry("different-window") }
            let containsPoint = focused.bounds?.contains(point) == true
            guard focusInHitPath || containsPoint else { return .retry("stale-focus") }
            if focused.writable { return .ready }
            if pasteEnabled == true, focused.textLike || (focusInHitPath && containsPoint) { return .ready }
            if pasteEnabled == false { return .reject("paste-disabled") }
            return .retry("editability-unavailable")
        }

        private var windowFallback: Assessment {
            guard windowInterior?.contains(point) == true else { return .reject("window-chrome") }
            if pasteEnabled == true { return .ready }
            if pasteEnabled == false { return .reject("paste-disabled") }
            return .retry("window-paste-unavailable")
        }

        var diagnostics: [String: Any] {
            ["trusted": trusted, "hitOwnedByTarget": hitOwnedByTarget,
             "focusOwnedByTarget": focusOwnedByTarget, "hitRoles": hitPath.map(\.role),
             "focusedRole": focused?.role ?? "", "focusInHitPath": focusInHitPath,
             "sameWindow": sameWindow, "focusContainsPoint": focused?.bounds?.contains(point) == true,
             "windowInteriorContainsPoint": windowInterior?.contains(point) == true,
             "focusHidden": focusHidden, "hitInFrontWindow": hitInFrontWindow,
             "valueWritable": focused?.valueWritable ?? false,
             "selectedTextWritable": focused?.selectedTextWritable ?? false,
             "hasTextSelection": focused?.hasTextSelection ?? false,
             "pasteEnabled": pasteEnabled.map { $0 as Any } ?? NSNull(),
             "assessment": String(describing: assessment)]
        }
    }

    static func inspect(at point: CGPoint, pid: pid_t, completion: @escaping (Assessment) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = snapshot(at: point, pid: pid).assessment
            DispatchQueue.main.async { completion(result) }
        }
    }

    static func commandClickHasNativeMeaning(at point: CGPoint, pid: pid_t) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.05
        func timeout() -> Float? {
            let left = Float(deadline - ProcessInfo.processInfo.systemUptime)
            return left > 0.002 ? min(0.02, left) : nil
        }
        guard AXIsProcessTrusted(), let first = timeout() else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, first)
        var hit: AXUIElement?
        switch AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) {
        case .success: break
        case .cannotComplete: return true
        default: return false
        }
        guard let hit, owner(of: hit) == pid else { return false }
        var path: [Node] = []
        var current = hit
        for _ in 0..<hitPathDepth {
            let element = current
            var answered = true
            func read(_ name: String) -> CFTypeRef? {
                guard answered, let limit = timeout() else { answered = false; return nil }
                AXUIElementSetMessagingTimeout(element, limit)
                var value: CFTypeRef?
                let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
                if error == .cannotComplete { answered = false }
                return error == .success ? value : nil
            }
            func canSet(_ name: String) -> Bool {
                guard answered, let limit = timeout() else { answered = false; return false }
                AXUIElementSetMessagingTimeout(element, limit)
                var result = DarwinBoolean(false)
                let error = AXUIElementIsAttributeSettable(element, name as CFString, &result)
                if error == .cannotComplete { answered = false }
                return error == .success && result.boolValue
            }
            var node = Node(role: read(kAXRoleAttribute) as? String ?? "",
                            valueWritable: canSet(kAXValueAttribute),
                            selectedTextWritable: canSet(kAXSelectedTextAttribute))
            if node.role == "AXWindow" { node.bounds = frame(read(kAXPositionAttribute), read(kAXSizeAttribute)) }
            guard answered else { return keepsCommand(path, at: point, timedOut: true) }
            path.append(node)
            if node.writable || node.commandMeaningful || node.chrome || node.boundary { break }
            let parent = read(kAXParentAttribute)
            guard answered else { return keepsCommand(path, at: point, timedOut: true) }
            guard let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            current = parent as! AXUIElement
        }
        return keepsCommand(path, at: point)
    }

    static func snapshot(at point: CGPoint, pid: pid_t) -> Snapshot {
        var result = Snapshot(point: point)
        result.trusted = AXIsProcessTrusted()
        guard result.trusted else { return result }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.025)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success,
              let hit, owner(of: hit) == pid else { return result }
        result.hitOwnedByTarget = true
        var focusValue: CFTypeRef?
        let focusError = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focusValue)
        let focus = focusValue.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        result.focusHidden = focus == nil && focusError != .cannotComplete
        result.focusOwnedByTarget = focus.map { owner(of: $0) == pid } ?? false
        result.focused = focus.map(describe)
        let hitWindow = (attribute(hit, kAXRoleAttribute) as? String) == "AXWindow" ? hit : element(hit, kAXWindowAttribute)
        let focusWindow = result.focused?.role == "AXWindow" ? focus : focus.flatMap { element($0, kAXWindowAttribute) }
        let frontWindow = element(app, kAXFocusedWindowAttribute)
        result.sameWindow = hitWindow != nil && focusWindow != nil && frontWindow != nil &&
            CFEqual(hitWindow, focusWindow) && CFEqual(focusWindow, frontWindow)
        result.hitInFrontWindow = hitWindow != nil && frontWindow != nil && CFEqual(hitWindow, frontWindow)
        if let frontWindow, let frame = bounds(of: frontWindow) {
            result.windowInterior = windowInterior(of: frame)
        }
        var current: AXUIElement? = hit
        let deadline = ProcessInfo.processInfo.systemUptime + 0.32
        for _ in 0..<hitPathDepth {
            guard let node = current, ProcessInfo.processInfo.systemUptime < deadline else { break }
            let description = describe(node)
            result.hitPath.append(description)
            if let focus, CFEqual(node, focus) { result.focusInHitPath = true }
            if description.boundary { break }
            current = element(node, kAXParentAttribute)
        }
        if [.retry("editability-unavailable"), .retry("window-paste-unavailable")].contains(result.assessment) {
            result.pasteEnabled = pasteCommandEnabled(in: app)
        }
        if let focus, let latestFocus = element(app, kAXFocusedUIElementAttribute) {
            result.focusOwnedByTarget = result.focusOwnedByTarget && CFEqual(focus, latestFocus)
        } else { result.focusOwnedByTarget = false }
        return result
    }

    private static func describe(_ element: AXUIElement) -> Node {
        AXUIElementSetMessagingTimeout(element, 0.025)
        var names: CFArray?
        _ = AXUIElementCopyAttributeNames(element, &names)
        let attributes = names as? [String] ?? []
        return Node(role: attribute(element, kAXRoleAttribute) as? String ?? "",
                    enabled: attribute(element, kAXEnabledAttribute) as? Bool,
                    valueWritable: settable(element, kAXValueAttribute),
                    selectedTextWritable: settable(element, kAXSelectedTextAttribute),
                    hasTextSelection: attributes.contains(kAXSelectedTextRangeAttribute),
                    bounds: bounds(of: element))
    }

    private static func pasteCommandEnabled(in app: AXUIElement) -> Bool? {
        guard let menuBar = element(app, kAXMenuBarAttribute) else { return nil }
        var pending: [(AXUIElement, Int)] = [(menuBar, 0)]
        var visited = 0
        let deadline = ProcessInfo.processInfo.systemUptime + 0.16
        while !pending.isEmpty, visited < 160, ProcessInfo.processInfo.systemUptime < deadline {
            let (node, depth) = pending.removeFirst()
            visited += 1
            AXUIElementSetMessagingTimeout(node, 0.015)
            if let key = attribute(node, kAXMenuItemCmdCharAttribute) as? String, key.lowercased() == "v",
               let modifiers = attribute(node, kAXMenuItemCmdModifiersAttribute) as? Int, modifiers == 0 {
                return attribute(node, kAXEnabledAttribute) as? Bool
            }
            if depth < 4, let children = attribute(node, kAXChildrenAttribute) as? [AXUIElement] {
                pending.append(contentsOf: children.prefix(60).map { ($0, depth + 1) })
            }
        }
        return nil
    }

    private static func owner(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }
    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
    private static func element(_ parent: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(parent, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private static func settable(_ element: AXUIElement, _ name: String) -> Bool {
        var result = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &result) == .success && result.boolValue
    }
    private static func bounds(of element: AXUIElement) -> CGRect? {
        frame(attribute(element, kAXPositionAttribute), attribute(element, kAXSizeAttribute))
    }
    private static func frame(_ positionValue: CFTypeRef?, _ sizeValue: CFTypeRef?) -> CGRect? {
        guard let positionValue, CFGetTypeID(positionValue) == AXValueGetTypeID(),
              let sizeValue, CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero; var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size), size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: point, size: size)
    }
}
