---
status: accepted
date: 2026-12-08
deciders: [Savi]
area: [privacy]
supersedes: []
extends: [0013]
related: []
code: [Packages/MorseKit/Sources/MorseContext/SecureInput.swift, App/AppModel/AppModel+Dictation.swift, App/AppModel/AppModel+Paste.swift]
---

# 16. Secure input counts only when the app in front holds it

**Context.** ADR 0013 and #77 treat any dictation made while macOS secure input is on as
secret: not sent to cleanup, not listed, not kept in history, not left on the clipboard.
Secure input is one switch for the whole Mac, and apps leave it on. In 0.3.5's scoreboard
run, Chrome sat in the background with a password field focused in some tab, and all 40
test dictations into TextEdit came out as secret. None went to cleanup, though cleanup was
on. Every user with a password tab open somewhere loses cleanup and history in every app,
and nothing tells them why.

macOS reports who holds secure input in two places, both readable in well under a
millisecond: `kCGSSessionSecureInputPID` in the session dictionary
(`CGSessionCopyCurrentDictionary`) and in the IORegistry's `IOConsoleUsers`. On this Mac
they disagreed. The IORegistry named Chrome each time. The session dictionary named
UniversalControl in one reading and Claude (the app in front) in another, so it may record
the last process to change secure input rather than the one holding it now. That's from a
handful of readings; it isn't settled.

**Decision.** A dictation counts as secret under secure input only when secure input is on
**and** one of the processes either source names is the app Morse pastes into: the front
app at key-down, a child process of it, or a helper whose bundle ID starts with its bundle
ID plus a dot. If neither source names anyone, or the front app's process is unknown, it's
secret, as today. Password fields found through Accessibility are secret whoever holds
secure input; that check is unchanged. The checks run where they did: at key-down, after
key release, and after the paste, each against the app that was in front at key-down.

Reading both sources fails closed. If the session dictionary names the app in front when
that app doesn't really hold secure input, the dictation is still treated as secret, and
the bug this fixes stays in that state.

**Consequences.** A password tab in a background app no longer turns off cleanup and
history everywhere. The cost is a new way to fail open. If the app in front does hold
secure input with no password field Accessibility can see (a terminal's Secure Keyboard
Entry at a `sudo` prompt), while some other app holds it too and both sources name only the
other app, the dictation is treated as ordinary text: kept in history and, with cleanup on,
sent to the provider. Revisit when a hand test shows which source is right. Focus a password
field in Safari with Chrome holding secure input in the background, and read both sources.
If the IORegistry always names the app actually holding it, drop the session dictionary,
which fixes more cases. If neither source can be trusted, go back to 0013's rule and tell
the user who holds secure input instead.
