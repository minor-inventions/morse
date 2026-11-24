# Taste: so it doesn't look AI-made

Left to itself, a model draws the average of everything it has seen: Inter, a centered
column, identical bordered cards, one colored button. Anthropic calls this distributional
convergence. Each choice on its own is fine. Seen together, they read as a design nobody
decided. The fix is to decide everything on purpose, before drawing, and then check the
drawing against a list of the defaults.

## 1. One reference, written down

- Savi names **one primary reference**: an app whose feel we want (today: Granola). Write
  down 4 to 6 traits we're taking from it, in concrete terms ("serif only for the one
  display line, regular weight", not "elegant").
- Other apps may lend **one or two details each**, named ("from Wispr Flow: generous
  editorial margins"). Averaging several references is itself a tell.
- Take principles, never their assets: no copied logos, illustrations, exact palettes or
  typefaces they license.
- Look at real screenshots, not memory. Savi's teardowns on his portfolio come first.

## 2. A token plan before any frame

Write `tokens.md` in the working folder. Every frame uses only these values.

```markdown
## Color (4–6, named by job)
- paper:   <hex>  window background, tinted, never pure white
- ink:     <hex>  text, tinted near-black, never pure black
- quiet:   <hex>  secondary text (must pass 4.5:1 on paper)
- rule:    <hex or rgba of ink>  hairlines, only where grouping needs one
- accent:  <hex>  ONE job: <the primary action on a screen | the live voice level>
- (dark mode: the same names, raised surfaces get lighter, not shadowed)

## Type (two voices)
- display: <face>, regular weight, <size>, tracking <-0.01em>; once per screen at most
- ui: SF Pro (system), 13 body / 12 secondary / 15 semibold section; tabular numbers
- (sizes jump: display at least 3x body)

## Shape and space
- radius by role: window 12, group 8, control 6 (nested radii concentric)
- spacing: 4, 8, 12, 16, 24, 32, 48; space between groups clearly larger than within
- shadow: none inside the window; floating things use the system material

## The one human mark
<the single hand-made element on this surface, and where it appears>
```

## 3. The defaults list

Each line is a default and what to do instead. A frame showing one gets fixed before Savi
sees it.

| Default | Instead |
|---|---|
| Inter, Geist, Space Grotesk; or the new "tasteful" defaults (Instrument Serif, Fraunces, an italic serif accent word) | SF Pro for UI. A display face only if the token plan names it, with a reason |
| A centered column: slogan headline, grey line under it | Left-aligned. Sidebar plus content, or an uneven split (7/5) |
| Everything in bordered cards of one radius | No cards by default. Group with space, alignment and a heading. A container only for something you interact with |
| Small uppercase letter-spaced labels ("TRY IT HERE") | A sentence-case heading set by weight. Often the content needs no label |
| Green check circles, numbered rings, status badges | Status in words where the action happened ("Allowed"), with a small glyph if it helps |
| Letter squares for apps (S, G, M) | The real app icon (NSWorkspace gives it), or no icon: the name carries the row |
| Decoration without meaning: stripes, icon tiles, glows, patterns, gradients | Keep a mark only if you can name its meaning in one word |
| One accent color sprayed everywhere; indigo or purple; grey on grey | One accent with one job. Neutrals tinted toward the paper |
| Every element the same weight and size | One focal point per screen. Weight and color before size |
| "Welcome to", "Good morning", "Unlock", "Get started", "Continue" | Say what this screen is for, in Savi's voice: plain, candid, short |
| Only the happy path | Draw empty, long, error and first-run states too |
| Web habits: hover effects on everything, pointer cursors, selectable labels | Mac habits: arrow cursor, right-click menus, only real values selectable |
| Fade-up on everything, or nothing moves | One moment that moves, for a reason (see `review-animations`) |
| Shadows on cards inside a window | Depth from tone; floating panels use the system material |

## 4. Craft details worth the time

- Tabular numbers for times and counts; real ellipsis (…) and quotes (“ ”).
- Hairlines from the ink color at low opacity, not a separate grey.
- Line length for reading text: 45 to 75 characters.
- Concentric radii: inner radius = outer radius minus padding.
- Copy test: if cutting 30% makes it better, keep cutting.
- Dark mode is designed, not inverted. Raised surfaces step up in lightness enough to see
  (about 1.2:1 over what's behind them), with a hairline where two surfaces meet. The accent
  is lifted only as far as its label needs, keeping its hue, so it doesn't turn into the
  stock dark-mode blue. Placeholders and secondary text use the quiet color, never the
  system grey.
- Native where it counts: the system window, sidebar, controls and menus. The brand lives
  in content: the display line, the accent's job, the mark, the empty state.

## 5. Critique before Savi sees it

1. Render every frame and screenshot it (the browser pane, or the snapshot driver for
   the real app).
2. A subagent that didn't draw the frames gets the screenshots, `tokens.md` and section 3
   of this file. It reports each default it sees (frame, element, which row), each value
   not in the token plan, and each element whose meaning it can't name in one word.
3. Fix, re-render, and repeat until the report is empty or the remaining items have a
   reason written next to them.
4. Show Savi the frames with one line per screen on what makes it Morse's, not anyone's.

## Sources

Ideas, paraphrased; nothing copied:
- Anthropic, "Improving frontend design through skills", and the frontend-design skill
  (github.com/anthropics/skills): the convergence idea, the token plan, the screenshot critique.
- Paul Bakaus, impeccable (Apache 2.0): naming defaults with a replacement for each.
- Adrian Krebs, "Design slop": how often each default shows up, and why it means no decision was made.
- Vercel design guidelines, rauno.me interfaces: detail rules (tabular numbers, concentric radii).
- Granola, "A new look for Granola"; Wispr Flow, rebrand post: references, not templates.
- Savi's own rules (portfolio CLAUDE.md, Nomu's interface-quality skill): one font per job,
  no glows, no card boxes, bare interactions.
