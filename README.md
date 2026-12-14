# ClipEdge

**A clipboard history for Mac newcomers and keyboard fiends alike.**

> **Copy now. Find it when you need it.**

<a href="docs/demo/demo.gif"><img src="docs/demo/demo.gif" width="720" alt="A pointer selects Images, Text and Colors in the drawer. On-screen keys show how to preview the costume photo, open Clipboard History and copy the photo. A click on the screen edge brings the drawer back."></a>

ClipEdge remembers copied text, pictures, links and files. Reach for the drawer at your screen's edge, or open a searchable window without leaving your work.

**[Get ClipEdge →](#try-clipedge)** · [Latest release](https://github.com/clozach/ClipEdge/releases/latest) · [Controls](#first-launch-on-this-mac) · [MIT license](LICENSE)

## Keep your train of thought

- **Copy a few things. Paste when you're ready.** Retrieve earlier copies by mouse or keyboard. [Controls ↓](#drawer-controls)
- **Find the words inside a screenshot.** Search your history, including image text recognized on your Mac. [Search ↓](#search-and-previews)
- **Keep the original—or just the words.** Preserve formats, paste without styling, or combine several text copies. [Pasting ↓](#copying-and-pasting)
- **Keep your clipboard on your Mac.** No account, subscription, analytics or clipboard upload. [Privacy ↓](#privacy-and-storage)

## Try ClipEdge

**On a Mac with a coding assistant that can use Terminal**, paste this:

> Install https://github.com/clozach/ClipEdge using its latest signed release. Follow its AGENTS.md and complete the first-launch checks.

The assistant downloads, checks and installs. You approve macOS permissions and choose automatic updates; Apple's Command Line Tools may need a first-time setup. **[Prefer Terminal or a direct download?](#install-with-chatgpt--codex)**

Free and open source. **macOS 14 or newer · Apple Silicon and Intel.** Releases are signed but **not notarized**; browser downloads need macOS's *Open Anyway* step. [Installation details ↓](#binary-downloads-and-publication)

## A little less “where did I put that?”

<a href="docs/demo/screenshot.png"><img src="docs/demo/screenshot.png" width="640" alt="A fictional Halloween-planning clipboard: a friend's costume message, angel-and-devil accessories, shopping links and a checklist, with a few clues to the rest of her week."></a>

Costume plans and the bits of a day. Both captures follow the same [invented costume-planning story](docs/demo/README.md). Click either for full size.

**Made for my mom. Kept for myself.** Built with ChatGPT and Claude to save her trips between windows—and satisfy my own keyboard habit. Used daily, personally maintained.

---

## Before you rely on it

- **Local history is not encrypted by ClipEdge.** Sensitive content can remain on disk or in backups. Copies explicitly marked concealed or transient are skipped; that is not a detector for every secret. [Privacy and storage](#privacy-and-storage)
- **macOS only.** No iPhone app or sync between Macs. Daily use is on Apple Silicon; the release also includes an Intel build.
- **Permissions matter.** Accessibility and Input Monitoring enable paste delivery and input observation. Approve them deliberately. [First launch](#first-launch-on-this-mac)
- **A first install trusts GitHub.** The install script, the download and its checksum all come from this GitHub account, so your first copy is only as trustworthy as that account. After that, an update must be the same app signed by the same developer as the copy you have. [Updates](#updates)
- **Deletion has limits.** Deleting a saved entry is not undoable in ClipEdge, and automatic cleanup removes the oldest unpinned entries first. Restoring an older app does not rewind your history. [Storage](#existing-tab-location-and-history) · [Undo an app update](#undo-an-update)
- **English-first, personally maintained.** There is no localization. [Issues and feedback](https://github.com/clozach/ClipEdge/issues) are welcome; report security problems privately, as [SECURITY.md](SECURITY.md) describes. A response or fix may take time or may not happen.
- **No complete independent code audit.** Use it with that limitation in mind.

The sections below are the operating manual.

## Install with ChatGPT / Codex

On the Mac that will run ClipEdge, use an assistant with local Terminal access and say:

> build https://github.com/clozach/ClipEdge

Read [AGENTS.md](AGENTS.md) for the agent's installation contract. A web-only chat cannot install software on your Mac. Run everything as the intended user, **without sudo**. This sets up that person's own app, settings and history.

**First prerequisite:** Apple's Command Line Tools. Check `xcrun --find swiftc`; if unavailable, run `xcode-select --install` and finish Apple's installer before continuing. No Homebrew, Node, `just`, paid Apple account or Xcode GUI is required.

Clone `https://github.com/clozach/ClipEdge.git` into a folder under your home directory (for example `~/Developer/ClipEdge`). From its root, install the latest release:

```sh
bash tools/install-release.sh
```

It downloads the release, checks its checksum and that the app is signed with a certificate (both come from GitHub, so this first install trusts GitHub), moves any previous ClipEdge to the Trash, installs `~/Applications/ClipEdge.app` and opens it; a failure restores the previous app. The release is signed and offers automatic updates when enabled, and compatible signing normally retains macOS permissions across updates (see [Updates](#updates)). If the latest release is not such a copy, the script changes nothing and exits with status 3; build from source instead.

## Build from source

A copy built from the public repository never contacts the network and changes only when you rebuild it. For later updates reuse the same clean checkout, preserving any local edits. From its root:

```sh
bash tools/update.sh
```

The update command:

1. Checks for a standalone, clean Git checkout with an upstream before touching the app.
2. Asks running ClipEdge instances to quit and save. It stops if a save dialog prevents quitting; it does not force-kill them.
3. Moves previous ClipEdge bundles in `~/Applications`, `/Applications`, and any running ClipEdge location to the Mac's Trash. Unrecognized bundles or insufficient permissions stop the update. A protected `/Applications` copy may need to be moved to Trash in Finder first.
4. Runs `git pull --ff-only`, compiles and signs, verifies the signature, and installs in `~/Applications/ClipEdge.app`.
5. Opens the new app. If pulling, building or installing fails, it restores the old bundles from Trash. It prints the rollback receipt and command. Do not empty Trash until the update is accepted.

For source downloaded as a ZIP, or a development checkout nested inside another repo, skip Git updating:

```sh
bash tools/build.sh
bash tools/install.sh
open "$HOME/Applications/ClipEdge.app"
```

That path builds before quitting/replacing the old app. It uses the same Trash/rollback transaction. Both paths install the app only; neither deletes or imports a user's clipboard/settings.

## Drawer controls

Settings is five groups, **Drawer**, **Sizes**, **Shortcuts**, **Magnets** and **Updates**, with every button in one quiet grey style. **Magnets** has a switch for cursor magnets and three pictures, **Copy**, **Drawer** and **Palette**, for where a held item may ride the pointer from; with one off, a copy just joins the history, or a pick goes straight onto the clipboard, with nothing held. Settings opens on the **Drawer** group. Its first row, **Edge**, is three small pictures, each playing its story when you point at it: **Tab** (the tab opens the drawer), **No tab** (the tab is hidden in both closed and open views, but hovering at its usual screen-edge position, the menu or the shortcut still opens the drawer) and **Off** (the drawer is off, while Clipboard History, ⌥⌘\, and Quick Look stay). Choosing Tab again restores the tab's saved position. The next row, **Opens on**, chooses **Touch**, **Pause** (a ring fills before it opens) or **Click**. The ⓘ beside a row's name opens a short note as soon as the pointer rests on it, or the keyboard reaches it.

**Show Clipboard / Hide Clipboard** is a display toggle. Its default global shortcut is **⌃⌥⌘Space** (Control–Option–Command–Space); record a different combination under Settings › _Shortcuts_ › **Drawer**. It stays open when the pointer moves away. A drawer you open Settings from, with its gear or by right-clicking its tab, also stays while Settings is open; once Settings closes, moving away closes it again. Press the command again to close. Esc steps out one level at a time: a held item (Quick Look's included), then selecting (every mark let go), then a search, then the drawer; with the keyboard in Quick Look's raw data, Esc first gives it back to the cards.

**Keys in the drawer.** While its cards hold the keyboard, single keys work as in Gmail: **0**–**3** show All, Text, Images and Colors, **/** puts the keyboard in the search with its text selected (⌘F too), **,** opens Settings as the gear does, keeping the drawer open while Settings is, **S** selects several cards (**A** all of them; the selection's panel beside the drawer copies, opens or deletes them, asking first), **I** turns Quick Look to the card's raw data, and **T** puts the keyboard in its text (again for the next; Page Up and Page Down scroll it). The keypad's 0–3 work too; a comma typed with ⇧ still opens Settings, as a slash does on layouts that type it with ⇧. With any other modifier (⇧0, ⌥F and the like) they are ordinary keys, and in the search every character is text. The Option–Command–\\ window keeps **⌘0**–**⌘3** and **⌘F**: its search always holds the keyboard there, so a bare 1 types a 1.

**Shortcut tips.** Buttons, tabs and the search show only their names. Rest the pointer on one, or hold **⌘** alone for a moment, and a small key cap appears beside each control with its whole shortcut (*S*, */*, *⌘S*, *⌥⌘A*): above it where there is room, otherwise below, inside the search field's end, or to one side, never over words or another control; let ⌘ go and they disappear. The tips float over the window and never move anything. While ⌘ is held, a key that works without it (the drawer's **S**, **/**, **0**–**3**, Space and the like) does nothing, so let ⌘ go before pressing it. Running hints (the footer's line, the deletion question, Quick Look's arrows) keep their keys in darker caps beside the words, so *Images* [2] never reads as two images. VoiceOver still hears each control's shortcut with its name.

**Changing where tips go.** Each tip is placed by a *magnet frame*: the box around its control, with 4 corners and 12 edge thirds that are each allowed or off, tried in a numbered order. Buttons, tile pins, search fields and tab bars each have one frame, and a single shortcut can override its kind. With a ClipEdge window in front, **⇧⌥F** opens the frame editor on the control under the pointer (or the one with the keyboard; **Tab** moves to the next one). Click a corner or edge third to turn it on or off, drag a side to grow or shrink the frame, drag a corner circle to move the corner places along their diagonal, and drag one order number onto another to swap them. The panel's buttons show their keys as tips: **1** all places, **2** one corner, **3** left and right, **4** no corners, **0** back to ClipEdge's own placement, **D** the default order, **⇧R** makes this control's changes its kind's frame, **⇧X** resets this control to its kind, **⌘Z**/**⇧⌘Z** undo and redo, **Esc** or ⇧⌥F closes it. Changes apply at once and are kept on this Mac; nothing moves until you edit, because the built-in frames reproduce the places above. The search's place inside its own field has no slot in the frame and stays where it was in the order, after the bottom-right place. Cursor magnets, which follow the pointer and have no control to frame, are not affected. ⇧⌥F no longer types *Ï* into ClipEdge's searches. While a Settings shortcut box is recording, ⇧⌥F goes to that box instead, so it can still be recorded as a global shortcut.

**Width and sliding.** Drag the drawer's free edge (the inner edge of a drawer at a side; either side edge of one at the top, which widens both ways) to make it wider or narrower. The width is kept with the tab's position, between what the drawer's contents need and 90% of the screen; a narrow drawer puts Select at the end of the count line. Drag the tab across its wall to pull the drawer open or push it shut by hand: let go and it finishes the way you flicked it, or, moving slowly, the way it was more than halfway to going. A drag along the wall still moves the tab, to another edge too.

Opening by hover or clicking the visible tab keeps the usual close grace, also while Settings is open; when a drawer opened over Settings closes, Settings gets the keyboard back. With **No tab**, Pause still waits; a saved **Click** dims and the edge opens on touch until the tab returns. Both directions slide over 300 ms, keeping the contents full-size; macOS **Reduce Motion** skips the slide. Settings changes apply immediately, stay open for comparison, and persist across relaunch. Each shortcut's ↺ puts back its default (and dims once it has); choosing **Tab** restores the tab. A shortcut that can't be used says so in place of its row's name, such as _Taken by Quick Look_. Settings scrolls on smaller displays.

Settings' seven number fields work alike: in **Drawer**, **Pause** (0–2 s, used only when it opens on Pause; dimmed otherwise), **Close delay** (0–3 s), and how long **Slide in** and **Slide out** each take (0–1500 ms; 0 is at once; the default, 300 ms, is the slide described above), and under **Sizes**, **Text** (70–175%: every ClipEdge window and panel draws its words, symbols and spacing that much larger, Settings included; the drawer keeps its width and lays out within it), **Thumbnails** (30–190%: the picture at the start of a row, when it is a shrunk-down copy of the original, such as a copied picture or a file's preview; the row grows once the picture needs more. Icons for text, links, file types and app data keep their size until thumbnails are 1.6 times as large, then grow two-thirds as fast) and **Preview** (50–200%: Quick Look beside the drawer and at the pointer). Below them, **Palette size and place** is a picture of the window easing home: press it to put the ⌥⌘\ window back to its default size, centred; it dims while there is nothing to reset. 100% Text size draws as large as 115% did before, and 100% Thumbnail size as 160%; sizes you had saved are converted once, so nothing changes size. Each slide starts and stops softly; a slide already under way keeps the duration it started with. A dimmed field (the pause unless it opens on Pause, both delays while the drawer is off) takes no drag, typing or undo, Tab passes it, and pointing at it says why it is dimmed. **Gestures:** drag a field's handle left or right to scrub (one step per point of drag, from the first press even while another window has the keyboard; the drawer takes each value as you drag, and letting go makes the drag one undo step); click or Tab into the number and its text is selected (letters are stripped, so `300ms` reads as 300 and `0.35s` as 0.35, and in a delay a comma is the point, so `0,5` reads as 0.5; Return keeps it and selects it again, Esc puts the old number back and leaves the field; leaving any other way keeps what was typed: Tab, a press anywhere else in Settings (another field's handle and Reset included), another window taking the keyboard (the number stays selected), or closing Settings); ↑/↓ nudge the kept number by one step (10 ms, 0.05 s for a delay, 5% for a size) and ⇧↑/⇧↓ by ten, dropping any number typed but not kept, with presses within a second counting as one undo step; **Reset** (the ↺ at the end of the _Sizes_ title, ⌥⌘R) returns all seven to their defaults (0.35 s, 0.5 s, 300 ms, 300 ms, and 100% for each size), undoable field by field. Hovering or focusing a field shows **↺** 9 points above its top-right corner once there is something to undo, and **↻** just left of it once something was undone (their ⌘Z and ⇧⌘Z show as shortcut tips); each keeps its place whether the other shows, and neither moves anything. The chords work on the field with the keyboard, and while one has it, only its magnets show; with no field holding the keyboard, they work on the hovered field. With a typed number not yet kept, the chords and the magnets undo and redo the typing first. ⌘A, ⌘C, ⌘X and ⌘V work in the fields as in the search. Esc with no field or recorder holding the keyboard closes Settings; a held Esc's repeats do not. Undo history lives in memory; only the current values persist. The chords for Reset, undo and redo are fixed; Settings cannot reassign them. The global history-window and plain-text-paste shortcuts are also fixed. The drawer toggle and Quick Look shortcuts are configurable.

## Updates

**A released copy** (installed by `tools/install-release.sh`, or downloaded from Releases) can keep itself up to date when you opt in:

- **Settings → Updates**, the last group, holds the choice: enable automatic updates or keep updates manual. After choosing, the same visible switch turns automatic checking, downloading and idle installation on or off. A manual check and current status sit beside it; the actual version and build sit under the Updates group. Every copy also shows its version in small grey type at the bottom right of the drawer and of Clipboard History. The menu’s **Updates** controls use the same saved choice. No automatic update request runs before explicit consent.
- On first launch a released copy also asks once: _Keep ClipEdge up to date automatically?_ The small window does not take the keyboard, so typing elsewhere cannot answer it. Choosing in Settings dismisses that question too. The answer has no expiry.
- With updates on, ClipEdge checks GitHub once a day for the latest release; failed checks retry after an hour. Requests include the ClipEdge version and ordinary network metadata, but no clipboard content or analytics. A newer release is downloaded, and macOS checks that it is the same app signed by the same developer as the running copy. From the first release built with the publisher's signing key, ClipEdge also checks the release's publisher signature before opening the download: the signed description must name ClipEdge, the new version, and the download's exact size and SHA-256, so an unsigned or altered release is refused. Copies without that key, including every earlier release, rely on the developer signature alone. A download that fails either check, or that is not newer, is discarded and never opened.
- The update installs when ClipEdge is not in use: nothing held, no ClipEdge window open, and the keyboard and mouse still for two minutes. ClipEdge saves the history, swaps itself and reopens. The previous version goes to the Trash.
- Compatible signing normally preserves Accessibility and Input Monitoring approvals across updates. If macOS asks again, approve the installed app deliberately.
- **Updates** in the menu also offers _Check for Updates Now_, _What's New_ (the release notes) and _Go Back_ to the previous version while it is still in the Trash. Going back turns automatic updates off, so the older version stays.
- With automatic updates off, a downloaded update also offers _Copy Review Prompt_. It copies a question for an AI assistant that names both versions, the release page, a link to the changes between them and whether the publisher's signature was checked, and asks for an answer that starts with *Install* or *Do not install*.

**A copy built from source** has no update feed and never updates itself. An ordinary public source build makes no network requests. Its **Updates** menu says so and links to the release.

The canonical **maintainer copy keeps Publish and unpublished changes**: public releases cannot replace it, even if automatic updates were enabled before this protection. Its Settings and Updates menu explain that rebuilding updates this copy; the Settings switch and check button are disabled. Saved update consent is retained for a later released copy, and an old Go Back receipt cannot replace the maintainer copy. To update it, build and install from the canonical source. Maintainer copies built from version **2.3.5** source on include this protection.

## Search and previews

Search works within All, Text, Images or Colors. The result count shows the active query, and an empty search result repeats it. In Clipboard History, **↑/↓** choose a copy; **←/→** choose too while the search is empty, and move the caret through the search once it has text. Switching to another tab or toggling Pins only clears the query. It matches text, item titles, copy times and text recognized in images by Apple Vision on your Mac. Files can also contribute text already indexed by Spotlight. Image recognition runs in the background; a newly copied picture may take a moment to become searchable. Web links are not fetched for previews.

**Colors.** Copy a hex value such as `#abc` or `705447`, an RGB(A) value, or an HSL(A) value. Press **⌘3** in Clipboard History or **3** on the drawer’s cards to see the swatches. The history grid spans the results area. Use **←/→** across a row and **↑/↓** between rows; once the search has text, **←/→** move the caret in it instead. Each swatch shows its hex value at the lower right, including alpha when translucent. Search accepts the displayed hex as well as the copied text. Copy and Paste keep the original value.

**Files and app data.** All includes Finder items, Figma layers, Keynote slides and other app-specific clipboard formats. ClipEdge keeps an entry's captured formats together, names recognized data, and uses any picture it carries as a preview. Whether another app accepts a format depends on that app. A file entry points to the original file; moving or deleting that file can make it unavailable.

**Read a PDF in Clipboard History.** Select a single PDF copied in Finder. The Palette opens a scrollable grid of pages. Click a thumbnail to read that page, or click **Enlarge** for the outlined page. **Grid** returns to the same selection. **⇧⌘E** switches views. Use the page arrows or Page Up and Page Down in either view. Click **Find in PDF** or press **⇧⌘F**. The grid dims pages without matches. Return and Shift-Return move between matches while you type there. **⌘G** and **⇧⌘G** work anywhere on that card. **⌘F** returns to clipboard search. Search reads embedded text, so image-only scans need OCR first. Locked, missing or unreadable files and groups of files keep the usual file card.

**Quick Look in the Palette.** Open Clipboard History (⌥⌘\\), choose a picture in Images, then press **⌃⌥Space** or your Quick Look shortcut. It opens the same Quick Look panel Finder uses, so you can drag and resize it, Share the file, open it in its app, see a PDF's pages down the side or a zip's name, size and date. Quick Look takes the keyboard and stays open while you browse. Space, Escape or the shortcut closes the preview and returns the keyboard to the Palette. Reopening shows the same selection. Arrows move through the current tab, search and pinned filter without picking anything up or changing your clipboard. If nothing matches, nothing opens.

Quick Look sizes and places itself as it does in Finder. If it would open off the screen, ClipEdge centres it there. The Palette’s size and the Preview setting don’t change it.

Quick Look uses the previewers already installed on your Mac. Declared rich text, JSON, Markdown, CSV, XML and other formats are handed to those previewers as typed files. ClipEdge has no separate extension marketplace. A Figma layer may show its file name, layer count and link rather than a rendered design; *Copy as PNG* in Figma supplies a picture.

**Pins.** Hover over any row or swatch and click the top-center 📌 to keep it. Only the row under the pointer shows one, even while the list scrolls beneath a still pointer. Click **Pins only** or press **⌘P** to see pins in the current tab. Hover over a pushpin there to unpin it or click **🔥** to move it into the urgent group. Drag urgent pins into the order you want. The other pins follow in alphabetical order. From the keyboard, **⌥⌘P** pins or unpins the selected item, and **⌃⌘P** changes its urgency in Pins only. Pins survive automatic cleanup and reopening the app. Deleting a pin or clearing history removes it.

**Move or resize Clipboard History.** Drag the empty background beside the header controls to move it, or any edge or corner to resize it. The list keeps its width while the card beside it takes the extra room (a narrower window narrows the list a little, down to what the header and a readable card need), and the list and card take any extra height. ClipEdge remembers the display, position and size when you reopen the window, and Text size still zooms the whole window. Settings › Sizes › **Palette size and place** puts it back to its default size, centred.

## Copying and pasting

In the history window, **Return** reuses the selected item's saved clipboard formats and pastes into the app you were using. **Control–Command–Return** pastes its plain-text representation. **Control–Command–V** does the same for the current clipboard without opening ClipEdge. Plain text means words for text, paths for files, and for a picture the text Apple Vision recognized in it, or its descriptive facts when it has none. A picture copied a moment ago waits up to three seconds for that recognition, so a screenshot pasted this way gives its words.

**Select** lets you mark several items and **Copy as text** or **Paste as text**, joining their plain-text representations with newlines in the order shown. It does not combine arbitrary rich objects into one rich paste. Selection also offers opening in Preview and confirmed deletion.

**I** in the drawer or **Command–I** in the window turns the preview over to the saved formats. You can inspect and copy an individual format. The display limits each text view to 64 KB and each binary preview to 512 bytes; its Copy action takes the full format (decoded text is copied as plain text).

**Other apps can see that a magnet is held.** While an item rides the pointer, ClipEdge announces it on the distributed notification `local.codex.ClipEdge.magnet` with three fields: `state` (`held` or `released`), `kind` (`pickedUp`, `copied` or `previewed`) and the clipboard's `changeCount`. The announcement carries no content. Posting `local.codex.ClipEdge.magnet.query` makes ClipEdge announce again; posting `local.codex.ClipEdge.magnet.consume` with that `changeCount` drops the magnet, keeping the item on the clipboard, but only while the clipboard is still the magnet's. Tinycast uses this so its launcher shortcut sends a held item to another app.

## Privacy and storage

ClipEdge stores clipboard history locally and does not upload it. There is no account, analytics service or sync. Copies marked concealed or transient by the source app are skipped. Apps that do not mark a secret can still have it recorded: do not treat clipboard history as a password vault.

**History is not encrypted by ClipEdge.** Its saved text, pictures and app data can be read by someone or software with access to your user files, and may appear in your backups. You can delete entries or clear history, but ClipEdge cannot erase copies in backups, original files, or other apps' caches.

Public source builds make no network requests of their own. Released builds contact GitHub for [updates](#updates) when you enable automatic checks or ask for a manual check. Opening a copied link or sending an item to another app follows that app's behavior. The canonical maintainer build additionally checks publication status.

## Existing tab location and history

Updates retain **`local.codex.ClipEdge`** as the bundle identifier and **`ClipEdgeTabPlacement`** as the saved preference key. The original supplied app and the imported source use this identity; the original source and current app use the same placement schema (edge, center fraction, length and display ID). Replacing an `.app` does not remove these per-user preferences.

- Settings/tab position: `~/Library/Preferences/local.codex.ClipEdge.plist` (managed by macOS preferences).
- History: `~/Library/Application Support/ClipEdge/History.store/` (an index, then each item's formats in its own folder, and the text read from its pictures). A history saved before 2026-10-16 was one file, `History.plist`; the first launch of a newer ClipEdge copies it into the store and leaves the file as it was, so an older ClipEdge still opens it. Once you are happy with the newer one, you can move `History.plist` to the Trash.
- How much: a budget based on 1% of the free space on that disk (refreshed as copies arrive, at most once a minute), with a target ceiling of 20,000 entries. Cleanup removes the oldest unpinned entries first. Pins and the newest copy stay even when they exceed either limit. When 1% of free space is under 1 GB, a 💾⚠️ appears before the item count in the drawer and the Option–Command–\\ window; rest the pointer on it for the disk as one bar: *Used*, *ClipEdge* and *Free*, each with its size and percent. Resting the pointer on the item count shows the same bar, without the warning, whatever the free space.
- Missing/rearranged display: the app chooses an available display and clamps the tab to its usable area. Exact screen coordinates can therefore change with display configuration.

Before an update, note the visible tab's edge/location. After it opens, compare. **Do not run `defaults delete`, copy another person's preferences/history, or delete Application Support to troubleshoot installation.** If an older app has a different bundle identifier or schema, stop and inspect its settings before migration; do not promise preservation by name alone.

## First launch on this Mac

macOS permissions belong to this user and this app's signature, not to the source repository. Compatible signing normally keeps approvals across release updates. A copy built without a certificate gets a new signature with every build.

1. In System Settings → Privacy & Security, grant ClipEdge **Accessibility** and **Input Monitoring** when requested for paste detection/delivery. Quit/reopen after changing grants. Permission prompts cannot be approved by a README or copied from another Mac. Moving from an ad-hoc local build to the signed release may require reapproval. If macOS requests it or input stops working, remove the old ClipEdge entry (−) in both lists, approve the installed copy, then reopen it.
2. If a locally built update stops receiving input, remove/re-add the installed ClipEdge in those permission lists. A stable signing certificate can reduce repeated approvals; `CLIPEDGE_SIGN_IDENTITY` selects a local code-signing identity. The build otherwise selects a sole valid identity, or warns and uses ad-hoc signing.
3. Copy harmless test text. Check history, All/Text/Images/Colors search, and **Control–Option–Space** for Quick Look. In the drawer, Space toggles preview and arrows follow the visible tab/search results. While an item follows the pointer, Command-click an empty editable document to paste it there; a plain click keeps holding the item, and Command-click on a link or list row keeps its usual meaning. Accessibility policy tests do not substitute for this physical check. Then press **Option–Command–\\** in any app: the history window opens with an empty search and the newest item selected (the drawer, too, opens with an empty search, on the tab it had unless something copied since it last opened would be hidden there; then on All). Type to search; the same shortcut or the arrow keys choose; Command–0 to 3 show All, Text, Images or Colors. Return pastes into the app you were in, Control–Command–Return pastes plain text, Command–C picks the item up without pasting, Command–O opens it in Preview, Tab offers apps to send the item to (Left Arrow goes back), Command–Delete twice deletes the item for good (holding it down counts as one press). Command–S selects several (Return or a click marks each, Shift–Command–A all of them), and the selection's panel copies, pastes, opens or deletes them, asking first; selecting all and deleting, or using the menu bar's Clear History, can remove the whole history. Command–I turns the card over to its raw data, where Command–T moves the keyboard from text to text (the arrows move in it, with Shift they select) and Page Up and Page Down scroll. Escape steps out one level at a time: a waiting delete, the raw data's text, the turned card, selecting, the search, then the window. **Control–Command–V** pastes the clipboard as plain text with no ClipEdge window open.
4. In Figma in Chrome, copy a layer: ClipEdge titles it "1 Figma layer from" its file and explains it. Paste it back into Figma with Return or Command–V; Control–Command–V pastes a link to the layer instead. Copy a text layer: ClipEdge titles it by its words, lists it under Text and All, and Control–Command–V pastes its words. Copy a slide in Keynote (or anything from an app with its own clipboard format): ClipEdge shows its picture, names the app among its facts ("iWork data · 3 formats"), lists it under Images and All, and its card lists every format; a copy without a picture reads "iWork data" with a box symbol. Return pastes it back into Keynote unchanged.
5. In Clipboard History, type a word that matches several copies, press **↓**, then **←**, then a letter: the letter goes in before the word's last letter and the selected copy stays. Empty the search and **←/→** choose copies again. In either search, type a word, press **Command–A**, then type another: the word is replaced. Command–X cuts the selected search text, Command–V pastes text into the search, Command–Z undoes and Shift–Command–Z redoes. In the drawer's search, Command–C copies the selected text; in the history window, Command–C keeps its clipboard-item pickup action.
6. Confirm the tab remains where it was. Choose **Open at Login** in the ClipEdge menu if wanted. Optional Dock pin: `xcrun swift tools/pin-dock.swift`. The app runs outside Command-Tab; its Dock pin is a launch target.

Verify package integrity with:

```sh
codesign --verify --strict "$HOME/Applications/ClipEdge.app"
```

A valid signature is not a claim of Apple notarization or granted permissions. Report the installed app version and release tag, signing mode and any remaining first-launch steps. For a source build, also report its source commit (`git rev-parse --short HEAD`); a release installer's checkout commit does not identify the downloaded app.

## Undo an update

The command printed at installation uses a private `.build/install-…json` or `.build/update-…json` receipt:

```sh
.build/installer restore "/full/path/to/the/printed/receipt.json"
```

It quits ClipEdge, moves the new app to Trash and restores prior bundles to their original locations without overwriting another file. Then open the restored app. Keep the receipt and Trash contents until satisfied. If the command is interrupted or a restore destination is occupied, use the receipt's `original`/`trashed` paths to finish the restore in Finder. Old app restoration does not rewind subsequent history changes.

## Binary downloads and publication

Created by **Chris Lozac'h** (<clozach@gmail.com>), with direction through prompting, a personal knowledge vault and development tooling, assisted by ChatGPT.app and Claude.app. Code and the bundled icon are released under the [MIT License](LICENSE). See [icon provenance](Resources/README.md).

[The latest release](https://github.com/clozach/ClipEdge/releases/latest) is a universal ZIP for Apple Silicon and Intel with a `SHA256SUMS` file. `bash tools/install-release.sh` checks the checksum and that the app is signed with a certificate before installing; both come from this GitHub release, so a first install trusts GitHub. This scripted download does not carry the browser quarantine mark; it does not turn off Gatekeeper or notarize the app.

To install a ZIP downloaded in a browser by hand: quit ClipEdge using its menu, move the previous `.app` to Trash, unzip the download, and move `ClipEdge.app` into your own `~/Applications` folder. The release is signed but **not notarized**, so macOS blocks a browser download at first launch; allow it under Privacy & Security → Open Anyway only for a release you trust. Do not disable Gatekeeper/SIP or recursively strip quarantine. Leave Library preferences/history in place; keep the old app in Trash until the new one works.

`bash tools/release.sh` prepares that ZIP and checksum under `.build/releases/`, signed with the maintainer's certificate and a signing timestamp, and carrying the update feed. It refuses to build an unsigned release: such a copy cannot meet the signed-update contract, and ad-hoc builds can require permission reapproval after rebuilding. [CHANGES.md](CHANGES.md) holds the notes each release publishes; `VERSION` holds the version number.

Releases are built locally and uploaded to GitHub. This project does not provision a paid service or signing certificate automatically. See [Apple’s membership options](https://developer.apple.com/support/compare-memberships/) for Developer ID signing and notarization.

## Development

```sh
bash tools/test.sh          # native fixture regression checks
bash tools/test-search-editing.sh # quit ClipEdge first; real panel events, fixture captures, clipboard returned
bash tools/test-install.sh  # isolated install, failure and rollback checks
bash tools/test-update.sh   # local Git + mocked app update/failure checks
bash tools/test-self-update.sh  # a stand-in app updates itself, reopens and goes back (needs a signing certificate)
bash tools/build.sh         # current architecture; macOS 14 deployment target
```

`just build/test/install/run/demo/watch` are optional conveniences. Only the watcher requires Node. Fixture/demo use must begin with normal ClipEdge quit: the app has one global shortcut/preview directory. `--demo` uses a named clipboard and disables cross-app delivery; `--demo-web-copies` adds made-up browser copies (Figma layers, HTML-only and rich text); `--demo-sample-history` shows a throwaway copy of your [sample history](#sample-history) in place of the invented fixtures. Tests use invented copies only. Public screenshots use invented copies only; your own curated sample is for private captures. [README demo provenance and recording recipe](docs/demo/README.md) document the fictional history and native capture.

`tools/export-source.sh NEW_DESTINATION` copies an allowlist of portable code/tests/tooling for publication. It includes the README, its fictional demo assets, their portable capture recipe and the contributor checklist. It excludes private development history, evidence, machine-specific capture recipes, build products and the old Finder-icon backup. The public repository is a distribution snapshot exported from the maintainer’s canonical development source. Upstream contributions are reconciled there before the next release; avoid independent, divergent edits. Every source change includes a README review under [AGENTS.md](AGENTS.md#readme-review-on-every-source-change), updating affected claims and media in the same change or recording why no documentation change is needed.

## Sample history

A second history for screenshots, decks and videos, so they show copies you chose rather than whatever you copied last.

- **Switch.** Hold Option in the ClipEdge menu bar menu and choose **Use Sample History** (it stands in for *Save History Now*). The menu bar icon becomes theater masks and the menu's first item reads *Showing Sample History · Use Real History*. The choice survives relaunch.
- **First switch seeds it.** Up to six passages of text (six words or more), four Figma copies, four links and four pictures from your own history, newest first. Files and app data stay out. If a kind is missing from your retained history, the sample starts without it.
- **Edit it by using it.** While the sample shows, a copy joins it and a delete removes it, and both are saved. Your own history is saved on the way in and not touched until you switch back; copies made meanwhile land in the sample only.
- **Add from your own history.** In your own history, hold Option: *Clear History* becomes **Add “…” to Sample History**, naming the newest item. It reads *“…” Is in Sample History* once it is there.
- **Reorder from Terminal.** With ClipEdge on your own history (it refuses otherwise, since a running sample would save over the edit):

```sh
ClipEdge=~/Applications/ClipEdge.app/Contents/MacOS/ClipEdge
$ClipEdge --sample-history list          # numbered, 1 at the top
$ClipEdge --sample-history move 5 1      # entry 5 to the top
$ClipEdge --sample-history remove 3      # the previous file goes to the Trash
$ClipEdge --sample-history seed --replace  # start over; the old sample goes to the Trash
```

It lives at `~/Library/Application Support/ClipEdge/Sample/History.store/`, beside your own history, with the same permissions; it keeps its own 50 items, whatever the disk's space. It holds real clipboard content, so it never belongs in a repository; the source export cannot reach it.

## Maintainer publication

The canonical development checkout can build a **maintainer copy**. Its drawer and history window show a bright pink **Publish…** button (**⇧⌘P**), naming the version it would publish (for example **Publish 2.3.5…**), when the running app differs from the latest published app. It compares the app’s code, resources and build recipe, so reusing a version number does not hide unpublished work. Ordinary public builds and released copies have no publishing capability.

Clicking Publish (or pressing Shift–Command–P in either view) freezes the matching source, runs the automated regression/install/update checks, and builds a signed universal release once. The review shows the proposed version and release notes. **Cancel** is the default; **Command–Return** explicitly publishes the reviewed candidate. Publication reuses those frozen bytes, checks that the previous public release has not changed, and checks the published result before hiding the button. Preparing and cancelling leaves a candidate available for review. After a restart the helper can reuse it when its content, notes, version and prior-release baseline still match. A failed publication can retry that same candidate.

A gray **Check release** control means the comparison is unavailable, for example while offline. **Rebuild** means the editable source no longer matches this running copy. Clicking it (or ⇧⌘P) runs `tools/build.sh` while the button reads **Rebuilding…**. If the new build matches the source, ClipEdge quits, `tools/reinstall.sh` installs that build and reopens it, and the button offers **Publish…**. A failed build or a mismatch leaves the running copy alone and shows the reason; the log is `.build/publisher/rebuild.log`. From Terminal, `bash tools/build.sh && bash tools/install.sh` does the same. Status refreshes on launch, on opening either view (with a one-minute cache), and every five minutes. A hidden control does not prove another Mac has installed the release. Local and release version labels can differ (for example 2.3 and 2.3.1) while the app contents match.

While preparing or publishing, the button fills as the helper finishes each step. The helper appends one JSON line per step to a progress file the app names with `--progress-file`; the pace between lines comes from the step durations of recent runs, kept in `.build/publisher/telemetry.json`. The tooltip names the current step. A step that keeps printing output counts as progress. The app stops the helper when it has shown no progress for 10 minutes, or after 1 hour in total, and its alert names the step: a stopped preparation published nothing, and a stopped publication is unverified, so check the latest release before trying again. Every helper failure alert ends with the status command to paste into Terminal, already filled in: `/bin/bash '<checkout>/tools/publisher.sh' status --running-fingerprint <fingerprint>`.

A pull request merged on GitHub can leave public `main` ahead of the latest release. Apply the same change to this canonical source and rebuild; preparation and publication accept public commits whose changes the candidate already contains, and stop with the commits named when it does not. The release commit is added on top of public `main`, keeping the contributor's commit.

Local builds, private commits and pushes do not publish. Release notes come from `CHANGES.md`’s `Unreleased` section or the chosen next-version section; the next patch version is selected when necessary. The maintainer helper lives only in the canonical checkout and requires GitHub CLI access, Git and the compatible signing certificate. Public exports exclude the helper.

For command-line use, `bash tools/publisher.sh status --running-fingerprint <installed-content-fingerprint>` checks status; `rebuild` with the same argument builds, checks and hands over to the reinstall; `prepare` with the same argument creates a candidate and returns its review fields. Publication requires the returned candidate ID, content fingerprint, archive SHA-256, complete receipt SHA-256 and explicit `--approve`. The former bare `publish-release.sh --publish` command refuses to rebuild and publish implicitly. No approval means no release.

## Maintainer: Ask for a preview

From the Palette or a selected drawer tile, press **⌥⌘A** to open **Ask for a preview** in a separate, resizable window. The Palette footer also has an Ask button. Each window keeps the item you started with. Open the Palette again with **⌥⌘\\**, choose another clip and press **Return** to paste at the caret. Ordinary **⌘V** works too. Reopening Ask for the same item brings its window forward. Closing the window discards an unsent draft.

Use **Return** for a paragraph, select words to format them with theditor, or type a list. **Attach…** (⌥⌘A inside the draft), drop or paste files and pictures. Use **×** to remove a file. The attachment tray accepts up to 32 MiB in total. **🤖 ⌘⏎** writes the brief. The vault receives your prompt as Markdown, files you add and a description of the original item’s formats and sizes. Its contents are included only if you add them yourself. Keep private material out of prompts and attachments. The request folder follows the vault’s usual backup rules.

The maintainer build writes `projects/clipedge-preview-<name>/AGENTS.md` as a parked project. An empty prompt uses the default request. Later requests append to an open brief or start a dated sibling after completion or abandonment. Each submission’s files have their own folder and relative links. **Open in Obsidian ⌘⏎** opens the result. **Copy prompt ⌥⌘C** copies the text with links, without copying file bytes or adding it to history. If writing fails, the draft remains editable. Ordinary builds and public releases omit this feature.

### Keyboard layouts and row details

Search editing (Command–A/C/X/V/Z and Shift–Command–Z), Ask’s Option–Command–C and Publish’s Shift–Command–P use the shared layout-aware matcher. Latin layouts follow their letters; non-Latin layouts use the corresponding key positions. VoiceOver hears the names of the drawer’s shortcuts, Publish’s chord and preview arrows. Rest the pointer on a compact history row to read its complete text, facts and paths without entering Select. Small-magnet captions have transparent backgrounds.
