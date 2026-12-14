import AppKit

protocol ClipboardFlipFace: AnyObject {
    func faceWillTurnAway()
    func faceDidTurnAway()
}

extension ClipboardZoomHost: ClipboardFlipFace {
    func faceWillTurnAway() { (content as? ClipboardFlipFace)?.faceWillTurnAway() }
    func faceDidTurnAway() { (content as? ClipboardFlipFace)?.faceDidTurnAway() }
}

final class ClipboardFlipView: NSView {
    enum Side: Equatable {
        case front, back
        var other: Side { self == .front ? .back : .front }
    }
    enum Transition: Equatable {
        case turn
        case crossfade
        case instant
    }

    let front: NSView
    let back: NSView
    private(set) var side: Side = .front
    private(set) var turning: Transition?
    private(set) var turningFace: Side?
    var turningImage: NSImage? { turnView.isHidden ? nil : turnView.face.contents as? NSImage }
    var turningRotation: (keyPath: String?, from: CGFloat, to: CGFloat, duration: TimeInterval, perspective: CGFloat)? {
        guard !turnView.isHidden, let rotation = turnView.face.animation(forKey: "turn") as? CABasicAnimation,
              let from = rotation.fromValue as? CGFloat, let to = rotation.toValue as? CGFloat else { return nil }
        return (rotation.keyPath, from, to, rotation.duration, turnView.layer?.sublayerTransform.m34 ?? 0)
    }

    var duration: TimeInterval = 0.35
    var fadeDuration: TimeInterval = 0.18
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var canSnapshot: (NSView) -> Bool = ClipboardFlipView.drawsItself
    var after: (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    var onTurn: ((Side) -> Void)?
    var onTurned: ((Side) -> Void)?

    private let turnView = TurnView()
    private var generation = 0
    override var isFlipped: Bool { true }

    init(front: NSView, back: NSView) {
        self.front = front
        self.back = back
        super.init(frame: .zero)
        wantsLayer = true
        back.isHidden = true
        turnView.isHidden = true
        [front, back, turnView].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func flip(animated: Bool = true) { turn(to: side.other, animated: animated) }

    func turn(to target: Side, animated: Bool = true) {
        if turning != nil { settle(on: side) }
        guard target != side else { return }
        let outgoing = side
        let transition = Self.transition(animated: animated, reducesMotion: reducesMotion(),
                                         canDraw: window != nil && !bounds.isEmpty && !isHiddenOrHasHiddenAncestor,
                                         snapshottable: canSnapshot(face(outgoing)) && canSnapshot(face(target)))
        (face(outgoing) as? ClipboardFlipFace)?.faceWillTurnAway()
        onTurn?(target)
        side = target
        switch transition {
        case .turn: if !rotate(from: outgoing, to: target) { crossfade(from: outgoing, to: target) }
        case .crossfade: crossfade(from: outgoing, to: target)
        case .instant: settle(on: target)
        }
    }

    func show(_ target: Side) { turn(to: target, animated: false) }

    static func transition(animated: Bool, reducesMotion: Bool, canDraw: Bool, snapshottable: Bool) -> Transition {
        guard animated, canDraw else { return .instant }
        return reducesMotion || !snapshottable ? .crossfade : .turn
    }

    static func drawsItself(_ view: NSView) -> Bool {
        guard let remote = NSClassFromString("QLPreviewView") else { return true }
        func showsRemote(_ view: NSView) -> Bool { view.subviews.contains { !$0.isHidden && ($0.isKind(of: remote) || showsRemote($0)) } }
        return !view.isKind(of: remote) && !showsRemote(view)
    }

    override func layout() {
        super.layout()
        for view in [front, back, turnView] { view.frame = bounds }
    }

    private func face(_ side: Side) -> NSView { side == .front ? front : back }

    private func rotate(from outgoing: Side, to incoming: Side) -> Bool {
        let leaving = face(outgoing), arriving = face(incoming)
        leaving.frame = bounds
        arriving.frame = bounds
        guard let first = Self.snapshot(leaving) else { return false }
        arriving.isHidden = false
        let second = Self.snapshot(arriving)
        arriving.isHidden = true
        guard let second else { return false }
        leaving.isHidden = true
        generation += 1
        let turn = generation
        turning = .turn
        turningFace = outgoing
        turnView.frame = bounds
        turnView.isHidden = false
        let direction: CGFloat = incoming == .back ? 1 : -1
        turnView.show(first, from: 0, to: direction * .pi / 2, duration: duration / 2, timing: .easeIn)
        after(duration / 2) { [weak self] in
            guard let self, self.generation == turn else { return }
            self.turningFace = incoming
            self.turnView.show(second, from: -direction * .pi / 2, to: 0, duration: self.duration / 2, timing: .easeOut)
            self.after(self.duration / 2) { [weak self] in
                guard let self, self.generation == turn else { return }
                self.settle(on: incoming)
            }
        }
        return true
    }

    private func crossfade(from outgoing: Side, to incoming: Side) {
        generation += 1
        let fade = generation
        turning = .crossfade
        turningFace = nil
        let leaving = face(outgoing), arriving = face(incoming)
        arriving.frame = bounds
        arriving.alphaValue = 0
        arriving.isHidden = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            leaving.animator().alphaValue = 0
            arriving.animator().alphaValue = 1
        }
        after(fadeDuration) { [weak self] in
            guard let self, self.generation == fade else { return }
            self.settle(on: incoming)
        }
    }

    private func settle(on target: Side) {
        generation += 1
        turning = nil
        turningFace = nil
        turnView.clear()
        turnView.isHidden = true
        for side in [Side.front, .back] {
            face(side).alphaValue = 1
            face(side).isHidden = side != target
        }
        side = target
        (face(target.other) as? ClipboardFlipFace)?.faceDidTurnAway()
        NSAccessibility.post(element: face(target), notification: .layoutChanged)
        onTurned?(target)
    }

    private static func snapshot(_ view: NSView) -> NSImage? {
        guard !view.bounds.isEmpty else { return nil }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(rep)
        return image
    }

    private final class TurnView: NSView {
        let face = CALayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            let root = CALayer()
            var perspective = CATransform3DIdentity
            perspective.m34 = -1 / 900
            root.sublayerTransform = perspective
            layer = root
            wantsLayer = true
            face.contentsGravity = .resize
            root.addSublayer(face)
            setAccessibilityElement(false)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ image: NSImage, from start: CGFloat, to end: CGFloat, duration: TimeInterval, timing: CAMediaTimingFunctionName) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            face.frame = bounds
            face.contents = image
            face.contentsScale = window?.backingScaleFactor ?? 2
            face.transform = CATransform3DMakeRotation(end, 0, 1, 0)
            CATransaction.commit()
            let rotation = CABasicAnimation(keyPath: "transform.rotation.y")
            rotation.fromValue = start
            rotation.toValue = end
            rotation.duration = duration
            rotation.timingFunction = CAMediaTimingFunction(name: timing)
            face.add(rotation, forKey: "turn")
        }
        func clear() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            face.removeAllAnimations()
            face.contents = nil
            face.transform = CATransform3DIdentity
            CATransaction.commit()
        }
    }
}
