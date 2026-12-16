---
code: [scripts/cua.sh, scripts/release.sh, Packages/MorseKit/Sources/MorseControl]
---

# 86. Control acts through the Cua Driver helper, checked by Morse's own Accessibility reads

Control types, clicks and scrolls in other apps through Cua Driver 0.76.1, a third-party
helper Morse ships. `scripts/cua.sh` pins it by version and SHA-256 and verifies its
signature and notices; the release build re-signs it with Morse's team and seals its digest
into the signed app, and Morse accepts only that helper or the pinned upstream build. One
route for input means one set of key mappings, target checks and tests. Morse doesn't trust
the driver alone, though: in a Mac text view, changing the caret to a six-character
selection left 0.76.1's tree revision unchanged. So Morse still locates the window and
control, checks focus, protected fields and the exact selection through native
Accessibility, binds the driver's token to that observation, and stops if they disagree,
never retrying through another route. Opening an app uses `NSWorkspace`, because Cua's
background launch doesn't bring it to the front. Replacing the helper means redoing those
checks. If a future driver reports the exact selection and focus across reads, repeat the
text view experiment before dropping the native checks.
