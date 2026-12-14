import Foundation

enum PublishWatch: Equatable {
    enum Limit: Equatable {
        case total(TimeInterval)
        case stall(silence: TimeInterval, ceiling: TimeInterval)

        var ceiling: TimeInterval {
            switch self { case .total(let seconds), .stall(_, let seconds): return seconds }
        }
    }

    enum Event: Equatable {
        case activity(Date, step: String?)
        case tick(Date)
    }

    case watching(started: Date, lastActivity: Date, step: String?)
    case stalled(step: String?, silence: TimeInterval)
    case ceilingReached(step: String?, elapsed: TimeInterval)

    static func begin(at now: Date) -> Self { .watching(started: now, lastActivity: now, step: nil) }

    var isStopped: Bool {
        if case .watching = self { return false }
        return true
    }

    func next(_ event: Event, limit: Limit) -> Self {
        guard case .watching(let started, let last, let step) = self else { return self }
        switch event {
        case .activity(let now, let label):
            return .watching(started: started, lastActivity: max(last, now), step: label ?? step)
        case .tick(let now):
            let elapsed = now.timeIntervalSince(started)
            if elapsed >= limit.ceiling { return .ceilingReached(step: step, elapsed: elapsed) }
            if case .stall(let silence, _) = limit, now.timeIntervalSince(last) >= silence {
                return .stalled(step: step, silence: now.timeIntervalSince(last))
            }
            return self
        }
    }
}

extension PublishProcess {
    static func spoken(_ seconds: TimeInterval) -> String {
        func unit(_ count: Int, _ name: String) -> String { "\(count) \(name)\(count == 1 ? "" : "s")" }
        let whole = max(0, Int(seconds.rounded()))
        guard whole >= 90 else { return unit(whole, "second") }
        let minutes = Int((seconds / 60).rounded())
        return minutes % 60 == 0 ? unit(minutes / 60, "hour") : unit(minutes, "minute")
    }

    static func failure(_ watch: PublishWatch, command: String?, diagnostic: String?) -> String? {
        let during: (String?) -> String = { step in step.map { " during “\($0)”" } ?? "" }
        let stopped: String
        switch watch {
        case .watching: return nil
        case .stalled(let step, let silence):
            stopped = "The release helper showed no progress for \(spoken(silence))\(during(step)), so it was stopped."
        case .ceilingReached(let step, let elapsed):
            stopped = "The release helper was still running after \(spoken(elapsed))\(during(step)), so it was stopped."
        }
        let outcome = command == "publish"
            ? "Publication is unverified. Check the latest release before trying again."
            : "Nothing was published."
        return sentence(stopped + " " + outcome, diagnostic)
    }

    static func sentence(_ text: String, _ diagnostic: String?) -> String {
        diagnostic.map { text + " To see the release state, run this in Terminal: " + $0 } ?? text
    }
}
