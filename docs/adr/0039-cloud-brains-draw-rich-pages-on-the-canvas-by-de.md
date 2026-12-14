---
status: superseded
superseded-by: [0055]
date: 2026-12-09
deciders: [Savi]
area: [ui, pipeline]
supersedes: []
extends: [0036]
related: [0028, 0032, 0026]
code: [Packages/MorseKit/Sources/MorseModels/Assistant.swift, Packages/MorseKit/Sources/MorseAgent/Capabilities/CanvasBrief.swift, Packages/MorseKit/Sources/MorseOverlay/PageSanitizer.swift, Packages/MorseKit/Sources/MorseOverlay/PageShell.swift, Packages/MorseKit/Sources/MorseOverlay/BoardStyle.swift, Packages/MorseKit/Sources/morse-marks/Stills.swift, research/assistant/visuals/bench_cloud.py, research/assistant/visuals/rich-canvas.sh]
note: "Accepted 2026-12-10 with the docs catch-up: built (#121) and extended by ADR 0042, which Savi accepted on 2026-12-09; its brief v3 replaced the brief text. Names in the body are from before ADR 0038's registry: AssistantPrompt.cloud and AssistantPrompt.system are now AssistantPrompt.core plus each available capability's section (AssistantPrompt.instructions); AssistantPrompt.canvas is CanvasCapability.brief(page:), in MorseAgent/Capabilities/CanvasBrief.swift; Question.canvas is TurnFacts.cloud, and CanvasCapability is available only for a cloud brain, BoardCapability only for one on this Mac."
---

# 39. Cloud brains draw rich pages on the canvas by default, in a wider sandbox that still loads and runs nothing

**Context.** ADR 0036 gave cloud brains a canvas: a page they write in HTML, shown in a
locked-down web view. Savi hand-tested it on 2026-12-09: it works, but the pictures were
mostly the board's plain bars. Three causes: the prompt called the canvas a rare exception
("Most questions don't need one"), so cloud brains drew boards; the canvas prompt had no
design guidance or examples; and the sanitizer took out `<style>`, gradients,
`foreignObject`, filters and every kind of animation, so a page that used them lost them.
The panel, 720 × 420, also left a page 664 × 330 points of room.

Measuring before and after needs Savi's keys, so he runs it:
`research/assistant/visuals/rich-canvas.sh` sends the 30 questions of the visuals research
to GPT-6 Luna, GPT-6.1 Terra, Claude Haiku 5.5 and Claude Sonnet 5.5 with the old canvas
prompt and the new one (about $3, asked first), and draws every answer with the sandbox it
would have met, into contact sheets in `research/assistant/visuals/results/cloud-rich/`.
Not yet run when this was written; the PR adds the sheets once it has been.

**Decision.**

1. **A cloud brain gets the canvas in place of the board** (`AssistantPrompt.cloud`: who
   Morse is, marks, then the canvas). It writes a page whenever a picture helps; marks still
   win for "where is X on my screen", and never share an answer with a page. A brain on this
   Mac keeps the board (`AssistantPrompt.system`), which builds in step with each sentence
   and which small models draw well. The switch is the one ADR 0036 already made
   (`Question.canvas`, true for a cloud brain).
2. **The canvas brief is a full brief** (`AssistantPrompt.canvas`): how to write a page and
   its steps; the exact contract (the page area under the title, which the panel reports as
   `BoardStyle.canvasPage` and the app passes with each question, so the brief never goes
   stale when the panel changes; shorter pages are fine; text no smaller than 13 points, no scrolling, clicks or script, 200,000 characters at most, under 6,000
   best); color only from the panel's theme variables (`--fg`, `--muted`, `--accent`,
   `--line`, `--surface`, with the page's background left transparent as `--bg` is), so a
   page reads in light and dark mode; everything that works; everything the sanitizer takes
   out, so the brain never relies on it; design rules (one idea, picture first, hierarchy,
   the accent on one thing, everything labelled, nothing clipped, shapes first and labels
   just after); and three worked examples of different kinds (a flow, a worked calculation
   as a chart, a
   comparison), written with the theme variables only. Tests check the brief states the
   panel's real size, names every theme variable the shell sets, has no fixed colors, and
   names every class of thing the sanitizer removes.
3. **The sanitizer widens only to things that can't load or run anything**
   (`PageSanitizer.swift`, run in Morse's script world on a parsed copy that never ran):
   - scoped `<style>` blocks: WebKit parses them (`CSSStyleSheet.replaceSync`), each rule is
     checked, and they're put back inside `@scope (#page)`, so they can't restyle Morse's
     panel or title; `@import` and `@font-face` rules are dropped;
   - SVG `linearGradient`, `radialGradient`, `stop`, `pattern`, `clipPath`, `mask`,
     `symbol`, `use`, `filter` and its primitives except `feImage`, and `textPath`;
   - CSS `@keyframes` and transitions; SMIL `animate`, `animateTransform`, `animateMotion`
     and `set`, only on an allowlist of looks and geometry attributes, with no `href`;
   - `foreignObject`, whose contents go through the same allowlist;
   - links between parts of the page: `href="#id"` on the SVG elements that use one, and
     `url(#id)`.

   Still taken out: every element not on the list (scripts, frames, links, forms, media,
   SVG `image` and `a`), `on…` handlers, `javascript:` in any attribute, `url()` to anything
   but `#id`, `image-set()`, CSS with backslash escapes (which could spell `url` another
   way), SMIL aimed at links, handlers or styles, and Morse's own ids (`panel`, `title`,
   `loading`, `page`) and `morse-` keyframes. The content rule that blocks every request,
   the CSP, page JavaScript off and Morse's separate script world are unchanged.
   `PageSanitizerTests` runs the real shell in a real web view: one test per newly allowed
   thing, and the bypasses (`url()` in a style block, a style attribute and a presentation
   attribute, `@import`, `@font-face`, CSS escapes, `image-set`, `xlink:href` on `animate`,
   SMIL on `href` and `onclick`, `javascript:` in every place, outside SVG images and
   `feImage`, Morse's ids and keyframes).
4. **Reduced motion:** the page's CSS animations and transitions are turned off and SMIL
   elements are taken out, so the page shows exactly as written; the brief tells the brain
   to write each element in its final look and animate toward it.
5. **The panel isn't changed here**: its size, look and place are another change's, and the
   brief follows whatever `BoardStyle.canvasPage` says (664 × 332 when this was written). A
   page a little too tall is scaled to fit, down to 85%. Rich pages are tight below about
   640 points wide: every worked example also fit an 824 × 472 page with room to spare.

No new network call, permission or dependency. The bench uses Savi's own keys, from the
Keychain (read with `/usr/bin/security`; macOS may ask him once) or his environment, never
printed or logged. No build session runs it.

**Call for Savi: may page JavaScript run inside the offline sandbox?** Recommendation:
**no, keep it off**; if pages need more, Morse adds its own declarative pieces instead.

- *What it would add.* Layout computed at run time (measuring text so nothing clips,
  placing labels), charts drawn from data with real scales, counters and choreographed
  sequences. Not interaction: the panel is click-through by design, so nothing could be
  clicked or hovered either way. CSS and SMIL already cover the motion in the run.
- *What it would cost.* The page is written by a model that reads the user's screen, so a
  web page on screen can steer what it writes (prompt injection). With script on, that text
  can run code in WebKit: the JavaScript engine and its JIT become reachable, the largest
  attack surface in a browser, where today only the HTML, CSS and SVG parsers are. The CSP
  and the content rule block page loads, but not every way out: WebRTC's ICE gathering
  sends UDP to servers a script names, which neither covers, and a script could fill memory
  or spin the CPU while the answer is spoken. It could also rewrite what Morse's shell
  shows, such as the title (the DOM is shared even though the script worlds aren't). Each
  has a fix (WebRTC off, a watchdog, the JIT off where macOS allows it), but each is one
  more thing to keep right on every WebKit update.
- *The alternative.* For what JS would add, Morse can ship small pieces in its own script
  world that the brain fills in with data, the way the board's catalog works: for example
  `<div data-morse="bars" data-values="…">`, laid out and animated by Morse's code, never
  the brain's. That keeps "the page runs nothing" true.

**Consequences.** Cloud answers that want a picture get a designed page: gradients, real
diagrams, charts that grow, flows that run, laid out for the panel. The prompt for cloud
brains is longer (about 14,200 characters against 5,500), the same for every question, so
provider prompt caching would cover most of the cost. The board is now only for brains on
this Mac. Pages take seconds to write; the voice covers the start with its intro, and the
steps wait for the page. Revisit the sanitizer if WebKit changes how `@scope` or
`CSSStyleSheet` serialize, and the brief if contact sheets show pages clipping or crowding.
