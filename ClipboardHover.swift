import Foundation

enum ClipboardHover: Equatable {
    case none
    case row(UUID)
    case pin(UUID)

    enum Spot: Equatable {
        case outside
        case row(UUID)
        case pin(UUID)
        case pinBranch(UUID)
    }

    var row: UUID? {
        switch self {
        case .none: return nil
        case .row(let id), .pin(let id): return id
        }
    }

    func moved(to spot: Spot) -> ClipboardHover {
        switch spot {
        case .outside: return .none
        case .row(let id): return .row(id)
        case .pin(let id): return .pin(id)
        case .pinBranch(let id): return self == .pin(id) ? .pin(id) : .row(id)
        }
    }

    func forcingRow(_ id: UUID, _ over: Bool) -> ClipboardHover {
        if over { return row == id ? self : .row(id) }
        return row == id ? .none : self
    }

    func forcingPin(_ id: UUID, _ over: Bool) -> ClipboardHover {
        if over { return .pin(id) }
        return self == .pin(id) ? .row(id) : self
    }
}
