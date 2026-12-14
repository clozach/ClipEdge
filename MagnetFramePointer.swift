import AppKit

// Spec: ../../magnet-frame-editor/src/frame-model.mjs (transition); checks: tests/MagnetFrameTests.swift.
enum MagnetFramePointer: Equatable {
    case idle
    case hover(MagnetFramePart)
    case pressed(MagnetFramePart, origin: CGPoint)
    case dragging(MagnetFramePart, origin: CGPoint)

    static let dragThreshold: CGFloat = 3

    enum Event: Equatable {
        case move(MagnetFramePart?, CGPoint)
        case down(MagnetFramePart?, CGPoint)
        case up
        case cancel
    }

    enum Effect: Equatable {
        case begin(MagnetFramePart)
        case drag(MagnetFramePart, dx: CGFloat, dy: CGFloat)
        case toggle(MagnetFramePart)
        case commit(MagnetFramePart)
        case revert
    }

    func next(_ event: Event) -> (state: Self, effect: Effect?) {
        switch (self, event) {
        case (.pressed(let part, let origin), .move(_, let point)):
            guard hypot(point.x - origin.x, point.y - origin.y) >= Self.dragThreshold else { return (self, nil) }
            return (.dragging(part, origin: origin), .drag(part, dx: point.x - origin.x, dy: point.y - origin.y))
        case (.dragging(let part, let origin), .move(_, let point)):
            return (self, .drag(part, dx: point.x - origin.x, dy: point.y - origin.y))
        case (_, .move(let part?, _)):
            return (self == .hover(part) ? self : .hover(part), nil)
        case (_, .move(nil, _)):
            return (.idle, nil)
        case (.pressed, .down), (.dragging, .down), (_, .down(nil, _)):
            return (self, nil)
        case (_, .down(let part?, let point)):
            return (.pressed(part, origin: point), .begin(part))
        case (.pressed(let part, _), .up):
            return (.hover(part), .toggle(part))
        case (.dragging(let part, _), .up):
            return (.hover(part), .commit(part))
        case (.pressed, .cancel), (.dragging, .cancel):
            return (.idle, .revert)
        case (_, .cancel):
            return (.idle, nil)
        default:
            return (self, nil)
        }
    }
}
