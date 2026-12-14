import AppKit

// Rules: AGENTS.md (History window); checks: tests/PaletteResizeTests.swift.
enum ClipboardHistoryLayout {
    static let defaultSize = NSSize(width: 800, height: 470)
    static let listColumn: CGFloat = 308
    static let narrowestListColumn: CGFloat = 240
    static let header: CGFloat = ClipboardDesign.Gap.tipRoom + 54
    static let listToFooter: CGFloat = ClipboardDesign.Height.tip + ClipboardDesign.Gap.tip + 1
        - (ClipboardHistoryFooter.rowHeight - ClipboardDesign.Height.control) / 2
    static let shortestBody: CGFloat = 200
    static let tabsInset: CGFloat = 12
    static let tabsToPublish: CGFloat = 8
    static let publishInset: CGFloat = 16
    static let footerAllowance = ClipboardHistoryFooter.rowHeight + ClipboardHistoryFooter.buttonRowStep + ClipboardHistoryFooter.hintRowHeight

    static func cardColumnNeeds(tabs: CGFloat, publish: CGFloat) -> CGFloat {
        tabsInset + tabs + tabsToPublish + publish + publishInset
    }

    static func listColumn(width: CGFloat, tabs: CGFloat, publish: CGFloat) -> CGFloat {
        min(listColumn, max(narrowestListColumn, floor(width - cardColumnNeeds(tabs: tabs, publish: publish))))
    }

    static func minimumSize(tabs: CGFloat, publish: CGFloat) -> NSSize {
        NSSize(width: ceil(narrowestListColumn + cardColumnNeeds(tabs: tabs, publish: publish)),
               height: header + shortestBody + footerAllowance)
    }
}

extension ClipboardPublishControl {
    static let widestWidth: CGFloat = {
        let control = ClipboardPublishControl()
        let difference = PublishDifference(latestVersion: "0", detail: "", nextVersion: PublishDifference.longestVersion)
        let candidate = PublishCandidate(id: "", version: "0", fingerprint: "", archiveSHA256: "", changes: "", previousVersion: "")
        let shown: [PublishState] = [.checking, .unknown(""), .rebuildRequired(""), .rebuildable(""), .rebuilding, .different(difference), .preparing(difference),
            .ready(candidate, difference), .reviewing(candidate, difference), .publishing(candidate, difference),
            .verifying(candidate, difference), .failed("", difference), .publishFailed("", candidate, difference)]
        return shown.map { state -> CGFloat in
            control.apply(state.presentation)
            control.sizeToFit()
            return ceil(control.frame.width)
        }.max() ?? 0
    }()
}
