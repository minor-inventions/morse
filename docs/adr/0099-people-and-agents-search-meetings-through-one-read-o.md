---
code: [Command, Core/src/search.blood, scripts/build-command.sh]
---

# 99. People and agents search meetings through one read-only command

People want answers from their meetings where they already work: a terminal, a script, an agent. So
`morse` is one program with three doors (`search`, `show`, `mcp`), the same on the Mac and Omarchy, and
ranking lives in Core so the launcher panel gives the same answers. It reads the saved files each
time, with no index and no running app. 1,000 hours of meetings take under two seconds, a deleted
meeting is gone at once, and the command makes no second copy of what people said.

The command matches words. Both desktop panels can also match by meaning (ADR 0100). Matching words needs no model, works on both platforms and can show exactly why
a line matched. It returns what was said and never an answer of its own, which could invent a decision.

Connecting an agent sends other people's words to that agent's provider. We say so where it's set up
instead of adding a permission: any program running as the user can already read these files, and a
switch would promise a protection that isn't there. The command names, the JSON and the path in
`Morse.app/Contents/Helpers` are promises, because people's setups hold them.
