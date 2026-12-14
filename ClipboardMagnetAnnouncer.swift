import AppKit

final class ClipboardMagnetAnnouncer {
    struct Names {
        let announcement: Notification.Name
        let query: Notification.Name
        let consume: Notification.Name

        static let clipEdge = Names(prefix: "local.codex.ClipEdge.magnet")

        init(prefix: String) {
            announcement = Notification.Name(prefix)
            query = Notification.Name(prefix + ".query")
            consume = Notification.Name(prefix + ".consume")
        }
    }

    private let center: DistributedNotificationCenter
    private let names: Names
    private let state: () -> [String: Any]
    private var observers: [NSObjectProtocol] = []

    init(center: DistributedNotificationCenter = .default(), names: Names = .clipEdge,
         state: @escaping () -> [String: Any], consume: @escaping (Int) -> Void) {
        self.center = center
        self.names = names
        self.state = state
        observers.append(center.addObserver(forName: names.query, object: nil, queue: .main) { [weak self] _ in
            self?.announce()
        })
        observers.append(center.addObserver(forName: names.consume, object: nil, queue: .main) { notification in
            guard let count = (notification.userInfo?["changeCount"] as? NSNumber)?.intValue else { return }
            consume(count)
        })
    }

    deinit { observers.forEach(center.removeObserver) }

    func announce() {
        center.postNotificationName(names.announcement, object: nil, userInfo: state(), deliverImmediately: true)
    }
}
