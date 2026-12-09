# Rich visuals: how ChatGPT drew the fridge and the car, and how Morse gets there

2026-12-09. Research only, nothing built. Proposal: [ADR 0042](../adr/0042-cloud-canvases-draw-the-thing-itself-in-a-semant.md) (proposed).

Savi shared a ChatGPT chat ([link](https://chatgpt.com/share/6b198bab-d970-83e8-b88b-f20dc8dc970a))
with two questions, "How do refrigerators work? Can you draw it out for me?" and "How does a
car run?", and asked what ChatGPT uses, because its pictures are much richer than Morse's
canvas and it "actually drew a car".

**Short answer.** Three different things, mixed:

1. The fridge is a **generated image** from ChatGPT's image model, a raster picture with its
   labels painted in.
2. The car, the four-stroke engine and the drivetrain are **SVG the model wrote itself**,
   about 3 KB each, inside OpenAI's new answer layout ("GPT-6 with Intelligent UI",
   2026-10-07): a tree of components such as cards, rows, a segmented control, a table and
   SVG.
3. The engine photos, the gearbox, the radiator and the two cutaway cars at the end are
   **web image search results**, proxied through OpenAI with the source site's name on them.

No Mermaid, no Python or matplotlib, no canvas.

The car SVG is well within what Morse's canvas already renders (rendered below). The gap
there is the canvas brief, not the renderer. The fridge-style illustration and the photos
need something Morse doesn't have: an image model, or image search, and either one is a new
network call.

## 1. What's in the chat, and how each was made

Screenshots are in [`rich-visuals/chatgpt/`](rich-visuals/chatgpt/). They were taken from
the share page in a logged-out browser on 2026-12-09, and the DOM was read with the
browser's tools.

| # | Visual | How it was made | Evidence |
|---|---|---|---|
| 1 | "How a Refrigerator Works" infographic ([01](rich-visuals/chatgpt/01-fridge-generated-image.jpg), [00](rich-visuals/chatgpt/00-fridge-in-chat.jpg)) | **Image generation** (ChatGPT Images; the version is inferred, 2.6 being current since 2026-11-04) | **Confirmed:** alt text "Shared image created with ChatGPT", a "Download image" button, a 1448 × 1086 raster in a `data-public-image-card`, and the answer has no text at all. **Inferred:** the look (hand-drawn style, painted text with small glitches such as "the room (warms the air)") is the gpt-image family's. |
| 2 | Labelled side view of a car: battery, engine, transmission, driveshaft, differential, fuel tank, with a legend ([02](rich-visuals/chatgpt/02-car-svg.jpg), [car.svg](rich-visuals/chatgpt/car.svg)) | **SVG written by the model**, in an Intelligent UI `svg` component | **Confirmed:** `data-d-component="svg"`, `viewBox="0 0 360 265"`, 2,950 characters, 4 paths, 15 rects, 9 circles, 7 texts and one arrow marker. Integer coordinates, a marker id named `cararrow`, Tailwind palette hexes (`#ef4444`, `#eab308`, `#94a3b8`). The legend and caption are separate `text`/`caption` components. **Inferred:** the model wrote the coordinates (no tool or library would name a marker `cararrow` or place parts by hand like this). |
| 3 | Four-stroke engine, "select each stage", 1 of 4 ([04](rich-visuals/chatgpt/04-four-stroke-stepper-svg.jpg)) | **SVG + components**: a `segmented-control`, a `badge` ("1 of 4"), Previous/Next `button`s and one SVG per stroke | **Confirmed:** the component names in the DOM. |
| 4 | Drivetrain: engine → gearbox → driveshaft → differential → wheels ([06b](rich-visuals/chatgpt/06b-drivetrain-svg.jpg)) | **SVG written by the model** | Same as 2: 340 × 270, about 2.3 KB. |
| 5 | Battery, starter motor, ECU, cooling, oil, alternator, exhaust, brake thumbnails; the engine block, the gearbox, both cutaway cars ([03](rich-visuals/chatgpt/03-start-button-image-search.jpg), [05](rich-visuals/chatgpt/05-engine-image-search.jpg), [06](rich-visuals/chatgpt/06-transmission-image-and-table.jpg), [07](rich-visuals/chatgpt/07-systems-and-ev-photos.jpg)) | **Web image search** | **Confirmed:** 12 `image` components served from `images.openai.com/static-rsc-4/…?purpose=inline`, each alt text is the *source page's* title (for example "Technical illustration, Beau and Alan Daniels" for the cutaway petrol car, "Diskuze: … Auto.cz" for the gearbox), and a badge names the site (`auto.cz`, `naurok.com.ua`). These are other people's photos and illustrations. |
| 6 | Gear table, numbered lists, cards ([06](rich-visuals/chatgpt/06-transmission-image-and-table.jpg), [08](rich-visuals/chatgpt/08-gas-vs-electric.jpg)) | **Components**: `table`, `list`, `card`, `grid` | Confirmed from the DOM. |

The whole car answer is one component tree: 71 `text`, 27 `box`, 14 `row`, 15 `list-item`,
12 `image`, 12 `loading-block`, 9 `title`, 7 `divider`, 6 `caption`, 3 `svg`, and one each
of `card`, `table`, `segmented-control` and `badge`. OpenAI's release notes describe this:
on 2026-10-07, "GPT-6 with Intelligent UI… can now combine text, visuals, and interactive
elements to fit your question, from side-by-side comparisons and diagrams to tools you can
use directly in the conversation… It can choose the format automatically." Image search
results inline in answers date from November 2025. Voice mode shows "image search results,
widgets… and more" alongside spoken answers. GPT-Live-1 (July 2026) can "show visual results
through supported widgets"
([release notes](https://help.openai.com/en/articles/6825453-chatgpt-release-notes)).

**What makes it feel rich**, in order of how much it matters, by eye:

1. **Real pictures of real things.** Thirteen of the sixteen visuals are photos or a painted
   illustration. Morse's canvas can show neither.
2. **Drawing the object, not boxes about it.** The car SVG is the car's silhouette with each
   part where it really sits, joined to its label by a leader line. Morse's brief asks for
   flows, charts and comparisons, and its three worked examples are all boxes and bars, so
   cloud brains draw boxes.
3. **Color that means something.** Six hues, one per system (engine red, fuel green, power
   amber), with a legend. Morse's brief allows five theme variables and "the accent on one
   thing at a time", so its pages are near-monochrome by design.
4. **Several visuals per answer**, each next to its paragraph. Morse shows one page beside a
   short spoken answer, which is right for voice. Its `[[step n]]` already does what the
   four-stroke stepper does, timed to the voice instead of a Next button.

## 2. ChatGPT's car, on Morse's canvas

![ChatGPT's car SVG, unchanged, in Morse's canvas (dark mode, glass panel from ADR 0041)](rich-visuals/morse-canvas-car.png)

ChatGPT's car SVG, unchanged, as a canvas answer, drawn by `morse-marks --stills` in the real
locked-down web view with this branch's shell (main after #125). Every part survives the
sanitizer: the paths, the arrow marker, the dashed fuel line and the labels. It reads well
on the dark frame because its colours are mid-tones at low opacity. It uses fixed hex
colours, though, which the brief forbids so that pages work in both modes.

[A naive port to the five theme variables](rich-visuals/morse-canvas-car-themed.png) shows
why the brief needs more colours. Mapping the tyres to `--fg` and the hubs to `--surface`
turned the wheels white in dark mode, and everything that wasn't a system color went the
same grey. A small semantic palette, solid per mode, fixes this without fixed colours
(recommendation 1).

## 3. Options for Morse

Prices and speeds were read from the providers' docs and pricing pages, and from two
benchmark sites, on 2026-12-09. "AA" is
[Artificial Analysis](https://artificialanalysis.ai/image/leaderboard/text-to-image), and
"img.ly" is [img.ly's benchmarks](https://img.ly/ai-benchmarks), a single third party
reporting median latency. Seconds are for one roughly 1K image.

### Image generation APIs (cloud, the user's own key)

| Provider · model | $ / image | s / image | Streams partial images | Labels in the picture | Output | Data use (API) |
|---|---|---|---|---|---|---|
| OpenAI gpt-image-2.5-flare / 2.6-flare, sunburst ([guide](https://developers.openai.com/api/docs/guides/image-generation)) | ≈ $0.02–0.06 at medium, $0.21 at high/max | 21 (2.5-flare, img.ly); "up to 2 minutes" for complex prompts (OpenAI) | **Yes**, `partial_images` 0–3, 100 output tokens each | Best of the group; OpenAI still warns about "precise text placement" | JPEG, PNG, WebP; **SVG on 2.6** (no streaming; a raster is drawn first, then traced by a second model, and both are billed) | No training; 30-day abuse logs; zero retention by arrangement |
| Google Nano Banana 2 Lite / 2 / 2.1 / 3, Pro ([pricing](https://aistudio.google.com/docs/pricing)) | $0.034 (Lite, 2.1, 3), $0.067 (2), $0.134 (Pro) | 4 (Lite), 18 (2.1), 23 (Pro), img.ly | No (not documented) | Pro and 2.1 strong; Lite good | Raster | Paid tier: not used to improve products |
| Black Forest Labs FLUX 3.1 Fast / Quality, FLUX.2 pro / flex / klein ([pricing](https://bfl.ai/pricing)) | $0.015–0.07 | ~2 (FLUX.2, img.ly) | No | Good (flex is pitched for type) | Raster | Not checked |
| Recraft V4.1, Vector ([pricing](https://www.recraft.ai/docs/api-reference/pricing)) | $0.035 raster, **$0.08 vector** | 11 raster (img.ly); vector unmeasured | No | Strong | **Native SVG** | Not checked |
| Others: Ideogram 4.x ($0.06–0.10, strong type), xAI Grok Imagine Image 2.0 ($0.06), Seedream 5.5 ($0.02), Qwen-Image 3.0 ($0.03) | | | | | Raster | |

Imagen 4 appears retired from the Gemini API, and gpt-image-1 is shut down. Midjourney still
has no public API. Every provider in the table takes the user's own key directly, with no
middleman.

### Local generation on this Mac (M4 Pro, 24 GB)

Measured here, with nothing else running:

- **Setup:** FLUX.2 klein 4B (Apache-2.0), 4-bit, 4 steps, 1024 × 768, through mflux 0.24
  on MLX (`bench_local.sh`).
- **Speed:** 22.5, 23.4 and 23.3 s per image, counted from launching the command, so each
  includes about 4 s of loading the model. The 4 steps themselves take 18 s (4.6 s a step).
  A model kept loaded would take about 18 s at this size and roughly a quarter of that at
  512 × 384.
- **Memory and disk:** peak 9.0 GB of memory, and a first download of several GB.

| Fridge | Car | Four-stroke |
|---|---|---|
| ![](rich-visuals/local/flux2-klein-4b-0.jpg) | ![](rich-visuals/local/flux2-klein-4b-1.jpg) | ![](rich-visuals/local/flux2-klein-4b-2.jpg) |

The look is fine; the words are not. The fridge's labels are made-up words ("Refiricator",
"Ekevaito ia fieoes"). The car came out as a nice cutaway with no labels at all, and its
parts sit in made-up places. A local model could serve as the *look* behind SVG labels the
brain writes beside it. Even then, it's slower than a whole spoken answer, it needs 9 GB of
memory while a local brain is also loaded, and Morse would have to ship a multi-GB download.
It's not a default.

Other published numbers on Apple silicon (not measured here): FLUX.1 schnell at 1024², 2
steps, about 20 s on an M3 Max ([mflux](https://pypi.org/project/mflux/)); FLUX.2 klein 9B
needs about 29 GB, too much for 24 GB.

Apple's on-device `ImageCreator` (Image Playground) is out: it has three cartoon styles,
avoids text, and Apple deprecated it in June 2026, with apps that use it breaking on macOS 27
([Apple](https://developer.apple.com/news/?id=dz9wvq0r)).

### Richer vector drawing by the brain (no new network call)

- **What "drew a car" takes as SVG:** 2.9 KB, about 35 shapes and 6 labels. That fits the
  canvas brief's "under 6,000 characters is good" with room for a legend and steps, and at
  cloud-brain speeds it takes about one to two seconds more of writing than a flow diagram.
  Everything in it (paths, quadratic curves, markers, dash arrays, text) passes the sanitizer
  (ADR 0039).
- **Frontier models are good at schematic, labelled SVG and weak at illustration-grade
  realism.** No current head-to-head ranking exists. VectorGym (March 2026) still finds
  "significant performance gaps"
  ([arXiv 2603.29852](https://arxiv.org/abs/2603.29852)), and Simon Willison's pelican test is
  a toy that is now in training data. The SVG streams in token by token, which suits Morse's
  page streaming.
- **Icon or illustration libraries the brain composes** (for example a set of 200 MIT or CC0
  SVG parts: compressor, coil, battery, wheel, piston). Morse would ship them inside the app
  and expand `<use href="#morse-icon-battery">`, so nothing loads. This gives drawings a
  consistent house style for the price of a few hundred KB, but objects outside the set still
  fall back to hand-drawn SVG. Worth a later experiment, not a first step.

### Hybrids

- **The canvas page with an image slot.** The brain writes the page as today and leaves one
  slot, `<figure data-morse-image="a cutaway fridge with its compressor and coils labelled">`.
  Morse sends that description (only that) to the user's image provider. With OpenAI the slot
  fills with partial images as they come and then the final one, as a `data:image` URL, which
  the sandbox already allows. The spoken intro and the SVG parts of the page cover the wait.
- **SVG for labels, image for the look.** The brain draws arrows, labels and steps in SVG
  over an unlabelled generated illustration. Labels stay crisp and correct, and `[[step n]]`
  still lights parts. The catch: the brain doesn't know where things are in a picture it
  hasn't seen. It works when the labels sit beside the picture (callouts in a legend) rather
  than on it, unless the image is sent back to a vision model, which costs another round trip.

### Image search (photos of real things)

Showing photos of real parts, like ChatGPT's radiator and alternator, needs a search API
(Brave, Bing, Google Programmable Search, SerpAPI and others) and fetching other people's
images. That is a new network call and a copyright question: ChatGPT shows the source site's
name on every image. It has the best "real thing" payoff per second (results come back in
under a second), but it's a separate decision from image generation. This research doesn't
propose it.

## 4. Comparison for Morse's case

Morse's case: a spoken answer of 10–25 s, a 664 × 420 page, light and dark.

| Approach | Looks | First visible pixels after the page starts | Cost / answer | Privacy | Sandbox fit |
|---|---|---|---|---|---|
| Canvas today (ADR 0039) | Clean boxes, near-monochrome | ~1–2 s (streams) | Brain tokens only | No new call | Native |
| **Canvas brief v3**: draw the object, a semantic palette, legend | Like ChatGPT's car and drivetrain | ~1–2 s (streams) | +~1k tokens a page | No new call | Native: needs only new theme variables |
| + **Image slot, OpenAI streaming** | Like the fridge | First partial ≈ a few s (unmeasured), final ≈ 20 s (2.5-flare) | ≈ $0.02–0.06 | New call: a brain-written description to OpenAI | `data:image` already allowed |
| + Image slot, Nano Banana 2 Lite | Close to the fridge | ≈ 4 s, all at once | ≈ $0.034 | New call to Google | Same |
| + Image slot, FLUX 3.1 Fast | Good illustration, weaker labels | ≈ 2 s | ≈ $0.015 | New call to BFL | Same |
| + Vector slot (Recraft, OpenAI 2.6 SVG) | Flat vector art | 10 s or more, no streaming | $0.08–0.12 | New call | Needs sanitizing like brain SVG; colors are fixed, not themed |
| Local FLUX.2 klein | Decent illustration, poor labels | ~23 s measured (1024 × 768, model load included), no partials | Electricity | No new call | Same |
| Image search | Real photos | < 1 s + fetch | Search API fees | New call + other people's images | `data:image` after Morse fetches it |

## 5. Recommendation

1. **First, canvas brief v3, with no new network call.** Most of the car answer's richness is
   reachable now.
   - Add a worked example that draws the *thing itself*: a cutaway or side view with parts
     where they sit, leader-line labels and a legend, ported from the pattern above, not
     copied.
   - Add a rule: "when the question is about a physical object or machine, draw the object,
     then label its parts".
   - Add a small **semantic palette** to the theme, for example `--c1` to `--c6` (red, amber,
     green, sky, violet, slate), each solid per light and dark mode and contrast-checked on
     the frame as ADR 0041 does for `--accent`. Say in the brief "one color per system, the
     same color for the same thing, with a legend". The accent stays for what the voice is
     on.
   - Measure it with the 30 questions and `rich-canvas.sh`, plus "how does a car run" and
     "how does a fridge work".
2. **Then an image slot, opt-in, with a provider the user picks and their own key.** It's a
   new *show* capability per ADR 0038: a `data-morse-image` slot in the canvas page (or an
   `[[image "…"]]` tag for brains without the canvas). Morse fulfils it, off by default, and
   only for users who already send their questions to a cloud brain. It sends only the
   brain-written description, and never screen text or the transcript. Providers to offer,
   listed neutrally in section 3: OpenAI, Google, Black Forest Labs, Recraft, and later a
   local model. Savi picks which, and the user picks among them. Run
   `bench_images.py` first to see the real first-pixel times on his keys.
3. **Not now:** local diffusion as a default (too slow for a spoken answer and poor at
   labels), Apple `ImageCreator` (deprecated), and image search (a separate ADR if wanted).

## 6. How to measure (all of it run by Savi, nothing paid run by a session)

- `research/assistant/rich-visuals/bench_images.py`: the same three pictures (fridge, car,
  four-stroke) from each provider whose key is in the environment (`OPENAI_API_KEY`,
  `GEMINI_API_KEY`, `RECRAFT_API_KEY`, `BFL_API_KEY`). It prints the estimate first (about
  $1.10 with all four) and asks y/n. It records the seconds to the first partial image and to
  the final one, and saves every image. Keys are read only from the environment, never from
  the Keychain, and never printed.
- `research/assistant/rich-visuals/bench_local.sh`: local FLUX.2 klein through mflux. Free,
  and run here (results above).
- `research/assistant/rich-visuals/results/chatgpt-car.jsonl`: ChatGPT's car as a canvas
  answer, as-is and themed, drawn with `morse-marks <out> --stills <file> --approach canvas`.
