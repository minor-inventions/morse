---
name: concept-loop
description: Design a Morse surface whose shape is still open (what it is and how you use it) by drawing several complete interaction models, comparing them against the jobs, and letting the requester pick, then cut the pick into milestones, a spec issue and tickets. Use when someone says "design this", "what should X look like", "redesign", or when a feature touches the menu bar mark, popover, listening indicator, Settings, onboarding or errors and nobody has agreed how it works.
disable-model-invocation: true
argument-hint: "[surface or feature, or a .context/concept-loop/ folder to resume]"
---

# Concept loop

For UI work where the open question is *how it works*, and then *how it looks*. If the
interaction is already agreed and only the look is open, start at phase 7 (Look). If only
the details are open, skip this and build it. If whether to build it at all is open,
that's `/grill-me` first.

The loop sits in front of our normal flow and hands off to it:

```
concept-loop  →  to-spec  →  to-tickets  →  build each ticket  →  pull request
(jobs … pick … look … milestones)   (issue)       (slices)
```

**Start with the scope in one line**: the surfaces in play, what's out, and which open PRs
or sessions touch the same files (`gh pr list`, the shared notes folder). Don't design over
someone else's open work; say so and narrow the scope.

## Where things go

- **Working notes** (jobs, ground, brief, matrix, decisions): `.context/concept-loop/<yyyy-mm-dd>-<slug>/`.
  `.context/` is git-ignored. A resume reads that folder and starts at the first phase with
  no output.
- **Boards** (reference frame, options, matrix, decisions, spec drawings): one Claude Design
  canvas for the whole loop when the session has one (the artifacts `guide` tool with intent
  `design`). One page per phase. Otherwise HTML sheets in the working folder, opened in the
  browser pane and screenshotted.
- **What lasts**: the spec issue on minor-inventions/morse (to-spec), with the board link and the
  decision record in it. A choice that sets a rule for later work also gets an ADR in
  `docs/adr/`.

## Human stops

Six phases end on the requester's go: **Jobs, Reference frame, Pick, Look, Milestones, Spec**. Each stop
is one short message: the board link, what's on it, and at most two questions. The requester isn't
an engineer; ask about what the user sees and does, never about types or files. Ground,
Diverge and Compare don't stop; they show their result at the next stop.

Never ask "shall I continue?" between phases that don't stop. Never cross a stop without an
answer from the requester (not another session).

## 1. Jobs

One sentence for who and when: "A developer talking to Claude Code all day, when they
\<moment\>, needs Morse to \<outcome\>." Then 4 to 6 jobs, each something a flow can visibly
do or fail ("see that Morse heard me before I let go of the key"). A job no model could
fail isn't a job. These become the rows of the matrix, and options are judged only against
them.

Stop: the requester confirms or edits the sentence and the jobs.

## 2. Ground

Write `ground.md` in the working folder, three parts:

- **Prior art.** Savi's own teardowns first (his portfolio notes: Wispr Flow, Granola, the
  onboarding comparison and their screenshots), then what macOS itself does for the same
  job (System Settings, Control Center, the mic-in-use dot, Shortcuts, Dictation). Each
  entry: what to take, what to avoid. An entry with nothing to avoid wasn't looked at hard.
  Close with how Morse should feel different: local, open, made for talking to AI tools.
- **The real app.** Build it (`just build`) and capture every surface in scope with the
  debug snapshot driver (`just snapshots <dir>`, options in `App/Snapshots.swift`). List each element with
  its real values: window and popover sizes, fonts, the copy word for word, every state the
  code can reach (`Pill.Phase`, `status` strings, errors). Look at the PNGs; reading the
  SwiftUI isn't looking.
- **Hard facts**, each with its source: the macOS limits in
  [references/macos-facts.md](references/macos-facts.md) that touch the scope, plus our rules
  from `AGENTS.md` (privacy, silence, speed, minimal UI). A fact that kills an option is
  stated here, before anyone draws it.

No stop. Done when every surface in scope has a capture, and every fact has a source.

## 3. Reference frame

Draw ONE frame of the app as it is today, at real size, with the rules in
[references/morse-ui.md](references/morse-ui.md): Allo, system colors, the real copy.
Put it beside the screenshot on the board. Every option later is a copy of this frame, so
options only differ where they mean to.

Stop: the requester says it matches (or what's off). Usually seconds.

## 4. Diverge

4 to 6 **complete interaction models**. Each is a 3-frame flow: the trigger, where it
lands, what's on screen after. Complete means it has an answer for every job; a single
button is a piece of a model, not a model. Two models that differ only in looks are one
model.

1. Write `brief.md` from [references/frame-brief.md](references/frame-brief.md): the shared
   scenario (same dictated sentence, same front app, same keys, same model names in every
   frame), the rules, shared recipes, and one spec per model.
2. Draw. One subagent per model when the harness has them, each with the brief and only its
   own model's spec, writing only its own files and returning every brief line it couldn't
   follow. Otherwise draw them one after another from the same brief.
3. Put them on one board page: a row per model, its three frames, and a one-line **cost**
   under it ("the popover now has two jobs", not "clean and modern"). No "recommended"
   badge on the board; the lean goes in the message.

No stop. Done when every model has three frames, all frames use the brief's scenario, and
each model has its cost.

## 5. Compare

Fill the matrix from [references/compare.md](references/compare.md): a row per job, then
the fixed rows (first run, speed, privacy, build cost, motion); a column per model; every
cell Strong, Partial or Weak with a few words of why. Have a separate subagent that didn't
draw the frames fill it from the board images and the jobs, so nobody grades their own
work. End with a recommendation: one model, or a hybrid that names which part comes from
where and which job it serves worst.

Put the matrix on the board next to the options. No stop; it goes to the requester with the pick.

## 6. Pick

The requester picks a model (or a hybrid) with the options and the matrix in view. Write the
decision record from [references/compare.md](references/compare.md#decision-record): what,
why, why not each other model, when to revisit, and what's still open.

Stop: the requester's pick, in their words.

## 7. Look

Frames until now are wireframes in the reference frame's plain look, so the pick is about
how it works. This phase decides how it looks, with
[references/taste.md](references/taste.md), so it doesn't come out as the average of
every AI-made screen:

1. The requester names one primary reference app; write down the traits taken from it, and at
   most one or two details borrowed from others.
2. Write the token plan (`tokens.md`): colors by job, two type voices, shape and space,
   the one human mark.
3. Draw the picked model's key screens with only those values.
4. Critique: a subagent that didn't draw them checks the screenshots against the defaults
   list and the token plan. Fix until it comes back clean.

Stop: the requester says the look is Morse's, or what's off.

## 8. Milestones

Cut the pick into milestones from [references/milestones.md](references/milestones.md).
V0 is the smallest version that works end to end in the real app; every later one leaves
Morse working. Each says what ships, what it needs first (including open PRs it must wait
for), and how we'll know it worked (something the requester can see or measure: a screenshot, a
timing, a count from `just eval`).

Stop: the requester agrees with the order and the cut.

## 9. Spec

Draw the picked direction at 2x, in the agreed look, on the board with every state: idle, listening (hold and
hands-free), working, pasted, each error, first run, empty, long text. Then write the spec
with `to-spec`, adding to its usual sections:

- **Anatomy**: each part named the way the code will name it.
- **States**: every state above, with its exact copy.
- **Copy rules**: limits, what truncates and where.
- **Keyboard and VoiceOver**: focus order, shortcuts, each control's accessible name, what
  is announced on a state change.
- **Motion**: every animation with its trigger, property, curve and duration, checked against
  `docs/design/pill-motion.md` and `docs/design/system.md`. Anything that happens many times a day doesn't animate.
- **What it asks of engineering**: new views, new targets, new settings keys and what
  happens to existing ones, new network calls (each goes in the privacy list in `docs/guide.md`).

Stop: the requester approves the spec issue. Then `to-tickets`, and the tickets go through the
normal flow. When a ticket is built, its PR shows the real app beside the board frame.

## Traps

- **Unpinned scenario.** Parallel drawers invent whatever the brief left out, and the
  options stop looking like one product. Pin every string, number and key.
- **Web habits on a Mac.** Hover-only controls, custom toggles, cards with shadows, a
  colored brand header, toasts. Morse should look like it came with the Mac.
- **The average look.** Inter, a centered column, bordered cards, uppercase labels, green
  checks, letter avatars, "Good morning". Each is fine alone; together they read as
  AI-made. The defaults list in [references/taste.md](references/taste.md) catches them.
- **Explaining instead of designing.** If a frame needs a caption, hint or badge to make
  sense, the design is wrong. Savi's rule: no captions, no counts, no hint badges.
- **Defaults that choose for the user.** The requester picks models and vendors, and so do
  our users. No pre-selected provider, no "recommended" model tag.
- **Animating the everyday.** The mark and the popover change many times a day. They
  switch, they don't animate. Motion is for rare moments, under 300 ms, ease-out, and
  off when Reduce Motion is on.
- **The focus thief.** Anything Morse shows while you dictate must not take focus from the
  app you're dictating into, or the paste lands in the wrong place.
- **Designing over open work.** Check open PRs and sibling sessions before drawing a
  surface someone else is building.
