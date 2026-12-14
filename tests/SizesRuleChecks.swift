import AppKit

extension SizesTests {
    static func rebaseChecks() {
        let standard = ClipboardSizes.standard
        check(standard.textScale == 1.15 && standard.thumbnailScale == 1.6 && standard.previewScale == 1,
              "100% text draws as 115% did, 100% thumbnails as 160%; Preview size is unchanged")
        check(ClipboardSizes.rebased(115, .text) == 100 && ClipboardSizes.rebased(160, .thumbnails) == 100 && ClipboardSizes.rebased(162, .thumbnails) == 100,
              "Al's 115% text and 160% (read as 162%) thumbnails both read 100% on the new scale")
        let table: [(Double, ClipboardSizes.Saved, Double)] = [(100, .text, 85), (80, .text, 70), (200, .text, 175), (150, .text, 130),
                                                               (100, .thumbnails, 65), (50, .thumbnails, 30), (300, .thumbnails, 190), (240, .thumbnails, 150)]
        for (old, saved, new) in table {
            check(ClipboardSizes.rebased(old, saved) == new, "an old \(old)% \(saved) reads \(new)% (\(ClipboardSizes.rebased(old, saved)))")
        }
        check(ClipboardSizes.rebased(.nan, .text) == 100, "an unreadable saved size reads 100%")
        let ends = [(ClipboardSizes.textRange, ClipboardSizes.textBase, 0.8...2.0), (ClipboardSizes.thumbnailRange, ClipboardSizes.thumbnailBase, 0.5...3.0)]
        check(ends.allSatisfy { range, base, old in abs(range.lowerBound / 100 * base - old.lowerBound) < 0.05 && abs(range.upperBound / 100 * base - old.upperBound) < 0.05 },
              "the ranges, 70–175% and 30–190%, reach about the old extremes: 0.8–2× text, 0.5–3× thumbnails")

        let name = ClipboardMaterializer.privateSuiteName("ClipEdge-size-rebase-tests-")
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(115, forKey: "ClipEdgeTextSize")
        defaults.set(160, forKey: "ClipEdgeThumbnailSize")
        let rebased = ClipboardRevealSettings(defaults: defaults)
        check(rebased.sizes == .standard && defaults.double(forKey: "ClipEdgeTextSize") == 100 && defaults.double(forKey: "ClipEdgeThumbnailSize") == 100,
              "saved 115% and 160% are rebased once, on launch, to 100% (\(rebased.sizes))")
        check(defaults.object(forKey: "ClipEdgePreviewSize") == nil && defaults.bool(forKey: ClipboardRevealSettings.sizesRebasedKey),
              "an absent size stays absent, and the rebase is marked done")
        rebased.sizes.thumbnails = 150
        check(ClipboardRevealSettings(defaults: defaults).sizes.thumbnails == 150, "a later launch never rebases again: 150% stays 150%")

        let fresh = ClipboardMaterializer.privateSuiteName("ClipEdge-size-fresh-tests-")
        let first = UserDefaults(suiteName: fresh)!
        defer { first.removePersistentDomain(forName: fresh) }
        let settings = ClipboardRevealSettings(defaults: first)
        check(settings.sizes == .standard && first.object(forKey: "ClipEdgeTextSize") == nil && first.object(forKey: "ClipEdgeThumbnailSize") == nil
              && first.bool(forKey: ClipboardRevealSettings.sizesRebasedKey), "a first launch saves no sizes, only the mark")
        settings.sizes.text = 120
        check(ClipboardRevealSettings(defaults: first).sizes.text == 120, "so a size chosen afterwards is never taken for an old one")
    }

    static func slotChecks() {
        let base: CGFloat = 46
        let table: [(CGFloat, CGFloat)] = [(23, 23), (40, 40), (46, 46), (60, 46), (73.6, 46), (79.6, 50), (110.4, 70.533), (138, 88.933)]
        for (thumbnail, icon) in table {
            let side = ClipboardLeadingSlot.icon.side(thumbnail: thumbnail, base: base)
            check(abs(side - icon) < 0.001 && ClipboardLeadingSlot.thumbnail.side(thumbnail: thumbnail, base: base) == thumbnail,
                  "beside a \(thumbnail)-point thumbnail, a 46-point icon is \(icon) (\(side))")
            check(side <= thumbnail, "an icon never outgrows the thumbnail beside it (\(thumbnail))")
        }
        check(ClipboardLeadingSlot.icon.side(thumbnail: 51.2, base: 32) == 32 && abs(ClipboardLeadingSlot.icon.side(thumbnail: 76.8, base: 32) - 49.0667) < 0.001,
              "the window's 32-point icons hold to 51.2 points, then follow two-thirds as fast")
        check(ClipboardTile.leadingSide(.row, scale: ClipboardSizes.standard.thumbnailScale, slot: .icon) == 46
              && ClipboardTile.leadingSide(.compact, scale: ClipboardSizes.standard.thumbnailScale, slot: .icon) == 32
              && ClipboardTile.leadingSide(.row, scale: ClipboardSizes.standard.thumbnailScale, slot: .thumbnail) == 74,
              "at the new 100% icons are at their base size (46 and 32 points) and drawer thumbnails 74 points")
        let label = ClipboardEntry(fingerprint: "a", capturedAt: Date(), payloads: [], title: "notes.txt", detail: "", kind: .file, thumbnail: NSImage())
        let photo = ClipboardEntry(fingerprint: "b", capturedAt: Date(), payloads: [], title: "Image", detail: "", kind: .image, thumbnail: NSImage())
        check(label.picture?.isThumbnail == false && photo.picture?.isThumbnail == true,
              "a Finder copy starts with its type's icon, which is not a thumbnail; a copied picture is one")
    }
}
