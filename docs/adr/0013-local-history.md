---
status: accepted
date: 2026-12-07
deciders: [Savi]
area: [privacy, storage]
related: [0003, 0008]
note: replaces the rule "never log or store what the user said"
code: [Packages/MorseKit/Sources/MorseInsert/ClipboardRestore.swift, Packages/MorseKit/Sources/MorseCore/HistoryFile.swift, Packages/MorseKit/Sources/MorseCore/RecentDictations.swift, App/AppModel/AppModel+History.swift]
---

# 13. Local history, and where the privacy line now sits

Date: 2026-12-07. Status: accepted. Replaces the rule "never log or store what the user
said", which AGENTS.md carried from the start and which ADR 0003 and the README's privacy
paragraph repeated in their own words.

**Context.** Home kept the last 50 dictations in memory, and they vanished on quit or
update (design audit, item 2). People look there for "the thing I said to Claude
yesterday", and the answer was that it no longer existed. Wispr Flow, Superwhisper and Hex
all keep a history. Keeping one means writing what the user said to disk, which the old
rule forbade.

**Decision.** The privacy line is now: **what you say stays on your Mac. The only thing
that leaves is the cleanup call you turned on.** Anyone who turns cleanup on has already
chosen to send each dictation's text to the provider they picked (ADR 0003, ADR 0008). That
was true before this ADR, and this one only says it plainly.

History:

- **Where.** One JSON file, `~/Library/Application Support/Morse/history.json`, readable by
  this user only (mode 600). Application Support is never synced by iCloud. A plain file
  rather than SQLite: 500 short entries are well under a megabyte, written whole and
  atomically, with nothing new to link. Revisit when search needs an index.
- **How much.** The last 7 days or the last 500 dictations, whichever is fewer. Pruned
  every time a dictation is written, and again when the file is read at launch.
- **When it's written.** After the paste, so it adds nothing to key release → paste. Never
  while macOS has secure input on (a password prompt, a terminal's Secure Keyboard Entry),
  checked at key-down and again after the paste, and never when the focused field at
  key-down is a password field (Accessibility subrole `AXSecureTextField`; Morse asks for
  the field's kind, never its contents, and gives up after 50 ms). Those dictations aren't
  listed in Home or the popover either, are marked
  concealed on the clipboard, and are never sent to cleanup, even with cleanup on
  (added 2026-12-08, `docs/security/threat-model.md`).
- **The clipboard.** Morse writes to it for this Mac only (`currentHostOnly`), so Universal
  Clipboard never offers a dictation to the user's other devices (added 2026-12-08). A
  dictation stays on the clipboard after the paste, so ⌘V pastes it again, marked transient
  so clipboard managers don't keep it. Text that went into a password field never stays:
  the clipboard from before goes back once the field has read it, or the clipboard is
  emptied if what was there was a password too (added 2026-12-08,
  `docs/security/threat-model.md`, section 2). Until then Morse put the old clipboard back
  500 ms after every paste.
- **Settings.** Two controls on Home, nothing else: "Keep the last 7 days on this Mac" (on
  by default) and "Clear History…", which asks once and then deletes the file and the list.
  Turning the switch off deletes the file. What you said during this run stays listed until
  Morse quits, as before this ADR.
- **Never in logs.** Dictated text never goes to the unified log, crash reports or the
  latency trace. `NoTextInLogsTests` reads every logging call in the app and MorseKit and
  fails if one interpolates a name that holds dictated text. The eval tools are left out:
  they print scripted test prompts that `say` speaks.

The rest of the privacy rules stand: the mic and screen run only while the user has asked,
no network calls except model downloads, update checks and providers the user chose, and a
new kind of network call needs an ADR.

**Consequences.** A week of what someone said now sits in a file on their Mac. Anyone with
their login can read it, as with their notes or mail. Time Machine backs it up like the
rest of Application Support. Search and day groups (the rest of audit item 2) can now be
built on this file. Changing how long history is kept, or keeping it anywhere but this Mac,
needs a new ADR.
