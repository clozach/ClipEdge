import Foundation

@main enum PublishWatchTests {
    static var assertions = 0
    static func check(_ condition: Bool, _ message: String) {
        assertions += 1
        guard condition else { fatalError("FAIL: \(message)") }
    }

    static let zero = Date(timeIntervalSince1970: 1_000)
    static func at(_ seconds: TimeInterval) -> Date { zero.addingTimeInterval(seconds) }
    static let stall = PublishWatch.Limit.stall(silence: 600, ceiling: 3_600)
    static let fingerprint = String(repeating: "a", count: 64)

    @MainActor static func main() async throws {
        transitions()
        limits()
        wording()
        try commandRunsAsWritten()
        heartbeats()
        setup()
        try await processes()
        print("Publish watch tests passed: \(assertions) assertions")
    }

    static func transitions() {
        let begun = PublishWatch.begin(at: zero)
        check(begun == .watching(started: zero, lastActivity: zero, step: nil), "a watch begins active, with no step")
        check(!begun.isStopped, "a fresh watch is not stopped")
        let active = begun.next(.activity(at(10), step: "Running the regression checks"), limit: stall)
        check(active == .watching(started: zero, lastActivity: at(10), step: "Running the regression checks"), "activity records its time and step")
        check(active.next(.activity(at(20), step: nil), limit: stall) == .watching(started: zero, lastActivity: at(20), step: "Running the regression checks"),
              "a heartbeat with no step keeps the last step")
        check(active.next(.activity(at(5), step: nil), limit: stall) == active, "activity reported out of order never moves the clock back")
        check(active.next(.tick(at(609)), limit: stall) == active, "a tick inside the silence limit changes nothing")
        check(active.next(.tick(at(610)), limit: stall) == .stalled(step: "Running the regression checks", silence: 600),
              "silence reaching the limit stalls the watch")
        let late = begun.next(.activity(at(3_590), step: "Building"), limit: stall)
        check(late.next(.tick(at(3_600)), limit: stall) == .ceilingReached(step: "Building", elapsed: 3_600),
              "the ceiling stops even an active watch")
        check(begun.next(.tick(at(3_700)), limit: stall) == .ceilingReached(step: nil, elapsed: 3_700),
              "the ceiling outranks a stall when both are due")
        let total = PublishWatch.Limit.total(45)
        let busy = begun.next(.activity(at(44), step: "Checking"), limit: total)
        check(busy.next(.tick(at(44.9)), limit: total) == busy, "a total limit waits for its ceiling")
        check(busy.next(.tick(at(45)), limit: total) == .ceilingReached(step: "Checking", elapsed: 45),
              "a total limit ignores activity and stops at its ceiling")
        for stopped in [PublishWatch.stalled(step: "x", silence: 600), .ceilingReached(step: nil, elapsed: 3_600)] {
            check(stopped.isStopped, "\(stopped) is stopped")
            check(stopped.next(.activity(at(9_000), step: "y"), limit: stall) == stopped, "\(stopped) ignores activity")
            check(stopped.next(.tick(at(9_000)), limit: stall) == stopped, "\(stopped) ignores ticks")
        }
    }

    static func limits() {
        check(PublishProcess.limit(for: "status") == .total(PublishLimits.statusSeconds) && PublishLimits.statusSeconds == 45,
              "status keeps its 45-second total")
        check(PublishProcess.limit(for: "rebuild") == .total(PublishLimits.rebuildSeconds), "rebuild keeps its total limit")
        for command in ["prepare", "publish"] {
            check(PublishProcess.limit(for: command) == .stall(silence: 600, ceiling: 3_600), "\(command) stops after 10 silent minutes or 1 hour")
        }
        check(PublishLimits.heartbeatSeconds * 3 <= PublishLimits.silentSeconds, "several heartbeats fit inside the silence limit")
        let lines = Int(PublishLimits.ceilingSeconds / PublishLimits.heartbeatSeconds) + 32 + 1
        check(lines * PublishProgressEvent.maximumLineBytes <= PublishProgressReader.byteLimit,
              "an hour of heartbeats at the longest line stays under the reader's byte cap")
    }

    static func wording() {
        check(PublishProcess.spoken(45) == "45 seconds" && PublishProcess.spoken(1) == "1 second", "short spans are in seconds")
        check(PublishProcess.spoken(600.4) == "10 minutes" && PublishProcess.spoken(3_600.2) == "1 hour", "long spans are in minutes or hours")
        let command = "/bin/bash '/x/tools/publisher.sh' status --running-fingerprint \(fingerprint)"
        let stalled = PublishProcess.failure(.stalled(step: "Running the regression checks", silence: 600), command: "prepare", diagnostic: command)!
        check(stalled.contains("no progress for 10 minutes during “Running the regression checks”"), "a stall names the step and the silence")
        check(stalled.contains("Nothing was published.") && stalled.hasSuffix(command), "a stalled prepare says nothing was published and gives the command")
        let publishing = PublishProcess.failure(.ceilingReached(step: "Uploading the app", elapsed: 3_600), command: "publish", diagnostic: nil)!
        check(publishing.contains("after 1 hour during “Uploading the app”") && publishing.contains("Publication is unverified")
              && !publishing.contains("Nothing was published"), "a stopped publish does not claim nothing was published")
        check(PublishProcess.failure(.begin(at: zero), command: "prepare", diagnostic: command) == nil, "a running watch is no failure")
    }

    static func commandRunsAsWritten() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("publish-watch-\(UUID().uuidString)/it's here")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("tools"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let tool = folder.appendingPathComponent("tools/publisher.sh")
        try Data("#!/bin/bash\nprintf '%s|' \"$@\"\n".utf8).write(to: tool)
        check(PublishProcess.statusCommand(tool: tool, arguments: ["prepare"]) == nil, "no fingerprint means no command is offered")
        check(PublishProcess.statusCommand(tool: tool, arguments: ["prepare", "--running-fingerprint", "x"]) == nil, "an invalid fingerprint is not offered")
        let command = PublishProcess.statusCommand(tool: tool, arguments: ["prepare", "--running-fingerprint", fingerprint, "--progress-file", "/p"])!
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/bash")
        shell.arguments = ["-c", command]
        shell.currentDirectoryURL = URL(fileURLWithPath: "/")
        let pipe = Pipe()
        shell.standardOutput = pipe
        try shell.run(); shell.waitUntilExit()
        let printed = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        check(shell.terminationStatus == 0 && printed == "status|--running-fingerprint|\(fingerprint)|",
              "the offered command runs as written from any folder, even with a quote in the path")
    }

    static func heartbeats() {
        let line = Data("""
        {"command":"prepare","count":10,"end":0.6,"expectedSeconds":150,"index":3,"label":"Running the regression checks","schema":1,"start":0.1,"step":"test-core"}
        """.utf8) + Data([10])
        let reader = PublishProgressReader(url: nil, command: "prepare")
        let events = reader.consume(line + line + line)
        check(events.count == 3, "each heartbeat decodes as activity")
        var track = PublishProgressTrack(command: "prepare", generation: 1)
        check(track.accept(events[0], at: zero), "the step's first line moves the bar")
        track.advance(to: at(100))
        let reached = track.fraction
        check(!track.accept(events[1], at: at(100)) && track.fraction == reached, "a heartbeat never moves the bar back or restarts its step")
        track.advance(to: at(200))
        check(track.fraction >= reached, "the bar keeps easing forward across heartbeats")
    }

    @MainActor static func setup() {
        let prefix = ReleaseConfiguration.clipEdge.infoPrefix
        let feed = "https://api.github.com/repos/clozach/ClipEdge/releases/latest"
        let released = PublishController.Environment.configured(info: [prefix + "UpdateFeed": feed], fileExists: { _ in true })
        check(released.fingerprint == nil && released.setupFailure == nil, "a released copy (feed, no publisher) shows nothing")
        let both = PublishController.Environment.configured(info: [prefix + "UpdateFeed": feed, prefix + "PublisherEnabled": true], fileExists: { _ in true })
        check(both.fingerprint == nil && both.setupFailure?.contains("also names the public update feed") == true
              && both.setupFailure?.contains("maintainer build script") == true,
              "a copy with both the publisher and the public feed says why it cannot publish")
        let tool = "/x/src" + ReleaseConfiguration.clipEdge.publisherToolSuffix
        let maintainer = PublishController.Environment.configured(info: [prefix + "PublisherEnabled": true, prefix + "ContentFingerprint": fingerprint,
                                                                         prefix + "PublisherTool": tool], fileExists: { $0 == tool })
        check(maintainer.fingerprint == fingerprint && maintainer.setupFailure == nil, "a maintainer copy with no public feed publishes")
    }

    @MainActor static func processes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("publish-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("tools"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = folder.appendingPathComponent("tools/publisher.sh")
        let progressLine = #"{"command":"prepare","count":2,"end":0.5,"expectedSeconds":1,"index":0,"label":"Running the regression checks","schema":1,"start":0,"step":"test-core"}"#
        func fixture(_ body: String) throws {
            try Data("""
            #!/bin/bash
            file=""; while (( $# )); do [[ $1 == --progress-file ]] && file=$2; shift; done
            beat() { printf '%s\\n' '\(progressLine)' >> "$file"; }
            \(body)
            """.utf8).write(to: tool)
        }
        let quick = PublishWatch.Limit.stall(silence: 1.5, ceiling: 20)
        let arguments = ["prepare", "--running-fingerprint", fingerprint]
        try fixture("for i in 1 2 3 4 5 6 7 8 9 10 11 12; do beat; sleep 0.25; done; echo '{\"kind\":\"unknown\",\"message\":\"done\"}'")
        let began = Date()
        let kept = try await PublishProcess.run(tool: tool, arguments: arguments, limit: quick) { _ in }
        check(String(decoding: kept, as: UTF8.self).contains("done") && Date().timeIntervalSince(began) > 2.5,
              "heartbeats keep a helper alive past the silence limit")
        try fixture("beat; exec /bin/sleep 30")
        var stall = ""
        do { _ = try await PublishProcess.run(tool: tool, arguments: arguments, limit: quick) { _ in } }
        catch { stall = error.localizedDescription }
        check(stall.contains("no progress for") && stall.contains("“Running the regression checks”") && stall.contains("Nothing was published.")
              && stall.contains("status --running-fingerprint \(fingerprint)") && !stall.contains("exit 143"),
              "a silent helper is stopped, and the message names the step, says nothing was published and gives a working command")
        try fixture("trap 'exit 143' TERM; while true; do beat; sleep 0.2; done")
        var ceiling = ""
        do { _ = try await PublishProcess.run(tool: tool, arguments: arguments, limit: .stall(silence: 5, ceiling: 1)) { _ in } }
        catch { ceiling = error.localizedDescription }
        check(ceiling.contains("still running after 1 second") && ceiling.contains("Nothing was published."),
              "the ceiling stops a helper that keeps beating")
        try fixture("exec /bin/sleep 30")
        var unwatched = ""
        do { _ = try await PublishProcess.run(tool: tool, arguments: arguments, limit: .stall(silence: 0.2, ceiling: 1)) }
        catch { unwatched = error.localizedDescription }
        check(unwatched.contains("still running after 1 second"), "without a progress file only the ceiling applies")
        try fixture("exit 143")
        var exited = ""
        do { _ = try await PublishProcess.run(tool: tool, arguments: arguments, limit: quick) { _ in } }
        catch { exited = error.localizedDescription }
        check(exited.contains("exit 143") && exited.contains("/bin/bash '\(tool.path)' status --running-fingerprint \(fingerprint)"),
              "a helper that stops on its own names its exit and gives a working command")
    }
}
