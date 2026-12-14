import AppKit

@main enum ColorTests {
    static func main() {
        var checks = 0
        func expect(_ ok: Bool, _ message: String) { checks += 1; precondition(ok, message) }
        func color(_ literal: String, _ rgba: [CGFloat]) {
            guard let value = ClipboardColor.parse(literal)?.usingColorSpace(.sRGB) else { fatalError("Missing \(literal)") }
            let actual = [value.redComponent, value.greenComponent, value.blueComponent, value.alphaComponent]
            expect(zip(actual, rgba).allSatisfy { abs($0 - $1) < 0.0001 }, literal)
        }
        color(" #F6C0A6\n", [246/255, 192/255, 166/255, 1])
        color("#abc", [170/255, 187/255, 204/255, 1])
        color("#abcd", [170/255, 187/255, 204/255, 221/255])
        color("#10203080", [16/255, 32/255, 48/255, 128/255])
        color("rgb(255, 0, 128)", [1, 0, 128/255, 1])
        color("rgba(100%, 0%, 50%, 25%)", [1, 0, 0.5, 0.25])
        color("rgb(255 0 0 / .5)", [1, 0, 0, 0.5])
        color("hsl(120, 100%, 50%)", [0, 1, 0, 1])
        color("hsla(-120deg, 100%, 50%, .2)", [0, 0, 1, 0.2])
        color("hsl(480 100% 50% / 50%)", [0, 1, 0, 0.5])
        color("705447", [112/255, 84/255, 71/255, 1])
        color(" f6c0a6\n", [246/255, 192/255, 166/255, 1])
        for invalid in ["", "#12", "F6C0A", "F6C0A6F", "abc", "face", "20261109", "0x705447", "#705447 705447", "705447 px", "７０５４４７", "#12345", "#xyz", "#１２３", "Use #F6C0A6", "#fff\n#000", "rgb(256, 0, 0)", "rgb(-1, 0, 0)", "rgb(nan, 0, 0)", "rgb(1,2,3,4)", "rgba(1,2,3)", "rgb(1,,3)", "rgb(1 2 3 / 2)", "hsl(0, 1, .5)", "hsl(inf, 100%, 50%)", "rgb(1,2,3) trailing"] {
            expect(ClipboardColor.parse(invalid) == nil, "Reject \(invalid)")
        }
        expect(ClipboardColor.hexLabel(ClipboardColor.parse("#abc")!) == "#AABBCC", "expand shorthand")
        expect(ClipboardColor.hexLabel(ClipboardColor.parse("hsla(0, 100%, 50%, .5)")!) == "#FF000080", "preserve opacity in normalized HSL label")
        for level in 0...255 {
            let v = CGFloat(level) / 255
            let fill = NSColor(srgbRed: v, green: v, blue: v, alpha: 1)
            let ink = ClipboardColor.labelGray(on: fill, over: .white)
            let linear: (CGFloat) -> CGFloat = { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            let a = linear(v), b = linear(ink.redComponent)
            expect(ink.redComponent == ink.greenComponent && ink.greenComponent == ink.blueComponent &&
                   (max(a, b) + 0.05) / (min(a, b) + 0.05) >= 4.5, "neutral readable ink at gray \(level)")
        }
        let clear = ClipboardColor.parse("#ff000000")!
        expect(ClipboardColor.labelGray(on: clear, over: .white).redComponent < 0.5 &&
               ClipboardColor.labelGray(on: clear, over: .black).redComponent > 0.5, "transparent fill uses its backing")
        let payload = ClipboardPayload(values: [(.string, Data("#F6C0A6".utf8))])
        let entry = ClipboardEntry(fingerprint: "color", capturedAt: Date(), payloads: [payload], title: "#F6C0A6", detail: "", kind: .text, thumbnail: nil)
        expect(entry.swatchColor != nil, "text color")
        expect(entry.plainTextForPaste == "#F6C0A6", "swatch preserves paste text")
        let bare = ClipboardEntry(fingerprint: "bare", capturedAt: Date(), payloads: [ClipboardPayload(values: [(.string, Data("705447".utf8))])],
                                  title: "705447", detail: "", kind: .text, thumbnail: nil)
        expect(bare.swatchColor != nil && bare.title == "705447" && bare.plainTextForPaste == "705447" && ClipboardBrowserTab.text.includes(bare),
               "a bare hex copy is a swatch that keeps its digits as title, paste text and Text-tab membership")
        expect(ClipboardBrowserTab.colors.visible([bare, entry], query: "#705447").first === bare,
               "search finds a bare color by its displayed hex label")
        expect(ClipboardBrowserTab.text.includes(entry), "color stays Text")
        expect(!ClipboardBrowserTab.images.includes(entry), "color stays out of Images")
        let file = ClipboardEntry(fingerprint: "file", capturedAt: Date(), payloads: [payload], title: "#F6C0A6", detail: "", kind: .file, thumbnail: nil)
        expect(file.swatchColor == nil, "file flavor wins")
        let card = ClipboardHistoryCard(frame: NSRect(x: 0, y: 0, width: 400, height: 350))
        card.show(entry); card.layoutSubtreeIfNeeded()
        let swatch = card.subviews.compactMap { $0 as? ClipboardSwatchView }.first!
        expect(!swatch.isHidden && swatch.frame.width == swatch.frame.height, "preview circle")
        card.show(nil)
        expect(swatch.isHidden, "empty card clears color")
        let ordinary = ClipboardEntry(fingerprint: "text", capturedAt: Date(), payloads: [ClipboardPayload(values: [(.string, Data("ordinary".utf8))])], title: "ordinary", detail: "", kind: .text, thumbnail: nil)
        card.show(ordinary)
        expect(swatch.isHidden, "ordinary text clears color")
        func captured(_ values: ClipboardWebCopies.Values) -> ClipboardEntry {
            let summary = ClipboardSummary.make(from: [ClipboardPayload(values: values)])
            return ClipboardEntry(fingerprint: UUID().uuidString, capturedAt: Date(), payloads: [ClipboardPayload(values: values)],
                                  title: summary.title, detail: summary.detail, kind: summary.kind, thumbnail: summary.thumbnail)
        }
        let htmlColor = captured(ClipboardWebCopies.html("<span>#F6C0A6</span>"))
        expect(htmlColor.swatchColor != nil && htmlColor.plainTextForPaste == "#F6C0A6", "an HTML-only color is a swatch and pastes as written")
        card.show(htmlColor)
        expect(!swatch.isHidden, "its card shows the swatch")
        expect(captured(ClipboardWebCopies.rtf("#F6C0A6")).swatchColor != nil, "a rich-text color is a swatch")
        expect(captured(ClipboardWebCopies.html("<p>Use #F6C0A6</p>")).swatchColor == nil, "HTML prose with a color stays prose")
        expect(captured(ClipboardWebCopies.figma(text: "#F6C0A6")).swatchColor == nil, "Figma layers are never a swatch, not even Figma text: their card keeps what Figma said")
        print("Color tests passed: \(checks) assertions")
    }
}
