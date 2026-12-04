# Grabbit

<a href="https://getgrabbit.app">![getgrabbit.app](./og-image.png)</a>

A lightweight macOS screenshot and annotation tool that lives in your menu bar. Trigger a capture with a global hotkey, draw a selection, then annotate and export — all without touching the Dock.

![macOS](https://img.shields.io/badge/macOS-13%2B-blue) ![Swift](https://img.shields.io/badge/Swift-5.9-orange)

## Sponsor

If you find this app helpful, please consider buying me a coffee ☕️❤️!

[!["Buy Me A Coffee"](https://www.buymeacoffee.com/assets/img/custom_images/orange_img.png)](https://www.buymeacoffee.com/toddraymont)

## Features

- **Global hotkey capture** — press the shortcut (default ⌥⇧P) from any app to start a region screenshot
- **Scrolling Capture** — capture a long page or list by scrolling through it; Grabbit joins the pieces into one tall image
- **Quick Capture** — a second hotkey (default ⌥P) captures a region and copies it straight to the clipboard without opening the editor; sends a system notification on copy
- **Region selection** — drag to select any area of the screen on a full-screen overlay
- **File menu** — Open… (⌘O), New from Clipboard (⌘N), Close Image (⌘W), Save (⌘S), and Save As… (⌘⇧S); supports PNG, JPEG, TIFF, BMP, GIF, HEIC, and WebP
- **Annotation tools**
  - Arrows — click-drag to draw; drag the tail or tip handle to reposition either end; drag the square middle handle to bend the arrow into a curve; drag the body to move; choose the start head, line (solid, dotted, dashed, dash-dot) and end head; recent styles appear as swatches
  - Text — click to place, double-click to edit inline; configurable font, size, color, and outline; recently used styles one click away, with pinning
  - Balloon — speech / callout balloons (rectangle, rounded or round) with centred text and any number of draggable tails; configurable font, size, colour, border, fill and opacity; recently used styles one click away, with pinning
  - Shapes — rectangle, circle, rounded rectangle (adjustable corner radius) with configurable border and fill; recently used styles one click away, with pinning
  - Blur / Pixelate — draw a rectangle to obscure any region; choose Gaussian Blur or Pixelate style; intensity slider 1–100
  - Fill — paint bucket: click to fill an area of the picture with a colour; adjustable tolerance, optional global fill, recently used fills one click away
  - Highlight — draw a semi-transparent color band over any region; configurable color and opacity
  - Spotlight — draw a window that stays bright while the surrounding image is dimmed; supports rectangle, circle, and rounded rectangle shapes; configurable overlay color and opacity; multiple spotlights can be placed without masking each other
  - Step — click to place auto-numbered circular badges for step-by-step instructions; configurable diameter, fill color, and text color; select a badge to edit its number
  - Extract Text (OCR) — drag a region to extract text using Vision; results appear in a sheet that lets you copy the recognized text to the clipboard
- **Image editing**
  - Crop — drag handles to define a crop region, then press Return to apply
  - Canvas — drag the small square handles just outside the image to add transparent space (outward) or crop (inward); dropping a selection or layer past the edge grows the canvas to fit it
  - Resize — enter target dimensions in a dialog to resize the image
- **Selection, copy & paste layers** — select an area of the screenshot and copy it, or paste it back as a movable, resizable image layer; ⇧/⌘-click to select several annotations and flatten them into one layer or into the screenshot
- **Layer arrangement** — right-click any annotation to Bring to Front, Bring Forward, Send Backward, or Send to Back; z-order is respected in both the preview and the exported image
- **Clicking to select** — click any annotation in no-tool mode to automatically activate the correct tool and select that annotation
- **Image effects** — optional border and drop shadow (offset, blur, opacity)
- **Zoom** — 0.1× to 8× magnification with +/− buttons, **⌘+** / **⌘−** (View menu), or pinch gesture
- **Export** — Save As PNG/JPEG/TIFF, or copy to clipboard (⌘C)
- **Persistent preferences** — all tool settings and hotkeys are saved across launches
- **Two configurable shortcuts** — change the capture hotkey and the quick-capture hotkey independently in Settings

---

## Installation

Pre-built binaries are attached to each [GitHub Release](https://github.com/recursivecodes/grabbit/releases).

1. Download **Grabbit.zip** from the latest release and unzip it.
2. Move **Grabbit.app** to your `/Applications` folder.
3. **Remove the quarantine attribute.** Because Grabbit is unsigned, macOS Gatekeeper will block it on first launch. Run this once in Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Grabbit.app
   ```
4. Open Grabbit from `/Applications` or Spotlight.

> macOS will still ask for **Screen Recording** permission on first launch — this is required for the capture to work. You can also grant it manually in **System Settings → Privacy & Security → Screen Recording**.

---

## Requirements

- macOS 13 Ventura or later
- Xcode command-line tools (`xcode-select --install`) — for building from source only
- Screen Recording permission (the app will prompt on first launch)

---

## Building from source

```bash
bash build.sh
```

This compiles all Swift sources, generates the app icon, and produces `build/Grabbit.app`.

To run immediately after building:

```bash
open build/Grabbit.app
```

The build script uses `swiftc` directly — no Xcode project or Swift Package Manager required.

### Testing

```bash
make test
```

This runs two sets of tests:

- **App logic** (`Tests/GrabbitTests`, [Swift Testing](https://developer.apple.com/documentation/testing)): saving and autosave, the `.grabbit` sidecar format (including sidecars from older versions), copying and pasting regions and annotations, cut, undo, and the library folder on disk. `Package.swift` exists only for this: it compiles the app's sources, minus `main.swift`, as a library the tests import. Run one suite with `swift test --filter Saving`.
- **Release scripts** (`Tests/scripts`, Python `unittest`): the version bump from commit types and the release notes, feed and download page.

The tests run on every push to `mine` and on pull requests (`.github/workflows/test.yml`), along with a full `build.sh` build, and `make release` won't release if they fail. They need full Xcode (the Command Line Tools alone don't include the test frameworks).

### Local code signing (recommended)

Without a code signing certificate, macOS TCC will prompt you for Screen Recording permission on **every new build** because it tracks permission by binary identity, which changes each time you compile.

To fix this, create a local self-signed certificate once. macOS will then recognise the same identity across all future builds and the permission prompt won't reappear.

**One-time setup:**

1. Open **Keychain Access** (Applications → Utilities → Keychain Access)
2. From the menu: **Keychain Access → Certificate Assistant → Create a Certificate…**
3. Fill in the fields:
   - **Name:** `Grabbit Dev` (must match exactly)
   - **Identity Type:** Self Signed Root
   - **Certificate Type:** Code Signing
4. Click **Create**, then **Done**

That's it. The build script will automatically find and use the certificate on every subsequent build. Grant Screen Recording permission once after the first signed build and it will persist.

### Releasing

Releases are signed with a Developer ID certificate, notarized by Apple, and published to an S3 bucket behind CloudFront, with a download page and an update feed. Running copies check the feed at launch and every 6 hours, and show **Update Available** in the menu bar menu when there's a newer version.

**One-time setup**

1. Install a **Developer ID Application** certificate in your keychain (Xcode → Settings → Accounts → Manage Certificates → + → Developer ID Application).
2. `make setup`, then edit `release.local.env` (git-ignored): set `SIGN_IDENTITY` to the certificate's name as `security find-identity -v -p codesigning` shows it, and `AWS_PROFILE`.
3. `make notary-setup` stores notarization credentials in your keychain. It asks for your Apple ID, Team ID and an app-specific password from appleid.apple.com.
4. `aws sso login --profile <profile>`, then `make infra` to preview the S3 bucket and CloudFront distribution, and `make infra-apply` to create them.
5. Set `DOWNLOAD_DOMAIN` in `release.local.env` (a hostname whose DNS is in Route 53 in the same account), then `make domain` to preview and `make domain-apply` to add the certificate, CloudFront alias and DNS records. Chrome tends to block downloads from a bare `*.cloudfront.net` hostname as uncommon or dangerous.

**Each release**

```bash
make version                 # show the next version and why
make release                 # release it
make release VERSION=0.5.0   # or a specific version
make release-dry             # build, sign and notarize only: no upload, tag or push
```

The version comes from the commit subjects since the last release tag on this branch: any `feat!:` (or `BREAKING CHANGE` in a body) bumps the major version, any `feat:` the minor version, and anything else the patch version. Release notes are grouped the same way (New, Improvements, Fixes); `chore:`, `build:`, `ci:`, `docs:`, `test:`, `refactor:` and `style:` commits are left out of them. The `upstream` remote is set to skip tags (`git config remote.upstream.tagOpt --no-tags`) so upstream's release tags never mix with ours.

`make release` builds a universal (Apple Silicon + Intel) app, signs and notarizes it, uploads the zip, `latest.json`, `releases.json` and `index.html`, then tags the commit `vX.Y.Z` and pushes the branch and tag to `origin`. It needs a clean working tree on the `mine` branch.

---

## Usage

### Taking a screenshot

1. Press the capture hotkey (default **⌥⇧P**) from any app.
2. The screen dims and a crosshair cursor appears.
3. Click and drag to select the region you want to capture.
4. Release — the editor opens with your selection.

Press **Escape** at any point during selection to cancel.

#### Scrolling capture

For something longer than the screen (a web page, a chat, a long list):

1. Choose **Scrolling Capture** from the menu bar icon (or File menu), or press **S** while selecting an area in a normal capture. A blue banner at the top says you're in scrolling mode; **S** switches back.
2. Drag over the part that scrolls (or click a window).
3. The area is outlined and a small panel appears below it. Scroll down through the area at a steady pace with the mouse or trackpad.
4. Click **Done**. The editor opens with one tall image (with Quick Capture, it goes to the clipboard).

Toolbars and banners that stay put while the rest scrolls appear once, at the top and bottom. If you scroll back up, or too fast, the panel says so: scroll back to where you were and carry on. Things that move by themselves (videos, animations) can stop the pieces from lining up. The image can be up to 30,000 pixels tall.

For a faster workflow, press the **Quick Capture** hotkey (default **⌥P**) to capture a region and copy it directly to the clipboard — the editor never opens.

You can also open the editor without capturing: click the menu bar icon and choose **Open Editor**, then use **File → Open…** or **File → New from Clipboard** to load an image.

### Annotating

Select a tool from the toolbar at the top of the editor. A drawing tool draws over whatever is already there, so you can point a balloon or arrow at a shape, put a step on a layer and so on. Only the selected item can still be moved or resized with it, and the Text tool still picks up text to edit it. To pick up anything else, use the Selection tool (or ⌘-click it).

| Tool | How to use |
|------|-----------|
| **Arrow** | Click-drag to draw. On a selected arrow, drag the handle at the tail or the tip to reposition that end (hold ⇧ to keep it horizontal / vertical), and drag the square handle in the middle to bend the line into a curve (drop it back on the straight line's middle to straighten it). Drag the body to move the whole arrow. **Style** sets the start head, the line (solid, dotted, dashed, dash-dot) and the end head; heads can be none, arrow, filled arrow, dot or bar. Arrows you draw or restyle appear under **Recent styles**: click one to apply it, pin the ones you want to keep. |
| **Text** | Click to place a text box. Double-click an existing label to edit it inline. Drag to reposition. Text you add or restyle appears under **Recent styles** (font, size, colour and outline): click one to use it for new text and apply it to the selected text; pinning works as for shapes. |
| **Balloon** | Press on what the balloon should point at and drag to where it should go: the tail starts where you pressed and the balloon sits at the pointer. Or click for a balloon with its tail in a free spot. Type its text; double-click a balloon to edit the text again. A selected balloon shows a blue move handle in its middle: drag it to move the balloon while its tails keep pointing where they point (dragging the balloon anywhere else moves the tails with it). It also shows a green **+** just below its bottom edge: drag it out to add a tail. Drag the corner handles to resize it, or the smaller handles in the middle of the edges to change only its width or height; drag the round handle outside the top-right corner to rotate it (the tails keep pointing where they point). Drag a tail's orange tip to aim it, or drop it back onto the balloon to remove the tail (right-click → Add Tail also works). Choose the shape (rectangle, rounded, round), font, size, colour, border, border colour, fill and opacity in the sidebar. **Recent styles** works as for shapes. |
| **Shape** | Click-drag to draw. Drag the corner handles to resize, or the smaller handles in the middle of the edges to change only the width or height. Drag the round handle outside the top-right corner to rotate the shape (it settles on upright when close; hold ⇧ for 15° steps). Drag the body to move. On a selected rounded rectangle, drag the yellow diamond on the top edge to change the corner radius. Under **Recent styles** in the sidebar, the styles you've drawn with are one click away: click a swatch to use it for new shapes and apply it to the selected ones. Hover a swatch and click the pin on its corner to keep it; pinned styles stay at the top, and their pin turns into an × to unpin. |
| **Blur / Pixelate** | Click-drag to draw a blur region. Choose Gaussian Blur or Pixelate in the sidebar. Use the Intensity slider to control how strongly the content is obscured. |
| **Fill** | The pointer is a fine crosshair with a small square at the point a click fills from. Press **Z** to swap it for a round lens that magnifies the pixels around the pointer 5×, with the pixel a click fills from outlined in the middle; **Z** again switches back (Grabbit remembers which you used). Click the picture to fill the area of similar colour around that point with the chosen colour (a clear colour erases it to transparent). **Tolerance** sets how far a colour can be from the one you clicked and still be filled: 0% fills only that exact colour. Tick **Global** to fill that colour everywhere in the picture, not just the connected area. The fill changes the picture itself, not the annotations over it or the border; ⌘Z undoes it. Fills you use appear under **Recent styles**, as for shapes. |
| **Highlight** | Click-drag to draw a highlight band. Choose the color and opacity in the sidebar. |
| **Spotlight** | Click-drag to draw a spotlight window. The area outside the window is dimmed by an overlay. Choose the shape (rectangle, circle, rounded rectangle), overlay color, and opacity in the sidebar. Multiple spotlights can be placed and they all share a single overlay layer. |
| **Step** | Click to place a numbered badge. Badges are auto-numbered sequentially. Select a badge to edit its number, diameter, fill color, and text color in the sidebar. Drag to reposition. |
| **Selection** | Click an annotation or layer to select it; **⇧/⌘-click** to select several. Drag on empty space (or **⌥-drag** anywhere) to select an area of the screenshot. Then press **⌘C** to copy it (with items or layers selected instead, ⌘C copies those, and ⌘V pastes them back as the same kinds of objects — a pasted balloon is still an editable balloon), press **⌘J** to copy it straight to a new layer, or drag from inside the area to lift a copy and move it. **⌘-drag** from inside the area (the cursor turns to scissors) to cut it out instead: the pixels move to a new layer and the area they came from becomes transparent (shown as a checkerboard in the editor). **⌘V** pastes the clipboard as an image layer. With the pointer over the picture, whatever you paste is centred on it (moved in just enough to fit when it's near an edge); pasted from the Edit menu, it goes beside the original or in the middle. Layers can be moved, resized and rotated: the corner handles keep the aspect ratio (hold ⇧ to change it), the smaller handles in the middle of the edges stretch it one way, and the round handle outside the top-right corner rotates it. Copies always come from the original screenshot pixels, not the annotations. |
| **OCR** (Extract Text) | Click-drag to select a region. Grabbit runs OCR on that area and shows the recognized text in a sheet — click Copy to send it to the clipboard. |
| **Crop** | Drag the handles to define the crop region, then press **Return** to apply. Press **Escape** to cancel. |
| **Resize** | Opens a dialog to enter target dimensions. |

Click any annotation while no tool is active to select it — the correct tool activates automatically. Select any annotation and press **Delete** or **Backspace** to remove it. Right-click for a context menu including layer arrangement (Bring to Front, Bring Forward, Send Backward, Send to Back).

**⇧-click** or **⌘-click** annotations to select several at once, then press **Delete** to remove them together.

Crop and resize change the screenshot itself; saving writes that change back to the library image.

**Canvas.** Eight small square handles sit just outside the image, at the corners and the middle of each edge. Drag one outward to add transparent space on that side, or inward to crop; the new size shows while you drag. Moving, dropping or pasting a selection or layer so it reaches past the edge grows the canvas to fit it. Either way, annotations stay where they were on the picture, and the change undoes in one step.

### Flattening

Right-click (or use the **Edit** menu) to flatten or merge:

- **Flatten Selected** (⌘E) — bakes the selected items into the screenshot
- **Merge Selected into Layer** (⌥⌘E) — merges the selected items, in z-order, into a single movable image layer
- **Flatten All** (⇧⌘E) — bakes every annotation and layer into the screenshot

All three can be undone. Like crop and resize, Flatten Selected and Flatten All change the screenshot itself, so saving writes the result back to the library image.

### Adjusting effects

The sidebar on the right has two tabs:

- **Properties** — tool-specific settings (weight, color, font, shape type, etc.)
- **Effects** — border and drop shadow toggles with sliders for weight, offset, blur, and opacity

All settings are saved automatically and restored on the next launch.

### Exporting

- **Save** (⌘S) — writes to the last-used file path; falls back to Save As on first save
- **Save As…** (⌘⇧S) — choose a new path and format (PNG, JPEG, TIFF)
- **Copy** — press **⌘C** or right-click → Copy Image to copy the annotated image to the clipboard

---

## Changing the keyboard shortcuts

Grabbit has two configurable hotkeys: the main **Capture** shortcut (opens the editor after capture) and the **Quick Capture** shortcut (copies to clipboard silently).

1. Click the menu bar icon and choose **Settings…**
2. Click the shortcut field you want to change — it enters recording mode.
3. Press the new key combination (must include at least one of ⌘, ⌥, or ⌃).
4. Click **Save**.

The menu bar item updates immediately. Press **Escape** in the recorder to cancel without changing anything.

Both shortcuts are stored in `UserDefaults` and persist across relaunches.

---

## Project structure

```
Sources/
  main.swift                    — entry point, sets up NSApplication
  AppDelegate.swift             — menu bar icon, status menu, hotkey wiring
  HotkeyManager.swift           — Carbon hotkey registration + HotkeyConfig model
  SettingsWindowController.swift — settings dialog with hotkey recorder
  CaptureSession.swift          — screen capture via CGDisplayCreateImage
  OverlayWindowController.swift — full-screen selection overlay
  ScrollingCapture.swift        — scrolling capture: outline, panel and the frame loop
  ScrollStitcher.swift          — joins scrolling-capture frames into one image
  AnnotationOverlay.swift       — annotation rendering and interaction (arrows, text, balloons, shapes, blur, highlight, spotlight, step, OCR)
  Balloon.swift                 — balloon model, tail geometry and drawing (shared by the editor and export)
  StyleLibrary.swift            — recent / pinned shape, balloon, arrow, text and fill styles and their sidebar swatches
  EditorWindowController.swift  — editor window, sidebar, zoom, export
  PastePlacement.swift          — where a pasted image lands
  ArrowGeometry.swift           — arrow heads, line styles and curves (shared by the editor and export)
  CanvasGeometry.swift          — growing / cropping the canvas while annotations stay put
  CanvasHandlesView.swift       — the eight canvas handles around the image
  Rotation.swift                — turning shapes, balloons and selections about their centre
  FloodFill.swift               — the Fill tool's paint bucket
  LoupeView.swift               — the Fill tool's magnifying lens

Resources/
  Info.plist                    — bundle metadata

Tests/
  GrabbitTests/                 — app-logic tests (Swift Testing)
  scripts/                      — release-script tests (Python unittest)

build.sh                        — single-command build script
Package.swift                   — for tests only (`swift test`)
make_icon.swift                 — generates the app icon set
```

---

## Permissions

Grabbit requires **Screen Recording** permission to capture the display. On first launch macOS will prompt you. If you decline, you can grant it later in:

**System Settings → Privacy & Security → Screen Recording**

The app does not require network access or any other permissions.

---

## License

MIT
