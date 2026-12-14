import AppKit

final class ClipboardPaster {
    enum Target {
        case application(pid_t, () -> Void)
        case local(() -> Bool)
        init(pid: pid_t, activate: @escaping () -> Void) { self = .application(pid, activate) }
        init(localPaste: @escaping () -> Bool) { self = .local(localPaste) }
    }
    struct Environment {
        var frontmost: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        var postPaste: (pid_t) -> Bool = CommandClickPaste.postPaste
        var schedule: (TimeInterval, @escaping () -> Void) -> Void = { delay, action in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
        }
        var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        var failed: () -> Void = { NSSound.beep() }
        static var inert: Environment { var value = Environment(); value.postPaste = { _ in false }; return value }
    }
    private let store: ClipboardStore
    private let environment: Environment
    private var generation = 0

    init(store: ClipboardStore, environment: Environment = Environment()) {
        self.store = store
        self.environment = environment
    }

    static func frontmostTarget() -> Target? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return target(for: app)
    }

    static func target(for app: NSRunningApplication) -> Target {
        Target(pid: app.processIdentifier) {
            guard let url = app.bundleURL else { app.activate(options: []); return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func paste(_ entry: ClipboardEntry, into target: Target?, plain: Bool = false) {
        guard store.makeCurrent(entry), let target else { environment.failed(); return }
        if plain { pasteClipboardAsPlainText(into: target) } else { deliver(to: target) { _ in } }
    }

    func pasteClipboardAsPlainText(into target: Target?) {
        pastePlain(nil, into: target)
    }

    func pasteText(_ text: String, into target: Target?) {
        pastePlain(text, into: target)
    }

    private func pastePlain(_ text: String?, into target: Target?) {
        guard let target else { environment.failed(); return }
        generation += 1
        lendPlain(text, into: target, generation: generation, deadline: environment.now() + Self.pictureWordsWait)
    }

    static let pictureWordsWait: TimeInterval = 3

    private func lendPlain(_ text: String?, into target: Target, generation current: Int, deadline: TimeInterval) {
        guard current == generation else { return }
        if text == nil, environment.now() < deadline, store.plainTextAwaitsPictureWords() {
            environment.schedule(0.05) { [weak self] in
                self?.lendPlain(text, into: target, generation: current, deadline: deadline)
            }
            return
        }
        guard let loan = store.beginPlainTextPaste(lending: text) else { environment.failed(); return }
        deliver(to: target) { [store, environment] _ in
            environment.schedule(0.45) { store.endPlainTextPaste(loan) }
        }
    }

    private func deliver(to target: Target, completion: @escaping (Bool) -> Void) {
        generation += 1
        switch target {
        case .local(let paste):
            let ok = paste()
            if !ok { environment.failed() }
            completion(ok)
            return
        case .application(let pid, let activate):
            if environment.frontmost() != pid { activate() }
        }
        attempt(target, generation: generation, deadline: environment.now() + 1.5, completion: completion)
    }

    private func attempt(_ target: Target, generation current: Int, deadline: TimeInterval,
                         completion: @escaping (Bool) -> Void) {
        guard current == generation, case .application(let pid, _) = target else { completion(false); return }
        if environment.frontmost() == pid {
            environment.schedule(0.06) { [weak self] in
                guard let self else { return }
                let pasted = current == self.generation && self.environment.postPaste(pid)
                if !pasted { self.environment.failed() }
                completion(pasted)
            }
        } else if environment.now() < deadline {
            environment.schedule(0.04) { [weak self] in
                self?.attempt(target, generation: current, deadline: deadline, completion: completion)
            }
        } else {
            environment.failed()
            completion(false)
        }
    }
}
