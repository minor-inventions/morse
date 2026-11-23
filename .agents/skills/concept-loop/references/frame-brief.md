# Frame brief

The only thing every drawer reads. Copy the skeleton to `brief.md` in the working folder
and fill every section; an empty section is a value each drawer makes up differently.

```markdown
# <Surface>: frame brief, round <n>

Every frame is <what: a 1440×900 Mac desktop at 1x with the menu bar / a 320 pt popover /
a 720×440 Settings window>, <light|dark>, drawn by copying the reference frame
`<file>` and changing only what the model's spec lists.

## The scenario (never change)
- Front app: <e.g. Claude Code in Ghostty, project `morse`, cursor in the prompt>
- The user says: "<exact sentence>"
- Morse pastes: "<exact text, with the code words spelled right>"
- Keys: <hold ⌥Space, tap ⌥Space for hands-free, Esc cancels>
- Speech model: <name, size>; cleanup: <off | provider and model>
- Timings shown anywhere: <e.g. 2.4 s of speech, 46 ms to transcribe>
- Clock in the menu bar: <e.g. Mon 23 Nov 9:41>

## Rules (from references/morse-ui.md; breaking one is a defect)
<Each rule the frames touch, resolved to values: font sizes, system colors, corner radii,
the mark glyphs, copy rules, motion rules.>

## Shared recipes (use exactly)
<One numbered entry per element two models share: the menu bar, the mark, the popover
shell, a grouped form row, a button, a progress bar. Size, padding, radius, color, type.>

## Models
### <n>. <Name>: <file-1>, <file-2>, <file-3>
What it is in one line: <where the user looks, what they do, what lasts>.
- **<file-1>, trigger**: <exact state: what's held or clicked, what's on screen>
- **<file-2>, lands**: <...>
- **<file-3>, after**: <...>

## For drawers
Write only your model's files, into <absolute folder>. Copy the reference whole; change
only what your spec says. Use the scenario and recipes as written. If you need a value the
brief doesn't give, return the question instead of inventing it. Return the files you
wrote and every line of this brief you couldn't follow.
```

## Pick states that stress the choice

For the spec drawings (and any drill on one open detail), fix the states first and draw
every variation through all of them: a short dictation, a long one (300 words), an error,
the first run, and the screen right after. A variation that only works in its best state
loses in another column.
