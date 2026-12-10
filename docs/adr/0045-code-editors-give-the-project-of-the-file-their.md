---
status: accepted
date: 2026-12-10
note: "Accepted by Chief on 2026-12-10 under Savi's delegation of engineering and merge calls; Savi may overrule."
deciders: [Savi, coordinator]
area: [text, pipeline, privacy]
supersedes: []
extends: [0019]
related: [0017, 0022]
code: [Packages/MorseKit/Sources/MorseContext/EditorProject.swift, Packages/MorseKit/Sources/MorseContext/ProjectWords.swift]
---

# 45. Code editors give the project of the file their front window shows

**Context.** Morse's first users write code in Cursor, VS Code and Xcode. Since ADR 0019
and 0022, a terminal and the Claude app give Morse the project's file and function names,
so "open app model dot swift" pastes `AppModel.swift`. Editors didn't: they got only the
code names near the cursor (ADR 0017), read through Accessibility, which many editors
expose thinly or not at all (Cursor's and VS Code's chat boxes give a few lines). The
process table, which terminals use, doesn't help here: an editor's processes don't sit in
the project's folder.

**Decision.** When a code editor (`Place.codeEditor`: VS Code, Cursor, Windsurf, Zed,
Xcode, JetBrains, Sublime, Nova, BBEdit) is in front at key down, Morse finds the project
folder from its front window, in this order:

1. **The file the window shows.** Accessibility's `AXDocument` for the focused window: a
   file URL that VS Code, Cursor and Xcode set for the file in front. Its folder is taken.
2. **A path in the window title**, such as Sublime's `~/morse/App/AppModel.swift (morse)`.
3. **The workspace the title names** (VS Code, Cursor, Windsurf, VSCodium). Their titles
   end in the workspace folder's name ("Cursor Agent — morse"), so with no file open, as in
   Cursor's agent chat, Morse reads the editor's own list of the workspaces it has opened
   (`~/Library/Application Support/<editor>/User/workspaceStorage/*/workspace.json`, one
   small file each, at most 400) and takes the most recently used one with that name.
   Only the folder paths are read from those files.

The first folder that passes ADR 0019's checks is scanned: inside a git repository, below
the home folder, never home itself, never Documents, Desktop, Downloads, iCloud or a
volume. The scan is ADR 0017's and #24's: names only, in memory, capped (5,000 files,
250 ms), cached 30 seconds, never logged. The window's title and file path are used to
find the folder and dropped; they're never logged or kept.

Accessibility is a grant Morse already has for pasting, so there's no new prompt. What's
new is reading two attributes of the editor's window (its file and title) and the editor's
workspace list. Nothing new leaves the Mac.

**Consequences.** In an editor, a file name in the project is matched the way it is in a
terminal: ADR 0019's near misses and ADR 0022's blurred "dot swift" now work there too.
The cost is at key down, while the user talks: one Accessibility question (50 ms
timeout) and, with no file open in a VS Code-family editor, listing its workspace folder,
then the scan, one after the other. As for terminals, key release waits at most 100 ms for
names that aren't ready; after a quick tap the text pastes without them. Editors used to
have nothing to wait for, so a quick tap in one can now wait up to that 100 ms.

The window is read even in a password field or under secure input, where the text near
the cursor isn't: its file and title aren't what's typed. In Cursor's or VS Code's
built-in terminal the window's project is used, not Claude Code's process, which ADR 0019
looks for only in terminal apps.

Measured with `just eval --place editor`, without a project (what an editor got before)
and with this repo's names (`--project .`, what it gets now with a file of this repo open):

- fast speech (`evals/fast.json`, file names at `say -r 300`): file names right 7 → 11 of
  14; code words written wrong though heard right 2 → 0.
- synthetic set: prompts with every code word right 16 → 18 of 30; written wrong 9 → 7.
  Words outside code words went 96.9% → 95.7% right: with names loaded, a few ordinary
  words around a code word are written differently. Overall word accuracy is 86.1% both ways.
- Live, with Xcode showing `App/AppModel/AppModel.swift` of this repo: the real
  Accessibility read and scan found the repository, 2,098 names, in 0.35 s cold in a
  debug test, and "open app modal dot switch" became `open AppModel.swift`
  (`EditorLiveTests`, opt-in). Cursor and VS Code weren't installed on the test Mac; they
  are covered by tests on a fake window and workspace list.

It can be wrong. A file opened from another repository gives that repository's names,
which is what the window shows. A workspace list with two folders of the same name picks
the one used last, which may not be the window in front. JetBrains and Zed haven't been
checked for `AXDocument`; where they don't set it and the title has no path, they get no
project, as before. Revisit if Savi wants names only from Claude Code's project, or if a
scan at key down shows in timing.
