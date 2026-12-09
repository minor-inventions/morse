# Seeing the screen and drawing on it: research for Morse

Date: 2026-12-08. Scope: how Morse (Swift 6, AppKit menu-bar app, `LSUIElement`, macOS 15.0+
deployment target) can look at the screen when asked, and draw on the real screen while it
talks. Web research plus a read of the repo. Nothing was run that captures the screen or
prompts for a permission, so **no latency in this file was measured on this Mac**; numbers
are from the cited sources. Items marked **UNVERIFIED** come from memory or a single
community report and need a hands-on check.

Note on OS versions: as of today macOS 27 is shipping/in point-release betas (forum threads
cite "macOS 27 beta 4" and "27.3 beta 2"). Morse targets 15.0+ and is developed on 26.x, so
all three generations matter.

---

## 0. What Morse already has (repo read)

**Signing / sandbox.** `App/Morse.entitlements` holds only
`com.apple.security.device.audio-input`. There is no `com.apple.security.app-sandbox` key, so
**Morse is not sandboxed**. `project.yml`: `deploymentTarget macOS 15.0`, `LSUIElement: true`
(accessory app, which is exactly what a full-screen-capable overlay needs, see §6). Signed
with Savi's Apple Development identity (team 7V37E9XS66), which keeps TCC grants stable
across builds (relevant: Screen Recording grants are tied to the signing identity; ad-hoc
signing makes `CGPreflightScreenCaptureAccess` return false after a grant, per
[forum 818415](https://developer.apple.com/forums/thread/818415) and
[819406](https://developer.apple.com/forums/thread/819406)).

**MorseContext (`Packages/MorseKit/Sources/MorseContext/`)** already reads, all through
Accessibility, which Morse already holds for pasting:
- `FocusedField.isPassword()`: system-wide AX → focused element → subrole
  `AXSecureTextField`. Kind only, never contents. 50 ms messaging timeout.
- `NearbyText.read()`: up to 6000 chars around the cursor of the focused text element
  (`kAXNumberOfCharactersAttribute` first so it never fetches megabytes of scrollback, then
  `kAXValueAttribute` or `kAXStringForRangeParameterizedAttribute`). 50 ms timeout per
  question, refuses password fields itself. Text is passed to `NearbyNames` and dropped.
- `NearbyNames`: regex for code-looking names in that text (ADR 0017).
- `SecureInput`: reads who holds macOS secure input from `CGSessionCopyCurrentDictionary`
  and IORegistry `IOConsoleUsers` (`kCGSSessionSecureInputPID`), and decides whether the app
  in front holds it (ADR 0016). Fails closed.
- `FrontApp`, `Places` (terminal/editor/chat/prose), `Processes`, `ClaudeCode`,
  `ProjectScanner`/`ProjectWords` (ADR 0019: project names from the process table + git repo).

**ADRs in short.**
- 0013: the privacy line is "what you say stays on your Mac; the only thing that leaves is
  the cleanup call you turned on". Secret dictations (secure input on, or a password field
  at key-down) are not stored, not listed, not sent to cleanup.
- 0016: secure input counts as secret only when the app in front (or its child/helper) holds
  it; unknown holder → secret.
- 0017: a local code-words stage; reads `NearbyText` only in code places, on key-down,
  in memory, never logged.
- 0019: near-miss matching against project/screen names; scanning a terminal shell's repo.

**Reusable for "look at the screen":**
- The **secret gate** (`SecureInput.isSecret(front:)` + `FocusedField.isPassword()`) should
  gate screen capture exactly as it gates cleanup: no screenshot leaves the Mac while the
  front app holds secure input or a password field is focused. Cheap (< 1 ms + ≤ 50 ms).
- The **AX pattern** (system-wide element, 50 ms timeout per app, type-ID checks, never
  read secure fields) is the right base for an element-tree reader (§3).
- `NearbyText` already proves AX text reading works in Terminal/editors; a screen reader
  generalises it from "focused element" to "visible elements of the front window".
- CLAUDE.md's existing rule already anticipates this: "The mic and screen are used only
  while the user has asked." A screen grab per question fits that; a continuous stream does not.

**What's new and needs ADRs** (per CLAUDE.md, permission/data-leaving/module boundary):
Screen Recording permission; screenshots (or AX text) sent to a cloud VLM; a new
`MorseOverlay` target (already named as planned in CLAUDE.md).

---

## Part A: Seeing the screen

### 1. ScreenCaptureKit single-frame capture

**APIs.**
- `SCScreenshotManager.captureImage(contentFilter:configuration:)` → `CGImage` and
  `captureSampleBuffer(...)` → `CMSampleBuffer`, macOS 14.0+. Uses the same
  `SCContentFilter` / `SCStreamConfiguration` as streams.
  `CGWindowListCreateImage` is deprecated in its favour
  ([nonstrict.eu, Sonoma look](https://nonstrict.eu/blog/2023/a-look-at-screencapturekit-on-macos-sonoma/),
  [Apple SCScreenshotManager](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager)).
- `SCScreenshotManager.captureImage(in: CGRect)`, **macOS 15.2+**: captures a rect of the
  screen without building a filter or enumerating `SCShareableContent`. Version from the
  Rust binding's feature table ([screencapturekit-rs](https://doom-fish.github.io/screencapturekit-rs/screencapturekit/screenshot_manager/struct.SCScreenshotManager.html),
  [docs.rs](https://docs.rs/crate/screencapturekit/8.0.1)); Apple's page did not render
  for me. Rect is in **global display points, top-left origin** (UNVERIFIED; the binding
  says "rectangle in screen points"). It still needs Screen Recording permission
  (UNVERIFIED but no source claims otherwise). It can't exclude windows, so our own
  overlay/pill would be in the image unless hidden first.
- macOS 26 adds `SCScreenshotConfiguration` / `SCScreenshotOutput` with
  `captureScreenshot(contentFilter:configuration:)` and an in-rect variant, with HDR and
  SDR+HDR output and direct file writing. Only seen in a third-party binding
  ([screencapturekit-rs](https://doom-fish.github.io/screencapturekit-rs/screencapturekit/screenshot_manager/struct.SCScreenshotManager.html));
  **UNVERIFIED** against Apple headers. Morse doesn't need HDR: VLMs want SDR sRGB.
  `captureDynamicRange` exists on the stream config from macOS 15
  ([WWDC24 10088](https://developer.apple.com/videos/play/wwdc2024/10088/)).

**Latency (measured by others).** sckit-go benchmark, M-series, 1920×1080, macOS 26.3
([pkg.go.dev sckit-go](https://pkg.go.dev/github.com/LocalKinAI/sckit-go@v0.3.1)):

| Path | p50 | p95 |
|---|---|---|
| One-shot display capture, **including `SCShareableContent` enumeration** | 132 ms | 225 ms |
| One-shot window capture (SCScreenshotManager + BGRA copy) | 89 ms | 108 ms |
| Stream cold open | 81 ms | 85 ms |
| Stream steady state at 60 fps, per frame | 17.4 ms | 18.2 ms |

So a cold single screenshot is **~90–230 ms**, most of it the `SCShareableContent` call. Two
levers: (a) prefetch `SCShareableContent` at key-down (we already do AX work there) so the
capture at the moment of the question costs only the frame (~50–90 ms, UNVERIFIED split);
(b) on 15.2+, `captureImage(in:)` skips enumeration entirely. A developer replacing
`CGWindowListCreateImage` on every mouse move found the async SCK call "lagging behind,
heavily" ([forum 740493](https://developer.apple.com/forums/thread/740493)): fine for one
shot per question, wrong for per-frame tracking. Encoding to PNG/JPEG for upload adds tens
of ms (UNVERIFIED; measure). Compared with the VLM round trip (seconds), capture is noise.

**Retina / size.** `captureImage(contentFilter:configuration:)` returns exactly
`configuration.width × height` pixels; you must set them yourself (display points ×
`pointPixelScale` / `NSScreen.backingScaleFactor`) or images come out blurry/low-res
([forum 739593](https://developer.apple.com/forums/thread/739593),
[forum 765360](https://developer.apple.com/forums/thread/765360),
[forum 755819](https://developer.apple.com/forums/thread/755819)). For a VLM, capture
straight at the size the model will use (see §5): e.g. a 1512×982-pt MacBook display at 2x
is 3024×1964 px, but Claude standard tier wants ≤ ~1456×819-class sizes, so set the config
size to the model size and skip a resize pass.

**One window vs display.** `SCContentFilter(desktopIndependentWindow:)` captures one window
even if covered (good for "look at this window"); `SCContentFilter(display:excludingWindows:)`
captures what the user sees. For "what am I looking at", capture the **display under the
mouse / the front window's display**, excluding Morse's own windows.

**Excluding our own overlay.** `NSWindow.sharingType = .none` **no longer hides a window
from ScreenCaptureKit on macOS 15+**; it only affects legacy CoreGraphics capture. Apple DTS:
"At this time there are no public APIs for preventing screen capture"
([forum 792152](https://developer.apple.com/forums/thread/792152),
[forum 859592](https://developer.apple.com/forums/thread/859592),
[Product Hunt write-up](https://www.producthunt.com/p/jobpath/how-apps-hide-windows-from-screen-capture-and-what-broke-in-macos-15)).
For our **own** capture, exclusion is easy: build the filter with
`SCContentFilter(display:excludingApplications:[ourApp], exceptingWindows:[])` or
`excludingWindows:`. Still set `sharingType = .none` on the overlay: harmless, helps with
CG-path capturers (Chrome/Meet, Firefox). With `captureImage(in:)` (no filter) hide the
overlay first or capture before drawing. Accept that other apps' recordings (Zoom/QuickTime)
will show Morse's drawings; arguably a feature in screen shares.

**SCContentSharingPicker.** The system picker (macOS 14+) is a user-driven consent path:
content the user picks there can be captured **without the Screen Recording TCC grant**
([nonstrict.eu](https://nonstrict.eu/blog/2023/a-look-at-screencapturekit-on-macos-sonoma/));
Apple DTS describes the two documented consent paths as "Screen Recording permission" or
"the picker" ([forum 849969](https://developer.apple.com/forums/thread/849969)). Downsides
for Morse: it's a picker UI every time (or once per stream session), designed for streams
not one-shots; shows the purple indicator; can't select some things (wallpaper). It is a
reasonable **fallback** for users who refuse Screen Recording ("share this window with
Morse"), not the main path for a voice-first "look at this". UNVERIFIED: whether a
picker-granted filter can be fed to `SCScreenshotManager` without a live stream.

### 2. Screen Recording permission UX

- **Sequoia (15.x).** Apps using SCK without the picker get a periodic system alert:
  "[App] is requesting to bypass the system private window picker and directly access your
  screen and audio." Beta: weekly + every reboot; shipped as **monthly ("Allow For One
  Month")**, no reboot prompt; 15.1 reduced it further for apps "they regularly use" that
  were already approved. There's no developer opt-out
  ([MacRumors 2024-08](https://www.macrumors.com/2024/08/15/macos-sequoia-screen-recording-app-permissions/),
  [MacRumors 15.1](https://macrumors.com/2024/10/07/apple-screen-recording-popup-update),
  [TidBITS](https://tidbits.com/2024/09/23/how-to-avoid-sequoias-repetitive-screen-recording-permissions-prompts/),
  [9to5Mac](https://9to5mac.com/2024/08/14/macos-sequoia-screen-recording-prompt-monthly/),
  [forum 765103](https://developer.apple.com/forums/thread/765103)). Exact current
  cadence on 15.1+ is reported inconsistently: **UNVERIFIED** whether it's still monthly for
  a daily-used app.
- **Tahoe (26.x).** No source found describing a change to the reminder cadence; Apple's 26
  help page still documents the "Screen & System Audio Recording" pane
  ([Apple Support, Mac User Guide 26](https://support.apple.com/guide/mac-help/mchld6aa7d23/26/mac)).
  Known 26.1 changes: only **bundled apps** appear in the list (plain executables don't)
  ([forum 807898](https://developer.apple.com/forums/thread/807898),
  [807323](https://developer.apple.com/forums/thread/807323)). Morse is a bundle; fine.
  **UNVERIFIED** whether the periodic reminder persists on 26; assume yes.
- **macOS 27 (current).** `CGWindowListCreateImage` returns grey images from 27 beta 4 for
  at least the wallpaper case; DTS: no SCK route around the prompt
  ([forum 849969](https://developer.apple.com/forums/thread/849969)). 27.3 beta 2 had a
  bug where the prompt didn't appear and the app was listed toggled off
  ([forum 858698](https://developer.apple.com/forums/thread/858698)). Don't build on CG
  capture; go SCK-only.
- **Indicator.** Since Sequoia 15.1 a **purple dot / screen-recording item** appears in
  Control Center / menu bar while an app captures; clicking shows which apps; apps can't
  hide it ([forum 769968](https://developer.apple.com/forums/thread/769968),
  [Bartender note](https://www.macbartender.com/Bartender5/ScreenCaptureMenuBarItem/),
  [Proofpoint docs](https://docs.public.analyze.proofpoint.com/admin/agent_install_mac_sequoia.htm)).
  Whether a single `SCScreenshotManager` call flashes it is **UNVERIFIED** (I believe it
  shows briefly). That's consistent with Morse's privacy story; mention it in onboarding copy.
- **Persistent Content Capture entitlement** (`com.apple.developer.persistent-content-capture`)
  suppresses the periodic alert, but is granted on request for **remote-desktop / VNC-style
  (headless) products**; developers report slow or no responses; it maps to the "Remote
  Desktop" TCC category, and with only that category granted `CGPreflightScreenCaptureAccess`
  returns false ([forum 770675](https://developer.apple.com/forums/thread/770675),
  [761641](https://developer.apple.com/forums/thread/761641),
  [816646](https://developer.apple.com/forums/thread/816646),
  [841530](https://developer.apple.com/forums/thread/841530),
  [831795](https://developer.apple.com/forums/thread/831795)). **Morse won't qualify**;
  don't plan on it.
- **Preflight / request.** `CGPreflightScreenCaptureAccess()` (no prompt) and
  `CGRequestScreenCaptureAccess()` (prompts once, then only opens Settings), macOS 10.15+.
  Reports: preflight is accurate, but after a user removes the entry the request may not
  re-prompt until reboot; a newly granted app usually needs a **relaunch** before capture
  works (UNVERIFIED for 26/27)
  ([forum 818415](https://developer.apple.com/forums/thread/818415),
  [mjtsai on Catalina detection](https://mjtsai.com/blog/2019/11/22/detecting-screen-recording-permission-on-catalina/)).
  Any `SCShareableContent` call triggers the prompt, so never call it speculatively before
  the user has opted in ([forum 849969](https://developer.apple.com/forums/thread/849969)).
- tccd bug: authorization can fail after tccd exhausts file descriptors (FB24757092)
  ([forum 848165](https://developer.apple.com/forums/thread/848165)). Handle capture errors
  as "couldn't see", not crash.

### 3. Accessibility (AX) as alternative / complement

**What AX gives without Screen Recording.** With the Accessibility grant Morse already has:
role, subrole, title/description/help, value (text), `kAXPositionAttribute` +
`kAXSizeAttribute` (frame, **global points, top-left origin of the primary display**),
enabled/focused/selected, children, windows and `kAXTitleAttribute` of windows, menu bar
items, parameterized text attributes (`kAXBoundsForRangeParameterizedAttribute` gives the
on-screen rect of a text range; great for "underline this line"). Annotate draws an agent's
marks with **only Accessibility, no Screen Recording**: its `annotate_locate` finds "a real
element's position, so nothing is guessed"
([adammcarter/annotate](https://github.com/adammcarter/annotate), MIT).

**Window titles.** `kCGWindowName` from `CGWindowListCopyWindowInfo` is populated only with
Screen Recording since 10.15 (some exceptions; on a 27 beta `kCGWindowOwnerName` came back
without it) ([forum 126860](https://developer.apple.com/forums/thread/126860),
[Mozilla bug 1580900](https://bugzilla.mozilla.org/show_bug.cgi?id=1580900),
[forum 839069](https://developer.apple.com/forums/thread/839069)). The AX route
(`AXUIElementCreateApplication(pid)` → `kAXWindowsAttribute` → `kAXTitleAttribute`) is what
window managers use with only Accessibility; works for AppKit and most apps
(**UNVERIFIED** as an official guarantee; no doc found, widely used in practice).
`CGWindowListCopyWindowInfo` still gives bounds, owner PID and layer without the grant, so
AX titles + CG bounds give a full window map with no Screen Recording.

**Coverage.**
- AppKit/SwiftUI/Catalyst native apps: good; Terminal/iTerm/Xcode/Notes expose text and frames.
- **Chrome and Chromium apps**: the web content tree is built only when an assistive app asks.
  Set `AXEnhancedUserInterface = true` on the app element (Chrome), or
  `AXManualAccessibility = true` (Electron: VS Code, Slack, Discord, Notion, Claude desktop,
  ChatGPT) ([Electron accessibility docs](https://electronjs.org/docs/latest/tutorial/accessibility),
  [Electron PR 38102](https://github.com/electron/electron/pull/38102),
  [Chromium "How a11y works"](https://chromium.googlesource.com/chromium/src/+/HEAD/docs/accessibility/browser/how_a11y_works_2.md)).
  Costs: building the tree causes jank/memory in Chromium; Chromium's FAQ notes tools using
  platform a11y APIs cause "performance degradation and in some cases, crashes or lockups"
  ([Chromium a11y docs](https://chromium.googlesource.com/chromium/src/+/HEAD/docs/accessibility/browser/how_a11y_works_3.md)).
  `AXEnhancedUserInterface` also makes AppKit animate window frame changes, which breaks
  window managers like Magnet/Rectangle
  ([accessibility-dev 2020-09](https://lists.apple.com/archives/accessibility-dev/2020/Sep/msg00007.html)).
  Rule: set it only on demand, on the front app, and **restore it** afterwards.
  Safari/WebKit exposes web content without flags.
- **Expose little or nothing**: games, Metal/OpenGL canvases, Figma/Miro/Excalidraw canvases
  (web canvas), Java/Swing apps without the bridge, many Qt apps, remote desktops/VMs, video,
  images, PDFs rendered as images. Terminal output is one big text area: you get text but not
  per-word frames unless `kAXBoundsForRangeParameterizedAttribute` is supported (Terminal:
  UNVERIFIED; iTerm2 supports it UNVERIFIED).
- AX can sporadically fail even when trusted (`.cannotComplete`)
  ([forum 794253](https://developer.apple.com/forums/thread/794253),
  [forum 703188](https://developer.apple.com/forums/thread/703188)).

**Performance.** Every attribute read is a cross-process IPC; WebKit measured ~0.05 ms
average per attribute fetch and got 10× from caching
([WebKit a11y performance](https://trac.webkit.org/wiki/WebKitAccessibilityPerformance)),
but individual calls can stall for seconds in a hung app
([accessibility-dev 2012](https://lists.apple.com/archives/accessibility-dev/2012/Dec/msg00020.html)).
A front window of a native app (hundreds to low thousands of elements × ~5 attributes) is
tens to a few hundred ms; a big web page can be seconds (UNVERIFIED estimate). Mitigations:
`AXUIElementCopyMultipleAttributeValues` (one IPC for role+frame+title+value per node),
depth/count caps, skip offscreen nodes (frame doesn't intersect window), `kAXVisibleChildren`
where offered, per-app `AXUIElementSetMessagingTimeout` (Morse uses 50 ms; a walk wants a
total budget, e.g. 300 ms, then stop), run off the main actor.

### 4. Vision OCR

- `VNRecognizeTextRequest` (macOS 10.15+) and the Swift `RecognizeTextRequest` (macOS 15+),
  `.fast` vs `.accurate`; returns per-line observations with bounding boxes and
  per-character/word boxes via `boundingBox(for: range)`. Boxes are **normalized 0–1, origin
  bottom-left** ([Apple: Recognizing text in images](https://developer.apple.com/documentation/vision/recognizing-text-in-images),
  [Locating and displaying recognized text](https://developer.apple.com/documentation/vision/locating-and-displaying-recognized-text)).
- `RecognizeDocumentsRequest`, **macOS 26+**: document structure (paragraphs, lines, tables,
  lists, barcodes, 26 languages) ([WWDC25 272](https://developer.apple.com/videos/play/wwdc2025/272/),
  [docs](https://developer.apple.com/documentation/vision/recognizedocumentsrequest)). Built for
  documents; for UI screenshots line-level `RecognizeTextRequest` is the better fit. Per-line
  geometry in the new API: UNVERIFIED.
- **Speed.** ocrmac README: accurate **207 ms**, fast **131 ms** per call on M3 Max; 233 / 200
  ms on a 2021 MacBook Pro (their sample image, not a full Retina screen)
  ([ocrmac](https://github.com/straussmaximilian/ocrmac),
  [PyPI 0.1.4](https://pypi.org/project/ocrmac/0.1.4)). WWDC19 slide: fast ~0.25 s, accurate
  ~2 s on older hardware ([WWDC19 234 PDF](https://devstreaming-cdn.apple.com/videos/wwdc/2019/234rye7511ohnx5dmvl/234/234_text_recognition_in_vision_framework.pdf?dl=1)).
  Expect **~0.2–0.6 s accurate on a full 2x screenshot** on Apple Silicon (UNVERIFIED
  extrapolation; measure). Use `regionOfInterest` (front window only) and
  `usesLanguageCorrection = false` for code/UI text.
- Caveats: memory growth reported on macOS 26.2/M4
  ([forum 815812](https://developer.apple.com/forums/thread/815812)); .accurate regression
  on iOS 27 ([forum 851862](https://developer.apple.com/forums/thread/851862)); running >2
  `RecognizeTextRequest`s in parallel deadlocked on iOS 18
  ([forum 784672](https://developer.apple.com/forums/thread/784672)); single letters not
  recognised ([forum 842742](https://developer.apple.com/forums/thread/842742)).
- OCR needs pixels, so it **needs Screen Recording**. Its value is precise text boxes where AX
  is blind (canvases, images, Chromium without flags, remote desktops), all on-device.

### 5. Coordinates

Spaces that must be reconciled:
1. **AX / CoreGraphics global** (AX position, `CGWindowListCopyWindowInfo` bounds,
   `CGDisplayBounds`, `SCDisplay.frame`, `SCWindow.frame`, CGEvent): **points, origin at
   top-left of the primary display** (the one with the menu bar, `NSScreen.screens[0]`),
   y down. Secondary displays can have negative x/y.
2. **AppKit / NSScreen / NSWindow frames**: points, origin **bottom-left of the primary
   display**, y up. Convert: `appKitY = primaryScreen.frame.maxY - cgY - height` (use
   `NSScreen.screens[0].frame.height`, not `NSScreen.main`, which is the key-window screen).
3. **Screenshot pixels**: per display, origin top-left, size = points × scale
   (`NSScreen.backingScaleFactor`, `SCDisplay`/`SCStreamConfiguration` sets it). Displays
   can differ (2x built-in, 1x external, or scaled "looks like" modes where pixels ≠ native).
4. **Vision**: normalized 0–1, origin bottom-left of the image (or the ROI).
5. **VLM image space**: pixels of the image the model actually processed. Claude resizes to
   fit an edge limit (1568 px standard / 2576 high-res tier) and a visual-token budget
   (`ceil(w/28)·ceil(h/28)` ≤ 1568 / 4784); a 1920×1080 screenshot becomes **1456×819**, not
   1568×882; pads bottom/right to a multiple of 28 but coordinates are relative to the
   un-padded size. **Pre-resize yourself** to the computed size and set
   `"transformations": {"oversized_image": "error"}` so silent resizing becomes a 400. Ask
   for absolute pixel coordinates (Claude is worse at 0–1000 normalized). Crop for small
   targets and add the crop origin back
   ([Claude docs: vision coordinates](https://platform.claude.com/docs/en/build-with-claude/vision-coordinates),
   [computer use scaling](https://platform.claude.com/docs/en/agents-and-tools/tool-use/computer-use-tool)).

Pipeline back to the screen for a VLM point `(px, py)` on display D captured as image W×H:
`ptX = D.frame.minX + px * D.frame.width / W`, `ptY = D.frame.minY + py * D.frame.height / H`
(CG global points), then convert to AppKit only at the overlay window boundary. Keep one
`ScreenGeometry` type (in MorseCore/MorseContext) with these conversions and unit tests with
fixed multi-display layouts (2x primary + 1x external placed left/above, negative origins).
Clicky solves the multi-monitor case by having the model tag each point with a screen index
(`[POINT:x,y:label:screenN]`) ([farzaa/clicky](https://github.com/farzaa/clicky)); easier is
to send **one display** (the one with the front window/mouse) per question.

---

## Part B: Drawing overlay

### 6. Transparent click-through overlay over all apps

Working recipe, confirmed by Apple DTS on **macOS 26** over full-screen Safari, QuickTime
and YouTube ([forum 826308](https://developer.apple.com/forums/thread/826308)):

```swift
// App is LSUIElement / .accessory already (Morse: yes). Regular apps can't layer
// above other apps' full-screen Spaces.
let panel = NSPanel(contentRect: screen.frame,
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered, defer: false)
panel.level = .screenSaver            // 1000; .floating(3)/.statusBar(25) sit under full-screen content
panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications,
                            .fullScreenAuxiliary, .stationary, .ignoresCycle]
panel.isOpaque = false
panel.backgroundColor = .clear
panel.hasShadow = false
panel.ignoresMouseEvents = true       // click-through
panel.isFloatingPanel = true
panel.hidesOnDeactivate = false
panel.becomesKeyOnlyIfNeeded = true   // never take keyboard focus
panel.sharingType = .none             // only hides from CG-path capturers on 15+ (see §1)
panel.setFrame(screen.frame, display: false)
panel.orderFrontRegardless()
```

Notes and pitfalls:
- **Non-activating panel**, not NSWindow: ordering an NSWindow front activates the app, which
  can kick a full-screen app out of its Space (DTS, same thread).
  `.canJoinAllApplications` is the key flag for other apps' Spaces (DTS).
- **One panel per `NSScreen`**, rebuilt on `NSApplication.didChangeScreenParametersNotification`
  (displays plugged/unplugged, arrangement or scale changed). A single window spanning
  displays doesn't work well (each Space/display is separate; "Displays have separate Spaces"
  is on by default).
- **Levels**: `.screenSaver` covers full-screen apps and the menu bar but stays under system
  alerts like TCC prompts (UNVERIFIED). `CGShieldingWindowLevel()` (≈ INT_MAX-ish, used by
  `CGDisplayCapture`) is above everything incl. the cursor layer area in some configs;
  avoid, since it can sit over permission dialogs and Notification Center (UNVERIFIED). A
  level of `.popUpMenu`/`.screenSaver` is enough. Morse's pill already lives at some level
  (ADR 0004); keep the overlay **below the pill** so the pill stays readable, or draw the
  pill into the overlay.
- **Mission Control / Exposé / Stage Manager**: `.stationary` keeps the window out of
  Exposé's shuffling (stays put), `.ignoresCycle` keeps it out of ⌘` cycling,
  `.fullScreenAuxiliary` lets it join a full-screen Space. Stage Manager treats
  non-activating panels at high levels as floating outside stages (UNVERIFIED; test). Order
  the overlay **out** (`orderOut`) whenever nothing is drawn: no cost, no interaction with
  Mission Control, no risk of an invisible window confusing window managers or screenshots.
- **Dock bug on macOS 27**: an accessory app with `.canJoinAllSpaces` can leave the Dock hidden
  after WebKit element full-screen (FB24577577); removing `.canJoinAllSpaces` avoided it
  ([forum 846037](https://developer.apple.com/forums/thread/846037)). Another reason to
  order out when idle; consider `.moveToActiveSpace` instead and re-show per drawing.
- **Rendering**: a layer-backed content view with `CAShapeLayer`s. Draw-on animation =
  `CABasicAnimation(keyPath: "strokeEnd")` 0→1 (circle, arrow shaft, underline), arrowhead
  appears at the end; highlight = filled rounded rect with low alpha + `compositingFilter`
  multiply (UNVERIFIED for a transparent window over other apps; multiply only blends inside
  our layer tree, so a translucent fill is the realistic option); labels = `CATextLayer` or
  NSTextField in a rounded "callout" layer. All of it is composited by the window server on
  the GPU; path animations on a handful of layers are trivially cheap. Avoid
  `setNeedsDisplay`/`draw(_:)` per frame and Core Image filters/blur (`NSVisualEffectView`
  over a full-screen transparent window costs real GPU). Hand-drawn look: jitter the path
  (rough.js-style) once, then animate strokeEnd.
- **Retina**: set `layer.contentsScale = screen.backingScaleFactor` on CATextLayer/CALayer
  contents, update on screen change, else text is blurry.
- **Cursor overlays** (pointing like Clicky's blue cursor): animate a small layer to a point
  along a curve; don't move the real cursor (CGWarp) unless the user asked.
- **Accessibility/Reduce Motion**: honour `NSWorkspace.accessibilityDisplayShouldReduceMotion`
  (show final shape, fade). CLAUDE.md requires motion to go through `review-animations`.
- **Whiteboard mode**: same overlay with an opaque-ish background layer (dim the screen with
  black at 0.6 alpha, or white board), still click-through unless the user wants to draw.

Prior art:
- **Annotate** ([adammcarter/annotate](https://github.com/adammcarter/annotate), MIT, macOS
  14+): menu-bar app giving an agent a pen over MCP; "a click-through overlay per screen",
  Core Animation; circle/underline/highlight/arrow/text/clear; `annotate_locate` grounds via
  Accessibility; **no Screen Recording**. Author's warning: offline PNG renders looked right
  while the real composited screen was wrong, so verify on the live screen. Closest match to
  what Morse wants; read its overlay code before writing ours.
- **Clicky** ([farzaa/clicky](https://github.com/farzaa/clicky), MIT, ~7k stars, macOS 14.2+):
  push-to-talk → screenshot (ScreenCaptureKit) + transcript → Claude → model emits
  `[POINT:x,y:label:screenN]` → a full-screen transparent `NSPanel` (`OverlayWindow.swift`)
  flies a blue cursor there; TTS via ElevenLabs. Pure VLM-coordinate grounding. Forks:
  [OpenClicky](https://github.com/jasonkneen/openclicky). Needs Screen Recording.
- Screenshot/annotation tools with overlay code (MIT/GPL, check license before copying):
  [Reticle](https://github.com/croc100/Reticle), [ScreenCap](https://github.com/8tp/ScreenCap) (MIT),
  [macshot](https://github.com/vo1x/macshot) (GPLv3), [vivyshot](https://github.com/vivy-company/vivyshot) (GPL-3.0).
- Commercial reference behaviour: Presentify, ScreenBrush, ZoomIt-style tools (not open
  source; not researched in depth). KeyCastr is the classic open-source "always on top,
  click-through, all Spaces" overlay (UNVERIFIED that it uses the same flags; it predates
  `.canJoinAllApplications`).

### 7. Grounding: "the Save button" → a rect

Three sources of boxes:

| Source | Needs | Precision | Coverage | Cost |
|---|---|---|---|---|
| AX element frames | Accessibility (have) | Exact, semantic (role "AXButton", title "Save") | Native apps good; Chromium/Electron need flags; canvases nothing | tens–hundreds ms, local |
| Vision OCR boxes | Screen Recording | Exact for text, no semantics | Anything with visible text | ~0.1–0.6 s, local |
| VLM pixel coordinates | Screen Recording + cloud | ±tens of px; worse on small targets after downscale | Anything visible incl. icons | the model call |

**Set-of-Mark (SoM)**: overlay numbered marks on image regions and let the model answer with
mark IDs; GPT-4V+SoM zero-shot beat a fine-tuned referring-expression SOTA on RefCOCOg
([Yang et al. 2023, arXiv 2310.11441](https://arxiv.org/abs/2310.11441),
[code](https://github.com/microsoft/SoM)). **OmniParser** applies it to GUIs: a detector for
interactable icons + a captioner, boxes drawn and numbered on the screenshot, the model
outputs a box ID instead of coordinates, because GPT-4V "cannot reliably produce exact x-y
coordinates"; big gains on ScreenSpot and best result on WindowsAgentArena
([Lu et al. 2024, arXiv 2408.00203](https://arxiv.org/abs/2408.00203),
[Microsoft Research](https://www.microsoft.com/en-us/research/?p=1091406)). Newer models
(Claude's computer-use tier) are much better at raw coordinates than GPT-4V was, and
Anthropic documents absolute-pixel output as the supported mode
([Claude vision coordinates](https://platform.claude.com/docs/en/build-with-claude/vision-coordinates)),
but IDs still win on precision and make the drawing snap to the real element edge.

Recommended hybrid for Morse:
1. On the question, gather **candidates**: AX walk of the front window (role, title/label,
   value snippet, frame; cap ~300 visible elements) + OCR lines where AX returned too
   little (no web area, canvas, terminal) + window list (AX titles + CG bounds).
2. Send the model a **screenshot with numbered marks drawn on it** (in the image we send, not
   on the real screen) **and** a compact text list `#12 AXButton "Save" [x,y,w,h]`. Text-only
   (no screenshot) is a cheaper, private mode when AX coverage is good: no Screen Recording
   needed at all.
3. The model's drawing tools take **either a mark ID or pixel coordinates**:
   `circle(target: 12)`, `arrow(from: 3, to: 12)`, `highlight(target: 7)`, `point(x:, y:)`.
   Prefer IDs; coordinates are the fallback for things nothing detected (an icon in a canvas).
   With coordinates, optionally snap to the nearest AX/OCR box containing the point.
4. Re-read the target element's frame (AX) just before drawing and while drawn (the user may
   scroll); drop or fade marks whose element moved or vanished.

---

## Recommendations

1. **AX first, pixels second.** Build the first version on Accessibility only (no new
   permission): element list + frames from the front window, model answers with element IDs,
   overlay draws on AX frames. That's Annotate's approach and it covers native apps, Safari,
   Terminal, Xcode, and Chromium/Electron once `AXManualAccessibility` /
   `AXEnhancedUserInterface` is set on demand (and restored). Add screenshots as an opt-in
   second step.
2. **Screenshots: one frame per question, never a stream.** `SCScreenshotManager` with a
   filter for the display under the front window, **excluding Morse's app**, sized directly
   to the model's target size (e.g. 1456×819-class for Claude standard tier; compute with
   Anthropic's resize function, send with `oversized_image: "error"`). Prefetch
   `SCShareableContent` at key-down; on 15.2+ consider `captureImage(in:)` for the front
   window rect. Budget ≈ 100–250 ms cold; measure with the latency trace (new `screen` span).
3. **Permission UX**: ask for Screen Recording only the first time the user asks Morse to
   look, explain the purple indicator and the Sequoia monthly re-confirm in one line. Check
   with `CGPreflightScreenCaptureAccess()` (never `SCShareableContent` before opt-in); after
   granting, tell the user Morse needs a relaunch if capture still fails. Don't pursue the
   persistent-content-capture entitlement (remote-desktop products only). Keep
   `SCContentSharingPicker` as a "share just this window" fallback for people who decline.
4. **Gate with the existing secret rules**: no capture and no AX text read when
   `SecureInput.isSecret(front:)` or `FocusedField.isPassword()`; extend to "front app is a
   password manager" (1Password, Keychain Access, Passwords) as a deny list. Screenshots and
   AX text sent to a cloud model are a **new kind of data leaving the Mac → ADR** (extends
   0013/0008). Screen Recording is a new permission → ADR. Never store screenshots (history
   keeps the transcript only); never log them.
5. **Overlay**: new `MorseOverlay` target; one borderless non-activating `NSPanel` per
   `NSScreen` at `.screenSaver`, `[.canJoinAllSpaces, .canJoinAllApplications,
   .fullScreenAuxiliary, .stationary, .ignoresCycle]`, clear, `ignoresMouseEvents`,
   `sharingType = .none`; ordered out when nothing is drawn; rebuilt on screen-parameter
   changes. CAShapeLayer + `strokeEnd` animations; Reduce Motion respected. Shapes: point
   (animated cursor), circle, arrow, underline (via `kAXBoundsForRangeParameterizedAttribute`
   for a text span), highlight, label callout, whiteboard (dim + draw). Goes through
   `concept-loop` and `review-animations` per CLAUDE.md, and ADR 0011's visual language.
6. **One geometry module with tests**: CG-global ↔ AppKit ↔ screenshot pixels ↔ model image
   pixels ↔ Vision normalized, across mixed-scale, negative-origin multi-display layouts.
   This is where bugs will hide; pure functions, fully unit-testable in MorseKit.
7. **OCR as the gap-filler**, on-device: `RecognizeTextRequest` `.accurate` on the front window
   region only, language correction off, when AX yields too little. Skip
   `RecognizeDocumentsRequest` for UI.
8. **Verify on the live screen**, not rendered PNGs (Annotate's lesson): extend
   `just snapshots` / `live-test` with an overlay scenario that draws on a known TextEdit
   field and reads back the AX frame to compare.
9. **Measure before promising** (all UNVERIFIED here): SCK one-shot latency on Savi's Mac
   (cold/warm, 1 vs 2 displays), AX walk time for Chrome/VS Code/Xcode front windows, OCR
   time on a 2x full screen, and whether one `SCScreenshotManager` call flashes the purple
   indicator and on which OS versions the monthly re-confirm still appears.
