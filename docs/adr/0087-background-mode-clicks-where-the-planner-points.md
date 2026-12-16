---
code: [scripts/cua.sh, scripts/release.sh, Packages/MorseKit/Sources/MorseDo/CuaInput.swift, Packages/MorseKit/Sources/MorseDo/CuaHelper.swift, Packages/MorseKit/Sources/MorseDo/SafetyGate.swift]
---

# 87. Background mode clicks where the planner points, through Cua Driver, and the safety gate guards what commits

The rebuilt agent plans from a picture of the whole screen and writes pixels and `#N`
controls, one line at a time, each run as it arrives. Control, the agent before it, acted only
on a control it had found and checked through native Accessibility, bound to the driver's
element token, and stopped whenever the two disagreed. That can't serve a planner that
points at a canvas, a web page or any spot without a control, and the extra reads cost
every step its speed.

So Background mode sends the planner's point to the window under it: Morse finds that
window in the window server's list, has Cua Driver 0.76.1 read it once so the driver accepts window pixels, converts the point and clicks without
moving the user's pointer or taking their focus. `#N` goes through Accessibility on the
handle read with the controls, refusing one that moved. What keeps this safe is no longer a
per-step target check but the safety gate before every step that could commit: what's
under the point in the window that gets the click (or focused, for keys) goes to Morse's
risk rules, then to the decision model the user chose, and a send, delete or payment waits
on a countdown the user can stop; so does a step the model was asked about and didn't
answer, and with no model, any step the rules can't clear (keys, typing outside a text field,
a typed return, a point or control without a name they can read). Nothing lands on, or is read from, a password manager's or Morse's window. A lost
answer from the driver after input ends the run: the input may have landed, so it's never
resent. Drive mode, opt-in, posts real input itself instead, and sends keys only while the
app worked in is in front.

Cua Driver is a third-party helper Morse ships. `scripts/cua.sh` pins it by version and
SHA-256 and verifies its signature and notices; the release build re-signs it with Morse's
team and seals its digest into the signed app, and Morse accepts only that helper or the
pinned upstream build. Opening an app uses `NSWorkspace`, because the driver's background
launch doesn't bring it to the front. Replacing the driver means redoing the live checks this
rests on: a window read before its first click, the refusal codes, partly typed text.
