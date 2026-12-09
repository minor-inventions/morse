---
status: accepted
date: 2026-12-09
deciders: [Savi]
note: "Savi accepted call 1 on 2026-12-09 (canvas brief v3 with semantic colors first). Calls 2 and 3 (the image capability and its providers) are deferred until brief v3 is live; decision 2 stays a proposal until then. No paid bench runs for now: he tests live. Decision 1 is built (brief v3, CanvasTheme hues, tests)."
area: [ui, pipeline, privacy]
supersedes: []
extends: [0039, 0038]
related: [0026, 0036, 0041]
code: [Packages/MorseKit/Sources/MorseModels/Assistant.swift, Packages/MorseKit/Sources/MorseAgent/Capabilities/CanvasBrief.swift, Packages/MorseKit/Sources/MorseOverlay/CanvasTheme.swift, Packages/MorseKit/Sources/MorseOverlay/PageShell.swift, research/assistant/visuals/brief_local.py, docs/research/rich-visuals.md, research/assistant/rich-visuals/]
---

# 42. Cloud canvases draw the thing itself in a semantic palette now, and can ask for one generated illustration later from a provider the user picks

**Context.** Savi compared Morse's canvas with a ChatGPT chat about how a fridge and a car
work, and found ChatGPT's pictures much richer. The research
([`docs/research/rich-visuals.md`](../research/rich-visuals.md)) took that chat apart:

- The fridge is a **generated image** (ChatGPT Images), a raster with its labels painted in.
- The car, the four-stroke engine and the drivetrain are **SVG the model wrote**, about
  3 KB each (the car is 2,950 characters: 4 paths, 15 rects, 9 circles, 7 labels), inside
  OpenAI's component layout ("GPT-6 with Intelligent UI", 2026-10-07).
- Thirteen of the sixteen visuals are **pictures, not drawings**: twelve web image search results (the
  photos and the cutaway cars) and the fridge.

ChatGPT's car SVG passes Morse's sanitizer and renders on the canvas unchanged. What keeps
Morse's pages plain is the brief: its examples are all boxes, flows and bars, it never asks
for the object itself, and color is limited to five theme variables with "the accent on one
thing at a time". ChatGPT colors each system (engine red, fuel green, power amber) and adds a
legend.

For painted pictures, the cloud providers today run from about 2 s (FLUX) and 4 s (Google's
Nano Banana 2 Lite) to about 20 s (OpenAI gpt-image-2.5-flare), at $0.015 to $0.07 an image.
Only OpenAI streams partial images. FLUX.2 klein running on this Mac took
about 23 s an image (1024 × 768, 4 steps, 9 GB of memory), and its labels were made-up
words. Apple's `ImageCreator` is deprecated.

**Decision.** Decision 1 is accepted. Decision 2 is a proposal, deferred until brief v3 is live (see the note).

1. **Canvas brief v3 (no new network call).**
   - A worked example that draws a physical thing: its outline, the parts where they sit,
     leader-line labels and a legend.
   - The rule "for a machine or an object, draw the object and label its parts".
   - Six semantic colors in the theme, named for their hue: `--red`, `--amber`, `--green`,
     `--teal`, `--blue`, `--purple` (built with these names; `--c1` to `--c6` was the first idea). Each is solid per light and dark
     mode and contrast-checked on the frame like `--accent` (ADR 0041).
   - The brief says "one color per system, the same color for the same thing, with a
     legend". The accent keeps meaning "what the voice is on".
   - Tests check that the brief names every color variable the shell sets. It's measured
     with `rich-canvas.sh` plus the car and fridge questions before it ships.
2. **An image capability, built only if Savi says yes to call 2.** It's a show capability
   under ADR 0038. In the canvas page the brain writes one slot,
   `<figure data-morse-image="a description of the picture">`. Morse sends only that
   description to an image provider and fills the slot with a `data:image` URL, which the
   sandbox already allows. With a provider that streams, partial images are shown as they
   arrive. The spoken intro and the page's SVG cover the wait, and the steps don't wait for
   the image. At most one image per answer.
   - *What's sent:* the brain-written description, capped at 600 characters, to the provider
     the user picked, with their own key (Keychain, as ADR 0026). Never the transcript, never
     screen text or screenshots.
   - *When:* only when the user has turned images on in Settings *and* already uses a cloud
     brain, so no one who keeps answers on the Mac starts sending words out.
   - *Off by default.* A key the user hasn't added means no image, silently, and the page
     shows without the slot.
   - *Logged:* counts and timings only (asked, first pixels, final, failed), never the
     description.
   - *Cost:* shown in Settings next to the provider (about 2–7 cents an image today).
   - Providers sit behind one `ImageProvider` protocol (describe → stream of images), like
     speech and voice providers (ADR 0034, 0033).
3. **Not part of this ADR:** web image search (a separate call, with its own copyright
   questions), local diffusion as a default (too slow for a spoken answer, poor at labels),
   and Apple's `ImageCreator` (deprecated).

**Calls for Savi.**

1. **Brief v3 with semantic colors first?**
   - Yes: brief v3 now, then measure, before any image work. *(recommended)*
   - Brief v3 and the image capability together.
   - Keep the brief as it is.
2. **A new network call for generated images?**
   - Yes, opt-in, off by default, only alongside a cloud brain, sending only the brain's
     description. *(recommended, after brief v3 is measured)*
   - Not now.
   - Yes, and also offer it with local brains.
3. **Which providers Morse offers.** Listed neutrally; the research has prices, speed and
   data terms. Pick any:
   - OpenAI (gpt-image-2.5 / 2.6: the only one that streams partial images; best painted
     labels; slowest).
   - Google (Nano Banana 2 Lite / 2.1 / Pro: about 4 s for Lite; no streaming).
   - Black Forest Labs (FLUX 3.1 Fast and FLUX.2: about 2 s, cheapest; weaker labels).
   - Recraft (V4.1 raster, or vector SVG at $0.08).
   - On this Mac (FLUX.2 klein through MLX: free and private, tens of seconds, a multi-GB
     download).
   - Recommendation on shape, not on the provider: one protocol and start with one provider
     Savi picks. The user picks among what's built.
4. **Before deciding** (skipped for now: Savi tests live instead), run `python3 -I research/assistant/rich-visuals/bench_images.py`
   (keys from the environment only; it prints the estimate, about $1.10 for every provider,
   and asks y/n) to see real first-pixel and final times on your keys.

**Consequences.** Brief v3 costs about a thousand more prompt tokens (cached) and six color
tokens to keep contrast-safe in both modes. It brings cloud pages close to ChatGPT's car and
drivetrain with no new call. The image capability would make Morse send something new off
the Mac. That's why it's opt-in, limited to a brain-written description, tied to a cloud
brain the user already chose, and behind one protocol. Painted labels can be wrong
(misspellings, made-up parts), so the brain's SVG keeps the facts and the image is
illustration. Revisit if the brief v3 contact sheets still look plain, if a provider adds
streaming or drops under 2 s with good labels, or if a local model gets fast enough to cover
inside the spoken intro.
