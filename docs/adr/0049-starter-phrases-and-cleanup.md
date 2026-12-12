---
status: proposed
date: 2026-12-11
deciders: [Savi]
area: [text, cleanup, pipeline]
supersedes: []
extends: [0005]
related: [0009, 0017, 0019]
code: [Packages/MorseKit/Sources/MorseCore/WordList.swift, Packages/MorseKit/Sources/MorseCore/MeaningGuard.swift, Packages/MorseKit/Sources/MorsePipeline/Pipeline.swift]
---

# 49. Filter starter phrases and protect code in cleanup

**Context.** ADR 0005 gives every app one word list and lets cleanup undo earlier
edits. “Use state funds” can become “useState funds” in Mail. A fluent cleanup
can reverse two paths or drop a repeated flag and still pass a word count check.

**Decision.** Propose two narrow exceptions within the existing stages.

- In prose, omit ambiguous phrases such as “use state” from the bundled starter
  words before recognition, boosting and spelling. Add context and personal words
  afterwards. Explicit Dictionary entries still win over learned spellings. Keep
  one set of personal files across apps.
- In code places, reject a cleanup reply that changes the spelling, order or
  count of recognized code tokens. These include flags, the standalone `--`,
  paths, indexed names and `PR`. A direct correction such as “Old.swift, no,
  New.swift” may drop the superseded name. In every place, count “without” as
  a negation and preserve the final choice in “with logs, no, without logs”.
  A rejected reply leaves the text from before cleanup in place.

**Consequences.** Cleanup can leave a disfluency rather than risk changing a
command. A spelling that looks like ordinary English may need an explicit entry.
No extra model call, per-app vocabulary file or text stage is involved.
