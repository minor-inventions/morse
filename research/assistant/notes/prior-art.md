# Prior art: voice assistants that see the screen and draw on it

Research date: 2026-12-08. Sources were fetched or searched on that date. Items marked **UNVERIFIED** come from a single secondary source, from search snippets I could not open, or from memory.

## TL;DR

- **Nobody big ships "talks and draws on your real screen" on the Mac.** The big assistants (ChatGPT, Claude, Gemini, Siri, Raycast) all *read* the screen on request. None of them annotates it. Highlighting exists only in narrow forms. Copilot Vision "Highlights" shows where to click in one shared Windows app. Gemini Live puts a white box around objects in the *camera* view. Gemini in Chrome can scroll to and highlight text in one tab.
- **The closest match is an indie open-source project, Clicky (farzaa/clicky).** It uses push-to-talk plus a screenshot per monitor. Claude replies with a `[POINT:x,y:label:screenN]` tag, and a blue triangle flies along an arc to the target while ElevenLabs speaks. It has about 7k GitHub stars and many forks (OpenClicky, Flicky, rickkdev/clicky). It points once per answer and does not draw.
- **Drawing while explaining exists only on canvases you own.** Examples: tldraw's agent kit and "Fairies", Excalidraw text-to-diagram, Copilot "Learn Live" whiteboard, Khanmigo diagrams, and research prototypes (DrawDash, a speech-synchronized Excalidraw paper). None of these draws over arbitrary apps.
- **The failure modes are well documented.** Wrong grounding (pointing at the wrong control), screenshots that go stale before the answer arrives, latency jitter, and above all the privacy backlash against always-on capture: Recall in 2024, then Signal, Brave and AdGuard blocking it in 2025. The products people accept are all capture-on-request with a visible indicator.

---

## 1. ChatGPT desktop (macOS)

**How it works**
- **Work with Apps (Nov 2024).** Reads content from a short list of apps (Notes, Notion, TextEdit, Quip, Xcode, Script Editor, VS Code variants, terminals) through the **macOS Accessibility API**, not screenshots. OpenAI notes that the screen reader reads text only, so ChatGPT can't see visual elements. https://help.openai.com/articles/10119604 · https://techcrunch.com/2024/11/14/chatgpt-can-now-read-some-of-your-macs-desktop-apps
- **Voice was pulled from the Mac app on 2026-01-15.** OpenAI said it wanted to "focus on more unified and improved voice experiences." https://9to5mac.com/2025/12/19/chatgpt-voice-mode-retiring-on-macos-app/
- **Voice returned on 2026-07-23 (build 26.715), running on GPT-Live**, OpenAI's full-duplex voice model, which reached phones on 2026-07-08. On macOS, **Screen context** (Settings > Voice) lets you say "Take a look at this." ChatGPT then captures an **appshot of the frontmost window**. Per OpenAI's docs, "An appshot can include the window's image and accessible text, including content outside the visible scroll area." It asks for Screen Recording and Accessibility permissions. Screen context is macOS-only, and only one voice chat can run at a time. https://learn.chatgpt.com/docs/features/voice · https://pondero.ai/news/2026-07-25-gpt-live-chatgpt-desktop/
- **No pointing, highlighting or annotation** appears in the voice docs or launch coverage.

**What's good**
- Capture on request, triggered by a spoken phrase. It combines pixels with accessibility text, so the model gets readable text even for content scrolled out of view.
- Full-duplex voice lets you interrupt. Agora measured GPT-Live (2026-07-10): about 205 ms faster at the median than Advanced Voice, with jitter (standard deviation) down from 489 ms to 104 ms, but about 500 ms *slower* to go quiet when interrupted. Their conclusion was that the latency mostly got redistributed and the real gain was steadier timing. https://prod.agora.io/en/blog/openai-didnt-publish-gpt-lives-latency-so-we-measured-it

**What's bad**
- Removing Mac voice for six months annoyed heavy users. The OpenAI forum has repeated feature requests for voice plus screen sharing in the new app. https://community.openai.com/t/add-voice-mode-with-screen-sharing-to-the-new-chatgpt-app/1387347
- The most repeated complaint in GPT-Live reviews was missing video and screen sharing at launch. Users also report that it misspells names said aloud. https://www.eesel.ai/blog/gpt-live-review (UNVERIFIED, from a search snippet)
- The accessible text can include off-screen content, so OpenAI itself warns users against sharing windows with sensitive information.

## 2. Google: Gemini Live, Gemini in Chrome, Gemini for Mac, Project Astra

**How it works**
- **Gemini Live (Android/iOS)** shares the camera or screen. Since **Aug 2025** (Pixel 10 launch on Aug 28, then other Android devices and iOS), *camera* sharing includes **visual guidance**, "highlighting things directly on your screen." Examples: picking which sneaker matches an outfit, or the right tool in a toolbox. Android Authority describes the highlight as a white-bordered rectangle (UNVERIFIED: page returned 403, from a search snippet). I found no source saying *screen* sharing gets highlights. https://blog.google/products/gemini/gemini-live-updates-august-2025/
- **Gemini in Chrome, Live mode.** Shares the current tab, or up to 10 recent tabs. While Gemini uses a page, **"its edges glow and its tab shows a glowing underline."** By voice you can ask it to **"scroll to or highlight relevant content"** ("Take me to…"). This is rolling out gradually, has no PDF support, and has per-permission toggles in Chrome settings. https://support.google.com/chrome/answer/16363185?hl=en
- **Gemini for Mac (2026-04-15).** Native app, Option+Space, can share a window for context. Google's post mentions no Live voice, pointing or privacy indicator. https://blog.google/innovation-and-ai/products/gemini-app/gemini-app-now-on-mac-os/ · https://9to5google.com/2026/04/15/gemini-app-mac/
- **Project Astra** is still described as a research prototype with trusted testers. Its features feed into Gemini Live. A 2025 demo had Astra highlighting the right recycling bin on screen. https://deepmind.google/models/project-astra/ · https://blog.google/technology/google-deepmind/gemini-universal-ai-assistant/
- **Circle to Search (Android).** The *user* draws a circle to point the model at something, the reverse of Morse's direction. UNVERIFIED in this pass (from memory: launched Jan 2024 on Pixel and Galaxy).

**What's good**
- The glowing edge plus tab underline is a clear "I'm looking at this" signal, and it stops when sharing pauses.
- The highlights are *in the user's own view*, sparing (one box), and tied to a concrete choice.
- Interrupting, pausing and switching sources mid-conversation are built in.

**What's bad**
- Highlighting is fragmented by surface: camera only on mobile, one tab in Chrome, nothing on the Mac app.
- Voice navigation availability is unclear (gradual rollout, region and age gates).

## 3. Claude (Anthropic)

**How it works**
- **Voice mode** works on all plans on mobile, web and Desktop, but Anthropic says it is "built to work best from your phone." It is not available in Cowork or Claude Code, which get dictation only. https://support.claude.com/en/articles/11101966-use-voice-mode
- **Quick entry on Mac** captures screenshots, shares app windows (needs Screen Recording) and does Caps Lock dictation. Screen sharing is separate from voice mode. https://support.claude.com/en/articles/12626668-use-quick-entry-with-claude-desktop-on-mac
- **Computer use on Mac (Mar 2026, research preview, Pro/Max).** Claude "will point, click, and navigate what's on your screen" to do the task itself, and it can run in the background. https://macrumors.com/2026/03/24/claude-use-mac-remotely-iphone
- **Claude in Chrome** became GA on 2026-08-26 for paid plans, and its side panel became a Cowork client. https://claude.com/changelog/claude-in-chrome-generally-available
- **No feature that points at or annotates the screen for the user to look at.** Computer use acts *for* you rather than *showing* you. (Clicky, in section 6, uses Claude as its pointing model.)

**What's good / bad**
- Good: pointing ability is evidently good enough for third parties to build on (Clicky, OpenClicky).
- Bad: voice and screen are separate entry points, and there is no "talk about what I'm seeing" loop on desktop.

## 4. Apple: Siri onscreen awareness, Visual Intelligence

**How it works**
- **The road there:** onscreen awareness and personal context were announced at WWDC 2024, then publicly delayed in March 2025.
- **Shipped with iOS 27 / macOS 27 ("Golden Gate") around 2026-09-14** as "Siri AI." Reporting says it is Gemini-backed and was waitlisted in beta. Siri reads screen text, UI elements and images. Apps take part through **App Intents**, the **UserActivity** API (one main item) and **View Annotations** (several visible items), plus Content Transfer to hand content to other apps. Images are processed on-device, and cloud requests go through Private Cloud Compute. English only. Not on EU iPhones/iPads under the DMA, but expected on the Mac in the EU. https://www.heise.de/en/news/iOS-27-Siri-finally-understands-what-s-on-the-screen-11338491.html · https://www.macrumors.com/2026/06/10/ios-27-siri-ai-hands-on/
- **Reviews.** MacStories: "onscreen awareness works far better from Spotlight than it does from the standalone Siri app," and the Siri app "was often confused by floating panels from apps like Dropover." Supported apps matter a lot, since apps without modern App Intents miss out. https://www.macstories.net/stories/macos-27-the-macstories-review/6/ · ChrisTechno: it sees your text but "doesn't mean it understands where you want to take it." https://christechno.com/2026/09/22/siri-macos-27-vs-gemini/
- **Visual Intelligence on screenshots (iOS 26, 2025).** The screenshot buttons open Ask/Search. **"Highlight to Search"** lets the *user* swipe over an area to focus the query, and it auto-detects objects. iPhone only; I couldn't confirm a Mac version. https://www.macrumors.com/guide/ios-26-visual-intelligence/
- **No Siri feature that points or draws** on screen was found. One report mentions a Mac shortcut to "highlight anything on screen and send it to Siri" (user-driven; UNVERIFIED detail).

**Lessons**
- Apple's route is semantic (app-declared entities), not pixel-based. That gives reliable grounding where apps opt in and gaps everywhere else.
- Floating panels confuse "what's on screen." Deciding *which window* the user means is a real problem.

## 5. Microsoft Copilot Vision, Highlights, Voice, Learn Live

**How it works**
- **Highlights (Insiders May 2025, US GA June 2025).** Share **one** app or browser window, then say "show me how…" (for example, turn on night light in Settings, add text in Clipchamp). Copilot **highlights where to click**, step by step, using "visual cues" on the shared window. It **does not click for you**. A stop button ends the highlights and returns to normal Vision. https://blogs.windows.com/windows-insider/2025/05/12/copilot-on-windows-windows-insiders-can-now-use-vision-with-2-apps-and-new-highlights-feature-with-1-app/ · https://blogs.windows.com/windowsexperience/2025/06/12/copilot-vision-on-windows-with-highlights-now-available-in-us/
- **Desktop Share (Insiders July 2025).** Share the whole desktop, and turn on Vision mid-voice-chat with the glasses icon. Highlights were **not** supported in the later text-input Vision release. https://blogs.windows.com/windows-insider/2025/07/15/copilot-on-windows-vision-desktop-share-begins-rolling-out-to-windows-insiders/ · https://blogs.windows.com/windows-insider/2025/10/28/copilot-on-windows-vision-with-text-input-begins-rolling-out-to-windows-insiders/
- **"Hey Copilot" wake word** went to Insiders in May 2025. I found no reception coverage.
- **Learn Live (Copilot Fall Release, Oct/Nov 2025).** A voice-led Socratic tutor with "visual cues and an interactive whiteboard," and the Mico avatar (wearing glasses) beside a virtual board. https://www.tomsguide.com/ai/copilot/forget-clippy-meet-mico-microsofts-friendlier-face-for-copilots-fall-release · https://www.testingcatalog.com/miko-tutor-copilot-appearence

**Reception**
- Windows Central headline: "It felt creepy, yet somewhat useful." The article body didn't load for me; the review describes accuracy and awareness as needing refinement. https://www.windowscentral.com/software-apps/windows-11/ive-tried-copilot-vision-it-felt-creepy-yet-somewhat-useful-heres-my-take
- Via secondary summaries, PCWorld found it "really helpful" where how-to articles fall short, but noted it can give confident wrong answers from partial visual cues (UNVERIFIED, secondary). https://windowsforum.com/threads/copilot-vision-for-windows-11-ai-powered-screen-assistance-review.370605/
- Still labeled "Copilot Labs," with region limits (US first, EU excluded).

**What the highlight is good for:** "show me how" in an unfamiliar settings UI is the clearest consumer use case for pointing at a screen anyone has shipped. It is opt-in per window and can be stopped.

## 6. Indie and open-source assistants that see the screen

| Product | How it sees | Points or draws? | Notes |
|---|---|---|---|
| **Clicky** (farzaa/clicky, MIT, about 7k stars; product "HeyClicky", clicky.so) | Push-to-talk (ctrl+option). On release, **one screenshot per monitor**, capped at 1280 px and labeled with screen number, cursor location and size. Audio goes to AssemblyAI streaming, text and images to Claude, reply to ElevenLabs. | **Yes, a pointer.** Claude ends its reply with `[POINT:x,y:label:screenN]` or `[POINT:none]`. The app clamps the point, scales it to display size, flips Y, adds the display offset, and puts the triangle *beside* the target, not on top. The triangle flies a quadratic bezier arc, rotates to face its direction and grows mid-flight. Replies are short and conversational, written for listening, and end with a suggested next step. | The prompt has to define the coordinate space. It can only point at what's legible in the downscaled screenshot. The Rundown notes it "can identify the wrong control," and agents misread state that changed after the screenshot. No accessibility tree, no agent loop. https://github.com/farzaa/clicky · https://raw.githubusercontent.com/farzaa/clicky/main/README.md · https://isaac-flath.kit.com/posts/point-and-talk-how-clicky-s-ai-interface-works · https://www.therundown.ai/tools/clicky · https://alphasignal.ai/repo/farza-s-open-source-clicky-hits-7k-stars-pointing-at-your-screen |
| OpenClicky, Flicky, rickkdev/clicky | Forks: native menu bar (OpenClicky), Electron cross-platform (Flicky) | Cursor overlay (full-screen transparent window) | https://github.com/jasonkneen/openclicky · https://github.com/jvaught01/flicky · https://github.com/rickkdev/clicky |
| open-codex-computer-use, AgentNotch, Hover | Computer-use MCP servers or agents | Yellow virtual mouse overlay; "cursor pals" | Overlay shows what an *agent* is doing, not to teach the user. Unmaintained status UNVERIFIED. https://github.com/harishkotra/hover · https://devpost.com/software/agent-notch |
| **Raycast** Screen Awareness (Aug 2026) and "Dictate to AI" (v2.11, Nov 2026) | Focused window content (Accessibility), selection and a screenshot (Screen Recording), **only when asked**. Dictate to AI joins voice to screen context. | No | The closest Mac competitor to "voice + screen," but answers are text. https://manual.raycast.com/ai/screen-awareness · https://9to5mac.com/2026/11/06/raycast-combines-voice-dictation-and-screen-awareness-in-new-ai-feature/ |
| **Highlight AI** | Screen context across apps, auto-detects action items | No | Mostly marketing material available. A Product Hunt commenter said neither Rewind nor Highlight "delivered on the product promise" (one opinion). https://highlightai.com/assistant |
| **Rewind / Limitless** | Continuous screen and audio capture into a local searchable record | No | **Meta bought Limitless on 2025-12-05.** Rewind's capture was turned off on 2025-12-19, and users had to accept new privacy terms. A cautionary tale for capture-everything products. https://9to5mac.com/2025/12/05/rewind-limitless-meta-acquisition/ · https://techcrunch.com/2025/12/05/meta-acquires-ai-device-startup-limitless/ |
| **Screenpipe** | Open-source continuous screen and audio recording, exposed to agents over MCP | No | Positions itself as the Rewind/Recall replacement. https://github.com/Colwilso/screenpipe (mirror) · https://screenpi.pe/blog/rewind-ai-alternative-2026 |
| **Littlebird** ($11M, Mar 2026) | Reads the screen continuously but **stores text, not screenshots**. Skips password managers and sensitive fields, has per-app exclusions, data in an encrypted cloud. | No | "We don't store any visual information." Text-only is pitched as less invasive. https://techcrunch.com/2026/03/23/littlebird-raises-11m-to-capture-context-from-your-computer-so-you-can-query-your-data/ |
| **Cluely** | An overlay hidden from screen share that listens and watches during calls and interviews | No, a text overlay | Backlash over "cheat on everything." Detection startups appeared (Truely). It later downplayed invisibility, saying enterprises disable it for legal reasons. A lesson in trust. https://techcrunch.com/2025/04/29/startups-launch-products-to-catch-people-using-ai-cheating-app-cluely/ · https://techcrunch.com/2025/07/09/why-cluelys-roy-lee-isnt-sweating-cheating-detectors/ |
| **Pieces** | Local "memory engine" with screen and audio permission (PiecesOS) | No | Vendor claims only. https://pieces.app/learn/ai-connector/raycast |
| **Omi desktop** | UNVERIFIED: no relevant results found | | |
| **Dia, Comet, ChatGPT Atlas** (AI browsers) | Page content in a sidebar; agents act inside the browser | UNVERIFIED: no source found for pointing or highlight overlays in their assistant modes | https://techcrunch.com/2025/07/09/perplexity-launches-comet-an-ai-powered-web-browser/ · https://stacker.com/stories/ai/ai-browser-comparison-2026-atlas-comet-dia-and-5-more-ranked-and-reviewed |

### LLMs drawing on a whiteboard while explaining

- **tldraw Agent Starter Kit.** The agent sees **both a screenshot and structured shape data**: "BlurryShape" for shapes in view, "FocusedShape" for detail, and "PeripheralShapeCluster" for off-screen groups. Actions are Zod-schema tool calls that **stream**, so shapes appear as each action finishes. It runs an agentic loop: after acting, it gets a fresh canvas view and checks its own work, up to 20 follow-ups. It can move its viewport and has review or critique modes. https://tldraw.dev/starter-kits/agent
- **tldraw "Fairies" (Fairydraw, Dec 2025; talks in 2026).** Agents get **a visible body**: little animated characters you can pick up and throw, which work in the background while you talk. https://gitnation.com/contents/agents-on-the-canvas-with-tldraw · https://www.ai.engineer/talks/sPUjIBH5Cwg-agents-on-canvas-in-tldraw
- **Excalidraw text-to-diagram.** Generates editable boxes and arrows from a prompt. Reportedly goes through Mermaid as an intermediate step (UNVERIFIED). https://youvenz.github.io/blog/2026-03-05-excalidraw-ai-text-to-diagram-for-research-workflows
- **Research.**
  - "Speech-Synchronized Whiteboard Generation" (arXiv 2603.25870, Mar 2026). Aligns Excalidraw element timestamps with word-level transcripts using dynamic time warping, then a fine-tuned Qwen2-VL predicts the next stroke *with an onset time*. Removing the transcript mainly hurts timing; removing canvas feedback mainly hurts geometry. The result tables in v1 are empty, and it is offline only. https://arxiv.org/html/2603.25870v1
  - DrawDash (arXiv 2512.01234). A proactive tldraw assistant that listens to the lecturer and *previews* a diagram refinement, accepted with **Tab**. It triggers on speech pauses and visual stability. Its demos showed real errors: a wrong arrow, labels overlapping arrows, dropped detail. No user study. https://arxiv.org/html/2512.01234v2
- **GPT-4o and Khan Academy demo (2024-05-13).** Sal Khan's son shared his iPad screen, the model tutored him through a sine problem, and he drew on the screen to answer. Critiques: GPT-4o "seems eager to fill the silent void, thus interrupting" the student (Cognitive Resonance). Dan Meyer (2024-05-15) argued the tutor chops ideas into memorizable steps and waits to be asked rather than inviting thinking. Khan later wrote that only now are models capable of working with visuals outside a demo. https://edsurge.com/news/2024-06-04-should-chatbots-tutor-dissecting-that-viral-ai-demo-with-sal-khan-and-his-son · https://buildcognitiveresonance.substack.com/p/pedagogy-of-the-omnimodal · https://danmeyer.substack.com/p/chatgpt-4o-will-be-great-for-certain · https://blog.khanacademy.org/khanmigos-first-chapter-changed-how-i-think-about-ai-a-note-from-sal-khan/
- **Khanmigo interactive diagrams (Gemini plus Google.org, back-to-school 2026).** Diagrams that guide students through concepts in the moment. https://blog.google/products-and-platforms/products/education/khan-academy-back-to-school/

## 7. Synthesis: what makes on-screen drawing feel right or wrong

### Feels intuitive
1. **The mark lands just before the words.** People's pointing gestures start about **370 ms before the word they refer to**, and pointing helps listeners most when the cue *precedes* the spoken label. Gesture strokes lead their words by about 0.45 s on average, and that lead predicts how fast listeners respond. For Morse: animate the pointer to the target slightly *ahead* of the TTS reaching the noun ("this button…"), never after. https://www.cambridge.org/core/product/3ED8481103D3C0AE5918C7C2FAFA5E33 · https://pure.mpg.de/pubman/item/item_3565972_2/component/file_3565973/TerBekke_Drijvers_Holler_2024_hand%20gestures%20have....pdf (the 370 ms figure is a secondary citation of Donnellan et al. 2022)
2. **A cursor-like body.** Clicky's flying triangle and tldraw's Fairies both give the AI a *pointer with presence*, so motion reads as "someone showing you" rather than "UI changed." The arc, the rotation toward the direction of travel, and sitting *beside* the target (not covering it) are deliberate choices.
3. **Restraint.** Gemini draws one box around one choice; Copilot draws one highlight per step. Clicky lets the model say `[POINT:none]` and keeps replies to one or two sentences.
4. **Clear "I'm looking" state.** Chrome's glowing edges and underline, Copilot's glasses icon and stop button. Capture is per request ("Take a look at this", hotkey release).
5. **Easy dismissal.** Copilot's stop button ends highlights without ending the conversation. DrawDash makes AI edits *proposals* accepted with one key.
6. **Pixels plus semantics.** ChatGPT's appshot (image plus accessibility text), tldraw (screenshot plus shape data) and Apple (View Annotations) all combine the two. Pixel-only pointing (Clicky) is the version reported to hit the wrong control.

### Feels bad
1. **Wrong grounding said with confidence.** Clicky "can identify the wrong control." Copilot Vision gives confident wrong answers from partial cues. A wrong pointer is worse than none, because the user trusts the visual.
2. **Stale screenshots.** The screen changes between capture and answer, so the agent misreads state (The Rundown on Clicky). Pointing at coordinates from a screenshot taken seconds ago breaks if the user scrolled.
3. **Latency jitter more than average latency.** Agora's GPT-Live data shows steadier timing was the real improvement users noticed. A slow yield when interrupted (about +500 ms) is a regression people feel.
4. **Talking over the user.** The GPT-4o tutor "eager to fill the silent void." Proactive suggestions triggered on pauses (DrawDash) risk the same.
5. **Always-on capture is creepy.**
   - Recall (2024) stored screenshots unencrypted, TotalRecall exploited it, the launch was delayed and it was made opt-in. https://www.malwarebytes.com/blog/news/2024/06/microsoft-recall-delayed-after-privacy-and-security-concerns
   - In 2025, Signal set a DRM flag to block it, which broke screen readers. Brave and AdGuard blocked it by default. https://engadget.com/ai/brave-and-adguard-now-block-microsoft-recall-by-default-152601475.html · https://www.techspot.com/news/108817-privacy-apps-signal-brave-adguard-push-back-against.html
   - Rewind's capture disappeared when Meta bought the company. Even Copilot's per-window Vision got "felt creepy" headlines.
   - Littlebird markets "text only, no visuals" as the less invasive option.
6. **Invisible overlays erode trust.** Cluely's "undetectable" overlay became a scandal. On-screen AI should always be visible to the user, and in screenshots and screen shares.
7. **Whiteboard accuracy.** AI-generated diagram edits introduce wrong arrows and overlapping labels (DrawDash demos). For teaching, a wrong diagram does real harm.

## Lessons for Morse

1. **Start with pointing, then add drawing.** A single pointer, Clicky-style, with a ring or underline on the target is the proven core. Circles, highlights and arrows come second. A whiteboard sketch is a separate canvas window (tldraw-style), not ink over other apps.
2. **Ground with the accessibility tree first, pixels second.** Morse already reads on-screen code names through Accessibility (ADR 0017/0019). Have the model point at **element IDs**, with frames from the AX tree, and fall back to screenshot coordinates only when there's no AX element. This attacks "wrong control" and "stale screenshot" together, because frames can be re-read at draw time.
3. **Re-check before drawing.** Just before showing a mark, re-read the element's frame. If the window moved or scrolled, or the element is gone, move the mark or drop it. Never draw at stale coordinates.
4. **Lead the words by about 300–400 ms.** Put a point or mark event in the response stream right before the referring phrase. Start the pointer flight so it arrives as TTS reaches the noun.
5. **Fewer marks.** At most about one active mark per spoken sentence. Fade old marks as the next one appears. Let the model say "no mark" (`[POINT:none]`). Short spoken answers by default.
6. **Never cover content.** Place the pointer beside the target, use outlines rather than fills, keep the overlay click-through, and fade everything out a few seconds after speech ends.
7. **One look per request, visibly.** Capture only after "Hey Morse" plus the request. Show it in the menu bar mark and pill (ADR 0004/0011) the whole time Morse is looking. No background capture or screen history. Name the window being read, which avoids the floating-panel confusion MacStories saw.
8. **Easy to dismiss.** Esc, or saying "stop", clears all marks and stops speech immediately. Measure how long it takes to go quiet when interrupted; GPT-Live regressed exactly there.
9. **Measure what users feel.** Wake word to first audio, first audio to first mark, and jitter (p90 minus p50), not only medians. Add these to the scoreboard.
10. **Keep the overlay visible to the user and in screenshots.** It is honest (the Cluely lesson) and doubles as PR evidence.
11. **Privacy is the product.** Recall, Rewind's sale to Meta and Cluely show that "sees your screen" can sink a product. Morse's stance is local-first, request-only, and the one opt-in model call; it should say so on screen. Screenshots that leave the Mac are a new kind of data leaving and need an ADR. Prefer sending AX text over pixels when that's enough (Littlebird's point).
12. **Don't build a Socratic tutor by default.** The Khan/GPT-4o critique shows that interrupting and step-chopping annoy. Answer what was asked and leave silence alone.
13. **Competitive gap.** As of Dec 2026, no major Mac assistant points or draws on the real screen. Clicky is the only well-known one, and it's cloud-only. A local-first, AX-grounded version is open ground.
