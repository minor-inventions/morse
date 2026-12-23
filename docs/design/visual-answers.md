# Visual answers in Morse

## Request and revision ownership

For a single shortcut or chat message, DoCoordinator waits for the final words
and calls VisualRoute before constructing a computer observer. File and explicit computer commands keep their existing routes. A drawing
uses AgentSession.answer, which has no executor. A request to draw during a
background task starts a new answer instead of correcting the computer driver.

A chat answer can also ask for a drawing under its own words (`AssistantReply.illustrated`). The words
are saved first. The drawing then runs in the background with the bundled renderers, never a generated
program, and joins that entry only while it is still the last thing said. Follow-ups mean the words
unless they name the drawing.

VisualSession checks the front app, secure input and focused role. A drawing
request starts with text only. A provider that declines history does not receive
an earlier drawing. The conversation's newest drawing, provider, model and
live revision must agree before an edit can use the source. A delayed edit can
commit only while its parent is still current. Changing accounts, clearing
history or starting another request invalidates outstanding work.

## Waiting for a drawing

A new drawing in chat reserves space for a moving pen stroke. Stop stays in the
composer. After eight seconds the pen moves up to make room for “Drawing…”.
After twenty seconds “Checking the drawing…” appears only while the renderer
is validating a candidate. Reduce Motion keeps the pen still. A real preview
replaces the pen immediately. Edits keep the existing drawing and Stop edit.

## Revealing a new drawing in chat

A fresh slider crank, gear train or shaft assembly traces the native part outlines
as the parts and labels appear. The motion ramps into normal playback by 0.95
seconds on the same clock. Other drawings, including generated 3D scenes, come
into focus over 0.55 seconds. Playback and export controls stay available.
Edits, comparisons, saved drawings, expanded views and exports skip the reveal.
Reduce Motion shows the complete drawing immediately.

## Two rendering paths

MorseVisuals validates native flows and scenes. FlowStream buffers fragmented
records and publishes a completed drawing only at a clean end of stream.
The Mac app supplies text measurements and rendering. The graph layout, charts,
mechanisms and layered drawings use native views. The built-in assembly uses a
bundled local page. A failed edit keeps the original drawing.

For a custom 3D drawing, SpatialProgram parses a bounded header and source.
GeneratedScene validates samples in an isolated WebKit worker before publishing.
Drafts are temporary images, with no history or export actions. Multiple
candidates can race. A review can receive renders of the generated scene and
pick a better version, but a manual interaction invalidates a late swap.
The worker runs model code. Read the [threat model](../security/threat-model.md#custom-3d-visualizations)
before changing its inputs, CSP, response types or resource limits.

## Interaction

The active revision shares playback and control values between chat and the
expanded viewer. Orbit, zoom, hit testing and export use the same camera.
VisualPlayback resolves named parts against the stage labels. An ambiguous
part gets a clarification. A question about a part can send text notes to the
same planner. The response is spoken prose and never enters the action parser.

Simulation evaluates a bounded postfix rule on normalized slider values.
The worker receives its result as the fourth animation argument. Probes vary
each input and force the result to zero with time and inputs fixed. These
checks show visible dependence, without establishing physical accuracy.
The optional failure state freezes playback and zeros the output.

A walkthrough uses the scene's stage notes. Each written caption stays visible until the reader advances or exits. The 3D camera eases toward the
selected geometry and back to the wide pose. Reduce Motion keeps the camera
still. Interacting with the viewer pauses the walkthrough. Ask Morse keeps the current step for Resume. Camera position and
selection stay out of the saved drawing.

## History and export

History holds at most 32 KiB per encoded visual and 4 MiB of visuals in total.
Pruning can discard old drawings while keeping their chat text. An unreadable
attachment does not discard the conversation. A generated scene's archive
contains a checked JPEG and descriptive data. Program source, simulation rules
and live controls are session-only. Restoring history cannot start a worker
from saved code. Copy and Save use the artwork, never a desktop capture.
The user's clipboard and Desktop files are outside chat retention.

See [development](../development.md) for the synthetic evals and
[the guide](../guide.md#privacy) for provider disclosures.
