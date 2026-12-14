import Foundation
import Darwin

extension PublishController.Environment {
    @MainActor static func live(bundle: Bundle = .main, configuration: ReleaseConfiguration = .clipEdge) -> Self {
        let info = bundle.infoDictionary ?? [:]
        return configured(info: info, configuration: configuration)
    }

    @MainActor static func configured(info: [String: Any], configuration: ReleaseConfiguration = .clipEdge, fileExists: (String) -> Bool = FileManager.default.isReadableFile) -> Self {
        guard info[configuration.infoPrefix + "PublisherEnabled"] as? Bool == true else {
            return Self(fingerprint: nil, execute: { _, _ in
                throw PublishFailure.message("This copy does not publish releases.")
            })
        }
        guard info[configuration.infoPrefix + "UpdateFeed"] == nil else {
            return Self(fingerprint: nil, execute: { _, _ in Data() }, setupFailure:
                "This maintainer copy also names the public update feed, so it cannot publish or rebuild. Build \(configuration.productName) again with its maintainer build script, then reopen it. Its published status is unknown.")
        }
        guard let capability = PublishCapability.resolve(info: info, configuration: configuration, fileExists: fileExists) else {
            return Self(fingerprint: nil, execute: { _, _ in Data() }, setupFailure:
                "This maintainer copy cannot find its release helper or build identity. Restore the \(configuration.productName) source folder, then rebuild and reopen \(configuration.productName). Its published status is unknown.")
        }
        return Self(fingerprint: capability.fingerprint, productName: configuration.productName, execute: { arguments, progress in
            try await PublishProcess.run(tool: capability.tool, arguments: arguments,
                limit: PublishProcess.limit(for: arguments.first), progress: progress)
        })
    }
}

enum PublishProcess {
    static let pollSeconds = 0.2
    static let killGraceSeconds = 5.0

    static func limit(for command: String?) -> PublishWatch.Limit {
        switch command {
        case "status": return .total(PublishLimits.statusSeconds)
        case "rebuild": return .total(PublishLimits.rebuildSeconds)
        default: return .stall(silence: PublishLimits.silentSeconds, ceiling: PublishLimits.ceilingSeconds)
        }
    }

    static func run(tool: URL, arguments: [String], timeout: TimeInterval,
                    progress: PublishProgressSink? = nil) async throws -> Data {
        try await run(tool: tool, arguments: arguments, limit: .total(timeout), progress: progress)
    }

    static func run(tool: URL, arguments: [String], limit: PublishWatch.Limit,
                    progress: PublishProgressSink? = nil) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                do { continuation.resume(returning: try runBlocking(tool: tool, arguments: arguments, limit: limit, progress: progress)) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }

    static func statusCommand(tool: URL, arguments: [String]) -> String? {
        guard let flag = arguments.firstIndex(of: "--running-fingerprint"), arguments.indices.contains(flag + 1),
              PublishCapability.isFingerprint(arguments[flag + 1]) else { return nil }
        let quoted = "'" + tool.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "/bin/bash \(quoted) status --running-fingerprint \(arguments[flag + 1])"
    }

    private static func runBlocking(tool: URL, arguments: [String], limit: PublishWatch.Limit,
                                    progress: PublishProgressSink?) throws -> Data {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("ClipEdge-publish-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        let outputURL = folder.appendingPathComponent("response.json")
        let errorURL = folder.appendingPathComponent("details.log")
        for url in [outputURL, errorURL] {
            guard fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw PublishFailure.message("The release helper's temporary log could not be created.")
            }
        }
        let output = try FileHandle(forWritingTo: outputURL)
        let errors = try FileHandle(forWritingTo: errorURL)
        defer { try? output.close(); try? errors.close() }
        let command = arguments.first
        let diagnostic = statusCommand(tool: tool, arguments: arguments)
        var arguments = arguments
        var reader: PublishProgressReader?
        if progress != nil, let command, PublishProgressEvent.commands.contains(command) {
            let progressURL = folder.appendingPathComponent("progress.jsonl")
            if fm.createFile(atPath: progressURL.path, contents: nil, attributes: [.posixPermissions: 0o600]) {
                let candidate = PublishProgressReader(url: progressURL, command: command)
                if candidate.isReadable {
                    arguments += ["--progress-file", progressURL.path]
                    reader = candidate
                }
            }
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [tool.path] + arguments
        process.currentDirectoryURL = tool.deletingLastPathComponent().deletingLastPathComponent()
        let inherited = ProcessInfo.processInfo.environment
        let allowed = ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "SSH_AUTH_SOCK"]
        var environment = inherited.filter { allowed.contains($0.key) }
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let watcher = ProcessWatcher(process: process, reader: reader, sink: progress,
                                     limit: reader == nil ? .total(limit.ceiling) : limit)
        watcher.start()
        process.waitUntilExit()
        let watch = watcher.finish()
        if let stopped = failure(watch, command: command, diagnostic: diagnostic) {
            throw PublishFailure.message(stopped)
        }
        if process.terminationReason == .uncaughtSignal {
            throw PublishFailure.message(sentence("The release helper stopped unexpectedly (signal \(process.terminationStatus)).", diagnostic))
        }
        let size = (try fm.attributesOfItem(atPath: outputURL.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size <= PublishLimits.reply else { throw PublishFailure.message("The release helper returned too much output.") }
        let response = try Data(contentsOf: outputURL)
        if !response.isEmpty {
            let reply = (try? JSONSerialization.jsonObject(with: response)) as? [String: Any]
            guard process.terminationStatus == 0 || reply?["kind"] as? String == "error" else {
                throw PublishFailure.message(sentence("The release helper failed (exit \(process.terminationStatus)). Check the release before trying again.", diagnostic))
            }
            return response
        }
        throw PublishFailure.message(sentence("The release helper stopped without a response (exit \(process.terminationStatus)).", diagnostic))
    }
}

private final class ProcessWatcher {
    private let queue = DispatchQueue(label: "local.codex.ClipEdge.publish-watch", qos: .utility)
    private let process: Process
    private let reader: PublishProgressReader?
    private let sink: PublishProgressSink?
    private let limit: PublishWatch.Limit
    private var watch: PublishWatch
    private var timer: DispatchSourceTimer?

    init(process: Process, reader: PublishProgressReader?, sink: PublishProgressSink?, limit: PublishWatch.Limit) {
        self.process = process
        self.reader = reader
        self.sink = sink
        self.limit = limit
        watch = .begin(at: Date())
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + PublishProcess.pollSeconds, repeating: PublishProcess.pollSeconds, leeway: .milliseconds(40))
        timer.setEventHandler { [weak self] in self?.poll() }
        timer.resume()
        self.timer = timer
    }

    func finish() -> PublishWatch {
        timer?.cancel()
        return queue.sync {
            deliver()
            reader?.close()
            return watch
        }
    }

    private func poll() {
        deliver()
        guard !watch.isStopped else { return }
        let next = watch.next(.tick(Date()), limit: limit)
        guard next.isStopped, process.isRunning else { return }
        watch = next
        process.terminate()
        let process = self.process
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + PublishProcess.killGraceSeconds) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    private func deliver() {
        guard let reader, let sink else { return }
        let events = reader.poll()
        guard let last = events.last else { return }
        watch = watch.next(.activity(Date(), step: last.isDone ? nil : last.label), limit: limit)
        DispatchQueue.main.async { MainActor.assumeIsolated { for event in events { sink(event) } } }
    }
}
