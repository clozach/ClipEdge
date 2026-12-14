import AppKit

enum ClipboardDrawerDirection: CaseIterable {
    case opening, closing
}

struct ClipboardDrawerMotionProfile: Equatable {
    var duration: TimeInterval
    static let standard = ClipboardDrawerMotionProfile(duration: 0.3)
    static let longestDuration: TimeInterval = 1.5

    static func valid(duration: TimeInterval) -> ClipboardDrawerMotionProfile {
        ClipboardDrawerMotionProfile(duration: duration.isFinite ? min(longestDuration, max(0, duration)) : standard.duration)
    }
}

final class ClipboardDrawerMotion {
    private struct Transition {
        let from: CGFloat
        let to: CGFloat
        let started: TimeInterval
        let duration: TimeInterval
        let launch: CGFloat
    }
    private let clock: () -> TimeInterval
    private var transition: Transition?
    private var timer: Timer?
    private(set) var fraction: CGFloat = 0
    var isAnimating: Bool { transition != nil }
    private(set) var isHeld = false
    var isMoving: Bool { isAnimating || isHeld }
    var onFrame: (() -> Void)?
    var profiles: (ClipboardDrawerDirection) -> ClipboardDrawerMotionProfile = { _ in .standard }

    init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    func hold(at fraction: CGFloat) {
        timer?.invalidate()
        timer = nil
        transition = nil
        isHeld = true
        self.fraction = min(1, max(0, fraction))
        onFrame?()
    }

    func move(to target: CGFloat, animated: Bool, velocity: CGFloat = 0) {
        advance(at: clock())
        timer?.invalidate()
        timer = nil
        isHeld = false
        let target = min(1, max(0, target))
        let profile = profiles(target > fraction ? .opening : .closing)
        guard animated, target != fraction, profile.duration > 0 else {
            transition = nil
            fraction = target
            onFrame?()
            return
        }
        let distance = abs(target - fraction)
        let speed = velocity * (target > fraction ? 1 : -1)
        var duration = profile.duration * Double(distance)
        if speed > 0 { duration = min(duration, Double(3 * distance / speed)) }
        let launch = speed > 0 ? min(3 * distance, speed * CGFloat(duration)) : 0
        transition = Transition(from: fraction, to: target, started: clock(), duration: duration,
                                launch: launch * (target > fraction ? 1 : -1))
        onFrame?()
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.advance(at: self.clock())
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func advance(at now: TimeInterval) {
        guard let transition else { return }
        let t = CGFloat(min(1, max(0, (now - transition.started) / transition.duration)))
        let toward = t * t * (3 - 2 * t), launched = t * (1 - t) * (1 - t)
        fraction = min(1, max(0, transition.from + (transition.to - transition.from) * toward + transition.launch * launched))
        if t >= 1 {
            fraction = transition.to
            self.transition = nil
            timer?.invalidate()
            timer = nil
        }
        onFrame?()
    }

    deinit { timer?.invalidate() }
}
