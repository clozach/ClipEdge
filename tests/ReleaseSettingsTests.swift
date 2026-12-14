import AppKit

@main
struct ReleaseSettingsTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("release-settings-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var checks = 0
        func require(_ condition: @autoclosure () -> Bool, _ label: String) {
            precondition(condition(), label)
            checks += 1
        }
        let feed = Data(#"{"tag_name":"v1.2.0","assets":[{"name":"ClipEdge-9.zip","size":1,"browser_download_url":"https://example.invalid/wrong.zip"},{"name":"UniMagic-1.2.0-macOS.zip","size":1,"browser_download_url":"https://example.invalid/right.zip"}]}"#.utf8)
        let release = try UpdateFeed.release(from: feed, assetPrefix: "UniMagic").get()
        require(release.archive.lastPathComponent == "right.zip", "Configured product cannot select another app's archive")
        var fetches = 0
        let environment = UpdateController.Environment(productName: "UniMagic", runningVersion: AppVersion("1.2")!,
            availability: .available(feed: URL(string: "https://example.invalid/feed")!), support: folder,
            fetchRelease: { _ in fetches += 1; return release }, fetchApp: { _, folder in folder }, verify: { _ in },
            installedVersion: { _ in AppVersion("1.2") }, install: { _, receipt in receipt }, goBack: { _ in },
            canGoBack: { _ in false }, isBusy: { true }, secondsSinceInput: { 0 }, saveBeforeQuit: { true }, reopenAndQuit: {})
        let updater = UpdateController(environment: environment)
        let view = ClipboardRevealSettingsUpdates()
        view.frame = NSRect(x: 0, y: 0, width: 476, height: 146)
        view.bind(updater)
        var menuChanges = 0
        updater.onChange = { menuChanges += 1 }
        view.layoutSubtreeIfNeeded()
        let checkboxFrame = view.automatic.frame
        let buttonFrame = view.check.frame
        require(view.automatic.state == .off, "Fresh preference is visibly off")
        updater.tick()
        require(fetches == 0, "No request without explicit consent")
        view.automatic.performClick(nil)
        require(updater.preference == .automatic && view.automatic.state == .on, "Settings opt-in reaches shared controller")
        require(UpdateState.load(from: folder).preference == .automatic, "Opt-in is durable")
        view.automatic.performClick(nil)
        require(updater.preference == .manual && UpdateState.load(from: folder).preference == .manual, "Same control opts out durably")
        require(menuChanges >= 2, "Menu observer survives Settings observer")
        await updater.check()
        view.layoutSubtreeIfNeeded()
        require(fetches == 1 && updater.preference == .manual, "Manual check leaves opt-out intact")
        require(view.status.stringValue.contains("UniMagic") && !view.status.stringValue.contains("ClipEdge"), "Status uses host identity")
        require(view.automatic.frame == checkboxFrame && view.check.frame == buttonFrame, "Status and consent preserve geometry")
        let restored = UpdateController(environment: environment)
        require(restored.preference == .manual, "Restart preserves explicit opt-out")
        restored.choose(.automatic)
        require(UpdateController(environment: environment).preference == .automatic, "Restart preserves prior explicit opt-in")
        var savingFails = environment
        savingFails.runningVersion = AppVersion("1.1")!
        savingFails.saveBeforeQuit = { false }
        let waiting = UpdateController(environment: savingFails)
        await waiting.check()
        let waitingView = ClipboardRevealSettingsUpdates()
        waitingView.bind(waiting)
        waitingView.check.performClick(nil)
        require(waitingView.status.stringValue.contains("could not save"), "Failed save is visible in Settings")
        require(waiting.lastUpdate == nil, "Failed save records no installed update")
        var protectedEnvironment = environment
        protectedEnvironment.availability = .blocked(.maintainerCopy)
        protectedEnvironment.support = folder.appendingPathComponent("maintainer")
        UpdateState(preference: .automatic).save(in: protectedEnvironment.support)
        let protected = UpdateController(environment: protectedEnvironment)
        view.bind(protected)
        view.layoutSubtreeIfNeeded()
        require(!view.automatic.isEnabled && view.automatic.state == .off, "Maintainer switch shows effective off despite saved consent")
        require(!view.check.isEnabled && view.check.name == "Rebuild to Update", "Maintainer action explains how to update")
        require(view.status.stringValue.contains("maintainer copy"), "Settings explains maintainer protection")
        view.automatic.performClick(nil)
        view.check.performClick(nil)
        require(protected.preference == .automatic, "Disabled controls preserve the standing preference")
        require(view.automatic.frame == checkboxFrame && view.check.frame == buttonFrame, "Maintainer protection preserves control geometry")
        print("Release Settings tests passed: \(checks) assertions")
    }
}
