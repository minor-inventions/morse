---
status: proposed
date: 2026-12-14
deciders: [Savi, coordinator]
area: [pipeline, privacy, permissions, dependencies, network, ui, release]
supersedes: []
extends: [0025, 0037, 0043, 0055, 0056, 0058, 0061, 0062]
related: [0004, 0011, 0016, 0052]
code: [App/Control/, Packages/MorseKit/Sources/MorseControl/, scripts/cua.sh, scripts/release.sh, project.yml]
---

# 67. Morse Control acts in a visible session

**Context.** Someone working in another app should be able to say what to do,
watch it happen and interrupt. A walkthrough can point with an approximate match.
In a test of twelve deliberately missing controls the locator marked a similar
one nine times. A point is never permission to press.

**Decision.** Control starts from its own key or menu. It owns the task,
the visible feedback and the right to act. Normal dictation, wake and Ask
cannot enter a Control session. Keep the existing Ask action gate intact.
Use the selected local speech engine only during a visible recording.

For an explicit command, begin routine steps immediately. Check the app,
the window, the control, and any insertion point again before delivery.
Preview every model suggestion. A review approves exactly one step.
A correction, cancel, change of window
or manual takeover invalidates it. Never retry an uncertain action.
Ask which target when several match. Show a preview for uncertain intent,
replacement text or unfamiliar effects. Leave recognizable sends, purchases,
deletions, permission and account changes to the person. Never infer permission
from screen content. Ask for confirmation before continuing from an effect
the app did not report.

MorseControl owns a closed set of typed requests. On-device suggestions
require an explicit choice. An external planner gets only the task, the app
and the controls offered in the share prompt, plus prior steps for a follow-up.
A picture requires a separate choice. Use the selected assistant transport.
A planner is never given raw driver access. Its suggestions pass through the
same freshness, safety and interruption checks. Keep screens, speech, typed
commands and driver output out of history and logs. Provider charges and
retention can apply.

Prepare Cua Driver 0.76.1 explicitly for development and as part of install
and archive. Verify the pinned binary, signature and notices from GitHub.
A prepared build carries the helper in Debug and Release. Check the vendor
copy again before distribution signing. Sign it with the app's team and
bind the resulting digest to the signed app. Accept only that helper or
the pinned upstream build.
Use a private working directory, a local pipe, no telemetry or update checks,
and no global installation. Start from Accessibility. When the user enables
pictures for Control, a visual step may inspect the active window with Screen
Recording permission. Announce a look. Bind it to the same visible app and
window as the request. Keep images in memory, use them for the requested
step only and never stream the desktop. Stop in protected apps and private
fields. A pixel in an old image cannot authorize input.

The companion stays near the pointer during Control only. It settles on
pause, grows while listening or working, and leaves on dismissal. Its dot
becomes three strokes while listening. Use the shared paper, ink and type
from Look, with a recording color for the live mic. Give the eyes time to
change expression without slowing feedback. Put the current action underneath.
Keep Close visible at the leading end of the glass and the current action
at the trailing end. Close and Escape cancel pending work and end the
session. During recording the coral button finishes the command. During a
task Stop cancels it and returns to an empty command field. Neither waits
for animation. Preserve the bar for typing, correction, choices and review.
Honor Reduce Motion, Reduce Transparency and Increase Contrast.

**Consequences.** A user may need to finish a step manually when an app
exposes too little information or cannot confirm a result. A prepared build
is larger. Keeping checkable fast paths for common commands avoids requiring
a model, screenshots or a network connection for every step.
