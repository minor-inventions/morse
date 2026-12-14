# Design audit, December 2026

Every surface a person touches in Morse 0.3.2, ranked by how much someone would feel the
gap in a normal week. The comparisons are Raycast, Things, Linear and CleanShot for Mac
craft, and Superwhisper and Wispr Flow for dictation. Effort: **S** is under a day, **M** a
few days, **L** a week or more, or it needs a product decision first.

The screenshots come from the debug snapshot run (`MORSE_SNAPSHOTS`). That run's windows
are never in front, so sidebars, default buttons and the light popover look greyer than
they do in use. None of the items below rest on that greyness.

| # | Gap | Effort | Status |
|---|---|---|---|
| 1 | The menu bar popover spreads one dictation out word by word | S–M | Fixed in this PR |
| 2 | What you said is gone when Morse quits, and Home can't search | L | Needs a decision |
| 3 | Nothing tells you the text landed | M | Proposed |
| 4 | Problem messages in the pill stop mid-word | S | Fixed in this PR |
| 5 | "Working" looks the same for half a second or five | S–M | Proposed |
| 6 | The DMG opens as a bare Finder window | M | Proposed |
| 7 | The update window has no release notes | S–M | Shipped in #60 |
| 8 | Morse's own text ignores larger text settings | M | Proposed |
| 9 | Fix buttons are named three different ways | S | Proposed |
| 10 | Hands-free has no mark of its own in the menu bar | S | Proposed |
| 11 | Speech choices put their radio buttons at the far right | S | Proposed |

What's already right: no notifications and no alerts (Morse tells you in the pill, where you're
looking). The pill's size changes honour Reduce Motion, and nothing else moves. Light and dark
each have their own colours. The window keeps the Mac's own chrome.

Not audited: Settings › Cleanup with a provider picked, and the key and model fields that
appear after (the snapshot run shows only the empty state). The update and DMG windows
have no screenshot. The update window appears only in a release build with a newer version
on the feed, and the DMG would mean mounting a disk image on Savi's screen.

---

## 1. The popover spreads one dictation out word by word (fixed)

![Before](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/before-popover.png)

**What's wrong.** You click the mark and get a two-line "Ready. Hold Left ⌥ and talk…"
sentence. Below it, only the last dictation, each word a separate click target four points
apart, under a grey hint, then two push buttons. After a dictation, the sentence becomes
timings ("2.3s of speech, 412 ms to transcribe"). Nothing older than the last dictation is
there, and nothing copies.

**What good looks like.** Raycast's clipboard history or a native menu: one row per item, one or two
lines, quiet metadata on the right, the arrow keys move, Return acts, and menu items look
like menu items.

**Now.**

| Light | Dark |
|---|---|
| ![](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/after-popover-said.png) | ![](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/after-popover-said-dark.png) |

- The last six dictations, newest first. Each row has the app's real icon, up to two lines
  of what you said, and how long ago ("now", "14m", "9:38 AM", "Dec 6"). The app's name is in
  the tooltip and in what VoiceOver reads.
- Click a row, or press Return on it, to copy it. The time turns into "Copied" for a
  moment. ⌘C copies the selected row, and ↑ and ↓ move between rows.
- Right-click a row → Fix a Word… opens the old click-a-word view for that dictation.
  Esc goes back.
- The status line shows only when there's something to say: listening, working, a problem
  with its fix, or the speech model loading. The timings move to the log, where
  `just logs` and the latency trace already have them.
- Open Morse ⌘, and Quit Morse ⌘Q are menu-style rows with their shortcuts.
- Empty: "Nothing yet. Hold Left ⌥ in any app and talk."

| Selected | Copied | Fixing a word | Empty |
|---|---|---|---|
| ![](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/after-popover-selected.png) | ![](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/after-popover-copied-dark.png) | ![](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/after-popover-fix.png) | ![](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/after-popover-empty-dark.png) |

**What it cost.** Fixing a word is now one step further away, behind a right-click,
where before it was the only thing in the popover. If people stop using it, add a small
fix button to the hovered row.

## 2. What you said is gone when Morse quits, and Home can't search (L, needs a decision)

**Update, 2026-12-07:** the decision is made and storage is built: Home keeps the last 7
days on this Mac ([ADR 0013](../adr/0013-local-history.md)), which replaces the rule quoted
below. Search and day groups are still to do.

![Home](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/now-home-said.png)

**What's wrong.** Home keeps the last 50 dictations in memory only, by design: "Never log
or store what the user said." Quit or update Morse, and they're gone. There's no search
and no grouping by day, and each row is roomy enough that five long dictations fill the
window. This is where someone looks for "that thing I said to Claude yesterday", and today
the answer is that it no longer exists.

**What good looks like.** Wispr Flow and Superwhisper keep a searchable history, grouped by day,
with a retention setting and a "delete all". Raycast's clipboard history is the model for
density and search.

**Effort.** L, and it starts with a product call. Keeping dictations on disk changes the
privacy rule in AGENTS.md and needs an ADR: an opt-in, local only, with a retention
length and a delete-all. The search and the day groups are M once storage exists.

## 3. Nothing tells you the text landed (M)

![Working](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/now-pill-working.png)

**What's wrong.** After the three dots the pill drops straight back to its faint idle
mark. If the paste went into a field that ignores ⌘V, or into the wrong window, nothing
says so. You find out by looking for the text.

**What good looks like.** Wispr Flow and Superwhisper both show a brief "done" moment. In Morse's
terms: for about a second the pill shows the idle mark at full strength with the app's
name ("Slack"), then fades to idle. A switch, not an animation; under Reduce Motion it just
switches.

**Effort.** M: a new pill state, its timing, and the snapshot.

## 4. Problem messages in the pill stop mid-word (fixed)

| Before | After |
|---|---|
| ![](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/before-pill-problem-cleanup.png) | ![](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/after-pill-problem-cleanup.png) |

**What's wrong.** Longer messages were cut to one line: "…didn't accept your key. C…".
**Now:** they wrap to a second line. The pill's panel is 16 pt taller to make room; it
takes no clicks outside the pill, so nothing underneath is affected.

## 5. "Working" looks the same for half a second or five (S–M)

**What's wrong.** Transcribing takes a fraction of a second. Cleanup with a cloud model can
take one to three, and a stuck request takes longer before the backup kicks in. Both show
the same three dots, so a slow cleanup looks like a hang.

**What good looks like.** Show nothing extra when it's fast, and say what's slow when it isn't:
after about 1.5 s, the dots gain the provider's name ("Claude"). Linear does this with
sync: quiet until it's late.

**Effort.** S for the label after a delay, M if the popover shows it too.

## 6. The DMG opens as a bare Finder window (M)

No screenshot (see above). `scripts/release.sh` builds the DMG with `hdiutil` from a folder
holding Morse.app and an Applications link, so Finder opens it at whatever size and view
the person last used, with the two icons wherever Finder puts them.

**What good looks like.** CleanShot and Raycast open a fixed window about 540 × 380 with the app on
the left, Applications on the right and a quiet arrow between them, on a background in the
product's colours. For Morse: paper, the mark, nothing else.

**Effort.** M: a background image drawn by `scripts/brand.swift`, and a step in
`release.sh` that sets the window's size, view and icon positions before compressing.

## 7. The update window has no release notes (shipped in #60)

Until 0.3.2, the appcast had no notes, so Sparkle's window said a new version existed and
nothing about what changed. #60 added `just release <version> --notes notes.md`, which puts
the notes in the update window and on the GitHub release. Not yet seen in a real update
window. The first release that uses `--notes` will show it.

## 8. Morse's own text ignores larger text settings (M)

![Setup, dark](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/now-setup-new-dark.png)

**What's wrong.** The display heading (44 pt), the reading text (15 pt), the popover rows
and the pill all use fixed sizes. The Mac's own controls follow the system, so a larger
text setting leaves Morse's words small next to bigger controls.

**What good looks like.** Things and Linear scale their whole type ramp with the system.

**Effort.** M: map `Look`'s sizes to text styles and check every screen at the largest size.

## 9. Fix buttons are named three different ways (S)

![No sound](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/now-pill-problem-mic.png)

"Open Settings" opens System Settings, "Settings…" opens Morse's, and "Allow…" opens
System Settings too. Name the place: "Microphone Settings", "Speech Settings", "Cleanup Settings",
"Accessibility Settings". One-line changes in `Problem.fix`, with their tests.

## 10. Hands-free has no mark of its own in the menu bar (S)

Holding the key and hands-free both show the waving dash. The pill tells them apart (it
shows the timer and a finish button), but the menu bar doesn't. If hands-free is left on by
mistake, the only reminder is the pill. A fifth mark (the wave with a short bar under it)
would fix it; it needs a drawing and a place in ADR 11.

## 11. Speech choices put their radio buttons at the far right (S)

![Speech](https://raw.githubusercontent.com/minor-inventions/morse/a1f915b76dd889ac6a2410166d2ba065427ff080/design-audit/now-settings-speech.png)

On a wide window the choice sits 500 pt from the model's name and reads like a status dot.
System Settings puts the selection on the left in lists like this, or uses a checkmark on
the chosen row. A small layout change.
