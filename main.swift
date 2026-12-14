import AppKit

if CommandLine.arguments.contains("--demo") { ClipboardDemo.run(); exit(EXIT_SUCCESS) }

if let flag = CommandLine.arguments.firstIndex(of: "--sample-history") {
    exit(ClipboardSampleHistoryCommand.run(Array(CommandLine.arguments[(flag + 1)...])))
}

if let flag = CommandLine.arguments.firstIndex(of: "--verify-paste-listener"),
   CommandLine.arguments.indices.contains(flag + 1) {
    PasteDetectionDiagnostic.run(reportURL: URL(fileURLWithPath: CommandLine.arguments[flag + 1]))
    exit(EXIT_SUCCESS)
}

let current = NSRunningApplication.current
let identifier = Bundle.main.bundleIdentifier ?? "local.codex.ClipEdge"
let launchedAt = current.launchDate ?? Date()
if let existing = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first(where: {
    guard $0.processIdentifier != current.processIdentifier, !$0.isTerminated else { return false }
    let otherLaunch = $0.launchDate ?? .distantPast
    return otherLaunch < launchedAt || (otherLaunch == launchedAt && $0.processIdentifier < current.processIdentifier)
}) {
    existing.activate(options: [.activateAllWindows])
    exit(EXIT_SUCCESS)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
signal(SIGTERM, SIG_IGN)
let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
termination.setEventHandler { application.terminate(nil) }
termination.resume()
application.run()
