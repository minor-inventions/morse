# Morse UI rules

What every frame and every built screen follows. A frame that breaks one is a defect, not
a choice. Change a rule only with Savi, in this file.

## Look

- **Native chrome, Morse's content.** The window, title bar, sidebar, controls, menus,
  SF Symbols and system materials are the system's own, so Morse behaves like a Mac app.
  The brand lives in content: one display line per screen, warm tinted neutrals, one accent
  with one job, the dot-dash mark. The values are in the round's `tokens.md`
  (`references/taste.md`). No gradients, no glows, no cards with drop shadows, no custom
  toggles.
- **Type**: SF Pro for everything functional, in macOS text styles: body 13 pt, callout
  12 pt, footnote/caption 10–11 pt, headline 13 pt semibold, title3 15 pt. Nothing under
  10 pt. A display face only where the token plan names it.
- **Sizes today**: popover 320 pt wide, 5 pt padding, rows like a menu (9 pt sides). Settings 720×440 by default, at least
  560×340, sidebar plus grouped `Form`.
- **The mark**: one dot and one dash (`docs/adr/0011-visual-language.md`). Idle `·–`; listening,
  the dash waves; working, three dots; problem, the dash stands over the dot as `!`. Template
  images in `App/Assets.xcassets`, 22 × 16 pt, drawn by `scripts/brand.swift`. In the menu bar
  it's monochrome, in the menu bar's own color.

## Words

- Sentence case, plain words, short. Say what happened and the one thing to do.
- Name keys the way the keyboard does: ⌥Space, right ⌥, Fn.
- No captions, hint badges, counts or "pro tip" lines explaining the UI. If it needs one,
  redesign it.
- No sparkles, no "AI", no exclamation marks. Errors aren't apologies.
- Never pre-select a vendor or model, and never tag one "recommended". Savi and our users
  pick their own.

## Behavior

- Click does the thing. No confirm dialogs for anything you can undo.
- Nothing Morse shows while you dictate takes focus from the app you're in.
- The user can always see when the mic is on (● the whole time), and Settings says exactly
  what goes over the network and to whom.
- Ask for a permission at the moment it's needed, with one line on why.

## Motion (Emil Kowalski's rules; see `emil-design-eng`, `animate`, `review-animations`)

- Ask first whether it should move at all. Things that happen many times a day (the mark,
  opening the popover, the listening indicator appearing) don't animate, or animate so
  briefly it reads as instant.
- When something moves: ease-out, under 300 ms, interruptible, transform and opacity only.
- Reduce Motion on: no movement, at most a short cross-fade.

## What we leave out on purpose

From Savi's teardowns of Wispr Flow and Granola: no survey before value, no streaks,
leaderboards, referral offers or hours-saved counters, no meeting features, no account,
no plan upsell, no pre-checked data-sharing box. These go in `.out-of-scope/` if someone
proposes them.
