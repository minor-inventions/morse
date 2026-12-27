---
code: [scripts/cua.sh, scripts/release.sh, Packages/MorseKit/Sources/MorseDo/CuaInput.swift, Packages/MorseKit/Sources/MorseDo/MacWindows.swift, Packages/MorseKit/Sources/MorseDo/CuaHelper.swift, Packages/MorseKit/Sources/MorseDo/SafetyGate.swift, Packages/MorseKit/Sources/MorseDo/GatedExecutor.swift, Packages/MorseKit/Sources/MorseDo/SendReview.swift, Packages/MorseKit/Sources/MorseDo/MacExecutor+Send.swift]
---

# 94. Background mode uses the driver for points and a bound Accessibility press for reviewed messages

The rebuilt agent plans from a picture of the whole screen and writes pixels and `#N`
controls, one line at a time, each run as it arrives. Control, the agent before it, acted only
on a control it had found and checked through native Accessibility, bound to the driver's
element token, and stopped whenever the two disagreed. That can't serve a planner that
points at a canvas, a web page or any spot without a control, and the extra reads cost
every step its speed.

So Background mode sends the planner's point to the window under it: Morse finds that
window in the window server's list, has Cua Driver read it once so the driver accepts window
pixels, converts the point and clicks without moving the user's pointer or taking their focus.
`#N` goes through Accessibility on the handle read with the controls, refusing one that moved.
What keeps this safe is no longer a per-step target check but the safety gate before every
step that could commit: what's under the point in the window that gets the click (or focused,
for keys) goes to Morse's risk rules, then to the decision model the user chose, and a
delete or payment waits on a countdown the user can stop; so does a step the model was asked
about and didn't answer, and with no model, any step the rules can't clear (keys, typing
outside a text field, a typed return, a point or control without a name they can read).
Nothing lands on, or is read from, a password manager's or Morse's window. A lost answer from
the driver after input ends the run: the input may have landed, so it's never resent. Drive
mode, opt-in, posts real input itself instead, and sends keys only while the app worked in is
in front.

Three things Morse does itself, because the driver can't. Its click in an app's own text leaves
the cursor at the start, up to a second late, so Morse puts the cursor at the point through
Accessibility. When the driver can't tell which of an app's windows takes keys and that app is
in front, Morse posts them to that app's process. And it opens, reads and picks from a pop-up
button's menu through Accessibility, since the driver won't open one in a page.

Each countdown costs about 3.4 s, and the owner's own runs spent 15 to 21 s of a 54 to 88 s
task on them. So the gate leaves out steps that can't commit, model or not: a click into a
text field only takes focus, and Return in a search field (by role, or a one-line field named for search that the rules don't flag) only
searches. The browser's address bar stays gated, since its Return goes wherever it's told.
Turned down: clearing every unnamed click, or naming a point after the control the last look
listed there. The page may have changed since that look, and an unnamed Send is exactly what
a risk we need to guard against.

A countdown makes silence authorize a message the user may never have seen. Recognized sends
therefore require a complete, local draft read and a deliberate answer bound to that one
presentation. Even for Return or a shortcut, Morse acts only through the original visible
Send button after checking the draft again. A key or point could land in another conversation.
This leaves more drafts for people to send themselves, including in web apps and Drive mode.
A press can succeed without proving delivery, so an uncertain outcome ends the run.

Cua Driver is a third-party helper Morse ships. `scripts/cua.sh` pins it by version and
SHA-256 and verifies its signature and notices; the release build re-signs it with Morse's
team and seals its digest into the signed app, and Morse accepts only that helper or the
pinned upstream build. Opening an app uses `NSWorkspace`, because the driver's background
launch doesn't bring it to the front. Replacing the driver means redoing the live checks this
rests on: a window read before its first click, the refusal codes, partly typed text.
