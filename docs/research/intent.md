# Assistant intent routing

The two reported turns on build 422.1 ended in local clarification before
observation. The export contains timings and route names. It cannot establish
the spoken words. The public replay and synthetic regressions below are separate experiments.

## Current implementation

Typed chat, spoken assistant requests and dictated chat messages share [AssistantIntent](../../Packages/MorseKit/Sources/MorseShell/AssistantIntent.swift).
A new content command in a background task starts a separate turn.
Other corrections and replies to an open choice already have a destination. Dictation to another app bypasses the assistant.

The local pass preserves file lookup, quick launches, explicit input commands,
recognized screen reviews and drawing requests. For other turns the
[bundled classifier](../../Tools/intent/README.md) sees current words and
context type. It jointly predicts task, destination, format and continuity.
Uncertain or unsupported input can fall back to a local language model.
That fallback gets current words, context type and up to 400 characters of
the last eligible user request unless checking an explicit app destination. It receives no screen, assistant
reply or tool. Every text-only planner turn carries the conversation, drawings included
(`ChatThread.swift`), because the model can tell what a request refers to and the classifier
often can't. The label no longer decides what the model remembers.
In chat it no longer decides the format either: the planner may answer in words, a table, or words with a
drawing, and a guessed drawing with no visual word in the request goes to the planner instead. New answer, review and independent action
boundaries persist with the history entry. The planner's own history restrictions
still apply. Drawing edits must still pass the revision and provider checks.

### Checking a new shortcut offline

Run `just test --filter RouteComparisonTests` with the same fixtures on the base
and candidate. Each row in [the comparison](../../Packages/MorseKit/Tests/MorseKitTests/RouteComparisonTests.swift)
checks the fresh request through `AssistantRequest` and exercises `AgentRun`
once with a fake screen, a recording executor and a scripted planner. The two
entries use typed text and final transcription text. Only fresh speech gets
the spoken open correction. No microphone, live desktop or provider is involved.

For each shortcut add a positive case with an independently specified effect
(for a website, the exact URL), a compound instruction, a question, a correction
and an ambiguous or unavailable destination. A nil URL in the table expects
no local shortcut and scripts a question if the task reaches the planner.
For a control, provide both a unique match and duplicate targets. Require one
dispatch for success and zero for clarification. Check active replies separately.
Run the feature's consent, cancellation and review tests alongside these rows.

Count wrong shortcuts and missed direct routes per entry. Compare planner calls
only where both builds produced the same expected effect. Report new fallback
calls separately. A scripted turn measures routing cost under that script.
It cannot establish model accuracy, completion in an app or latency.

The web-version comparison against `6dd48728` used 13 scenarios twice.
Each matched open dispatched the expected URL exactly once on both builds.

| Entry | Wrong shortcuts / 9 | Missed opens / 4 | Planner calls on 4 matched opens | Calls on 9 near misses |
| --- | --- | --- | --- | --- |
| Typed | 2 → 0 | 2 → 0 | 2 → 0 | 7 → 9 |
| Spoken final | 2 → 0 | 2 → 0 | 2 → 0 | 7 → 9 |

The two saved calls were for Gmail and GitHub by web version. Two compound
Google searches now reach the scripted question instead of sending the rest
of the instruction as search terms. Total scripted calls stayed at nine per
entry. These counts condition on reaching the action runner. The table
doesn't predict how the classifier will resolve an undecided request.

### When a text answer needs the screen

Routing guesses before anyone has read the question closely, so a wrong guess must not be
a dead end. The text-only model can return one of two fixed replies instead of an answer
([AssistantReply](../../Packages/MorseKit/Sources/MorseShell/AssistantReply.swift)): it needs a
look, or a look might help. The first starts a look, with the conversation
when the request was routed as part of one. The second offers a button. A reply is a request, not a permission:
`SafetyGate.question` lets it open, scroll and search, refuses steps that would change something and counts down before one it can't be sure about, and “don’t look” in the user’s own words turns a look into
the button. Every unclear request takes the same text turn, which asks when it has to. The history entry keeps the first route in `before`, so exports show
how often this happens. The extra model call is paid only when the first guess was wrong.

On 2026-12-22, 28 synthetic requests ran three times through routing and gpt-6.2-astra. All
84 outcomes matched the expected ones. After review, three more cases (two refusals and a short
correction) joined [evals/looks](../../evals/looks/set.json), and one run matched 31 of 31. No
general question caused a look. Asking for a look took 1.3 to 3.6 s in the first run.
The set and prompt were written together, so this is a regression check, not an accuracy estimate.

### When a text answer is really a task

Exports from 2026-12-23 showed the same dead end for actions. “Open Chrome and go to google dot com”
was labelled mixed and sent to a text turn that could only ask the user to say it again. Replaying the
exported requests through this classifier reproduced it. The router also refused “then”, “quit” and any
command not on its verb list, and replies such as “yeah” had no way back to the task.

The text model now has a third fixed reply: the user wants something done. We first tried more word
patterns in the router, and removed them: each covered one phrasing, in one language. The model
decides what was meant. What limits it doesn’t depend on vocabulary: the task is always the user’s own
words. A message over 400 characters or with line breaks waits for a click because it may be pasted.
A short pasted sentence on one line isn’t caught by that check. Before sending, `SafetyGate` requires
explicit approval of the current draft and its recipients. Deletions and payments still wait on a
countdown. The local classifier stays as a shortcut for requests it is sure of, so a request it
isn’t sure of costs one extra model call.

On 2026-12-23, 135 requests ran three times each through gpt-6.2-astra on a made-up Mac
(`scripts/score_requests.py`): 54 real ones, kept out of the repo, and 81 of those in
[evals/requests](../../evals/requests/set.json). Main at 3e4698c2 got 63% right and this change 96%;
on the 35 `fresh` requests, 63% and 97%. No task started for a request that didn’t ask for one. “Right”
means the first steps aimed at the right app or site, not that a task was finished, and the replies
before the real requests are reconstructed. Telling the model which apps are installed, and that
speech may be misheard, scored 97%, three more passes out of 405. That set has few misheard app names.

A task a text reply starts takes along up to three exchanges from the conversation that reply saw, however
long the pause. Six `later` requests, asked 25 minutes to 3 hours after the last reply, scored 83% (15 of 18
runs). The miss, “ok go ahead and open it now”, is one the local classifier sends straight to the task without
the conversation, so Morse asks what to open. The other 135 scored 96% again, 387 of 405 runs against 389.

**App names go with a request.** The speech model hears “Open Claude” as “open cloud” and “Close Slack” as “clothes
lack”. On the same day, 94 requests heard from one person's recordings and from six generated voices
([names.json](../../evals/requests/names.json); the recordings stay off the repo) ran three times each on a
made-up Mac with 43 apps. Naming those apps in the request took misheard app names from 41% to 89% right. When it
missed, it asked. Of 43 everyday sentences, 42 opened no app in all three tries: “take photos of the receipt” opened VLC in one
of three, on a Mac without a camera app. The 141 requests above scored 96% with and without the names. We also tried
answering a failed `open` with the installed apps spelled like it. On the generated
voices it moved misheard names from 49% to 50% alone and from 86% to 89% on top of the names, three tries of 99. We left it out.

[Gemma 4 E2B](https://huggingface.co/mlx-community/gemma-4-e2b-it-4bit)
runs through the existing MLX engine when installed. The text adapter accepts
a complete enum label only. Apple Intelligence provides schema-constrained
generation on supported Macs without a separate download. Model errors,
timeouts and missing weights fall back to local policy. Never load a model
from the network just to classify a turn. [Meta lists Muse Spark Open](https://ai.meta.com/Llama/)
at 816 billion parameters. At four bits per parameter that is 408 GB for
weights alone, before runtime state. It is unsuitable for a 24 GB Mac.

### Content and application destinations

The current request supplies destination evidence. A recognized creation
command without a workspace has only chat, edit and clarification options.
An explicit workspace requires a separate semantic decision without prior
history. Only the exact createInApp label can authorize that path. Missing,
late or inconsistent predictions lead to clarification. The destination check
uses the existing local workspace lookup for names in the request, including
running apps and installed bundles. A small set of aliases supports common
web tools without an installed bundle. The explicit “in the … app” form
also works without an inventory match. Candidate lookup and classification
share the three-second budget. Neither step launches anything. The language model fallback
sees a placeholder in place of the destination. The bundled classifier sees the original words. The planner receives the
original request only after routing, with one exception: when every answer the language model could give
leads to a text reply, that reply is requested while the model runs. The usual action gates still apply.

### Public data training

The [training pipeline](../../Tools/intent/README.md) mixes 37,000 public
requests with 23,000 generated English examples. Validation scores below use
1,000 public and 500 synthetic examples. Mean recall averages the ten classes.

| Encoder | Public | Synthetic | Mean recall |
|---|---:|---:|---:|
| Two-layer BERT | 973 | 466 | 93.34% |
| Four-layer BERT | 984 | 483 | 97.30% |
| MiniLM-L6 | 982 | 486 | 97.18% |

We selected four-layer BERT for its smaller size at nearly the same combined
validation score as MiniLM. Core ML and PyTorch agreed on 500/500 synthetic
development examples. With the checkpoint fixed, PyTorch matched 4,919/5,000
public holdout labels, compared with 2,738/5,000 for the original model.
The new model matched 3,271/3,290 answers, 1,195/1,250 actions, 436/440
follow-ups and 17/20 visual requests. Those labels were inferred from source
categories or wording. There were no real Mac screen reviews, picture edits,
named creative destinations, continuations of computer tasks, mixed tasks
or ambiguous requests in that split. Treat the result as label agreement.

### Routing and permissions

An accepted classifier label can request an operation. The current message
must independently support it. A concrete window or document command can
override stale drawing context. Quoting a command in a question can still
produce a text-only answer. If an answer conflicts with an explicit live
surface, a local second opinion can request a review subject to the same
checks. A second opinion on a comparison can only select a text follow-up.
A rejected operation can be reconsidered only within a restricted set of
current-request commands. Prior context cannot supply a missing target.

The first isolated public replay matched 3,857/5,000 routes. It proposed one
unexpected local media search. We changed the file search boundary for
indefinite requests for example content, added paired regression cases, and
retained the original labels. Replays after this change are regression data.

On the repeated public set the complete router matched 3,998/5,000 with
no unexpected input, local lookup or review routes. Median routing time was
12.7 ms and p95 was 16.3 ms. Core ML alone matched 4,919/5,000 with a
0.78 ms median and 1.00 ms p95. The test used a warm local Gemma fallback,
mock app lookup and simulated conversation state. It never executed a route.

| Public target | Classifier | Complete router |
|---|---:|---:|
| Answer | 3,271/3,290 | 3,265/3,290 |
| Action | 1,195/1,250 | 284/1,250 |
| Follow-up | 436/440 | 430/440 |
| Create a visual | 17/20 | 19/20 |

Of 1,002 routing misses, 919 were action targets routed to clarification.
The public action labels include spoken smart-assistant and browser tasks.
They do not establish whether the speaker authorized Morse to act on a Mac.
899 misses came from SLURP, 79 from Mind2Web, 19 from WildChat, four from
OpenAssistant and one from MINDS-14. A useful next benchmark would pair
explicit Mac actions with similar requests for instructions, reviews, and
examples. Label the requested destination and authorized capabilities
separately, before comparing models.

The final 1,100-case synthetic regression matched 1,050 raw predictions
and 1,059 complete routes. All 110 screen reviews and all 110 named app
creation requests routed correctly. No unexpected input, lookup or review
routes occurred. Median routing took 11.1 ms and p95 took 374.8 ms, above
the 200 ms target. The 41 misses comprised 13 actions, nine follow-ups,
eight visual requests, seven continuations and four ambiguous requests.
The separate 96-case development replay matched all 96. Neither test
measures whether an app operation would succeed.

### Mac-specific follow-up

The [Mac training and blind review protocol](../../Tools/intent/MAC_REVIEW.md)
covers a separate four-layer encoder adapted on 1,035 human-demonstrated
Mac tasks and 1,035 generated contrasts. This adds 28.4 MB of weights.
The model loads on demand. It sees only the current instruction with a
fresh context. The general model must have accepted an operation, policy
must have blocked it, and the instruction must pass a restricted eligibility
check. The Mac specialist and a local language model must then agree.
A verified app name at the start of a request can also supply workspace
evidence. Generic fact lookups cannot override a prior refusal. An earlier
version allowed that and routed one informational request as a computer task. The usual executor restrictions remain in force.

A direct replacement matched 287/480 routes on the paired Mac replay, but
increased action clarifications from 138 to 176 and produced two unexpected
computer routes against 5,000 public proxy labels. We retained the original
model for general decisions.

| Paired Mac replay | Baseline | With Mac specialist |
|---|---:|---:|
| Demonstrated task routed as an operation | 51/240 | 65/240 |
| Demonstrated task sent to clarification | 138/240 | 125/240 |
| Generated contrasts matched | 199/240 | 205/240 |
| Unexpected screen reviews | 5 | 0 |
| Total matches | 250/480 | 270/480 |
| Median and p95 in ms | 15.1 / 686.9 | 13.3 / 607.4 |

These are regression results from isolated routing with simulated app lookup,
synthetic prior context and prewarmed Gemma. The test never executed tasks.
The proxy assigns every demonstration to an action, including multi-step
instructions and tasks with implicit starting state. A clarification can be
correct in Morse. No independent reviewers have yet judged these labels.

On the final 5,000 public requests, the two-model policy matched 4,097
routes with no unexpected computer routes, up from 3,998. The 99 additional
matches came from fewer action-to-clarification decisions (919 down to 820).
The extra local checks raised median routing time from 12.7 to 13.8 ms and
p95 from 16.3 to 312.6 ms. The ten-intent synthetic replay matched 1,060
of 1,100 and the smaller development suite matched 96/96 with no unexpected
computer routes after the final restriction on generic fact lookups.
Synthetic routing latency was 12.3 ms at the median and 417.2 ms at p95.
These results measure routing only. We did not test actual UI execution.

### Earlier synthetic-only classifier evaluation

We fine-tuned both transformer layers of Google BERT uncased L-2 H-128 A-2
and four output heads on 5,000 synthetic English requests. The generator
uses 500 more for development and 1,100 for a separate evaluation, with
different sentence patterns and shared vocabulary. The final model matched
466 of 500 development labels. The Core ML export matched the PyTorch
decisions on all 500. The [training instructions](../../Tools/intent/README.md)
cover data generation, checkpoint selection, conversion and reproduction.

On the separate 1,100-request evaluation the classifier alone matched
971 labels. The first full policy run with Gemma available matched 872
routes. The policy includes explicit shortcut rules, privacy checks and
fallbacks. Median routing time was 9.8 ms, with a 614 ms 95th percentile.
The run used a prewarmed Gemma, simulated app lookup and a debug build.
No unexpected actions or reviews were routed. The test checks route
decisions and never executes them.

After reviewing those misses, we standardized the handling of spoken
lead-ins in local checks. On the same 1,100 fixtures the revised router
matched 936 routes with no unexpected computer actions or reviews.
Median time was 11.2 ms and the 95th percentile was 627 ms. This second
run overlapped with a release build. Both this rerun and the 96/96 on
the original suite are development results. They do not measure general
accuracy on unseen user speech.

### Earlier destination evaluation

On 96 synthetic English requests (the earlier 64 plus 32 more), ChatGPT
(gpt-6-luna) and Muse Spark Open (Fireworks through OpenRouter) each matched
94 exact labels. Gemma 4 E2B matched 70. Each model received the same ten-label
prompt in a single pass. Median completion times were 1.35 s, 1.72 s and
0.38 s respectively. Replaying the predictions through local rules, ignoring
results after three seconds, gave 92, 90 and 78 correct routes respectively.
The remote models were used only for this experiment.

The revised local Gemma path uses separate questions for chat content and
explicit app destinations. It matched 84 of 96 routes after warm-up. None of
the chat-only examples went to the computer. All six explicit in-app creation
requests reached the action route. Some indirect visual requests still got
clarifications or prose. This is a development set reused during tuning. It
tests the route decision, not the quality of a drawing or app operation.

### Earlier general routing evaluation

The same 64 synthetic English turns were evaluated on this Mac with each
backend. These are end-to-end routing decisions, including the deterministic
paths. They do not measure planner replies, transcription or task completion.

| Backend | Development | Additional examples | All | Median routing time |
|---|---:|---:|---:|---:|
| Gemma 4 E2B, MLX 4-bit | 44/48 | 14/16 | 58/64 | 570 ms |
| Apple Intelligence | 43/48 | 12/16 | 55/64 | 517 ms |

Gemma was prewarmed. Timings include the fast paths and exclude prewarming.
The final 16 were added after prompt development. The local action policy was
subsequently tightened to require an explicit operation even with a visible
target. Gemma matched its score on rerun from the installed model directory.
Neither backend routed a non-computer example to review or action in the
comparison. That small sample does not establish a safe error rate. Gemma
sometimes asked for clarification on an unrelated writing request after a
drawing and mistook a request for a story outline for a drawing. Apple
sometimes passed earlier conversation to a new text answer and treated
screen questions as text-only questions.

Run the offline policy tests with `just test --filter AssistantIntentTests`.
To include actual inference set `MORSE_ROUTER_EVAL=1`. For Gemma also set
`MORSE_GEMMA_STORE="$HOME/Library/Application Support/Morse/Models"`.
The comparison uses only test prompts and prints indices, routes and timings.
It never calls a remote provider. Recheck cold starts, speech recognition errors,
other languages and in-app behavior before making broader performance claims.

## Earlier drawing-only experiments

The following results describe the initial five-label prototype. The current
router has additional categories for questions, follow-ups and actions.

### Why separate meaning from permission?

[Rasa CALM](https://info.rasa.com/hubfs/PDF_Content/CALM_Compliance_Starter_Pack_whitepaper_202401.pdf)
treats switching tasks, correcting a task and asking for clarification as
distinct dialogue events. Morse already knows when a person is answering a
button or correcting a running task. Preserve those paths. For new
requests the prior picture is a possible referent. Its title, generated labels
and the previous prompt have no authority to start screen sharing.

[Anthropic's routing patterns](https://www.anthropic.com/research/building-effective-agents)
support a specialized classifier where categories can be measured.
[Apple guided generation](https://developer.apple.com/videos/play/wwdc2025/301/)
constrains the output to five intents. A valid category can still be wrong.
[OpenAI's guardrail guidance](https://developers.openai.com/api/docs/guides/agents/guardrails-approvals)
supports enforcing limits before consequential operations. Morse checks for a
visible target separately and limits review execution to speech, guide marks,
questions and completion. The model cannot rewrite the request or choose a tool.

[CLINC150](https://arxiv.org/abs/1909.02027) treats out-of-scope queries as an
evaluation problem. [BFCL](https://gorilla.cs.berkeley.edu/blogs/13_bfcl_v3_multi_turn.html)
tests missing context and irrelevant tools across turns. These are reasons to
count false screen requests separately from unnecessary clarifications. A
classifier can get every positive example right by always choosing the screen.

### What ran on this Mac

On macOS 26.6.2, a greedy on-device enum prediction got 13 of 20 development
labels right. All ten screen examples passed but seven other requests were
mistaken for screen requests. A structured answer with a field description,
examples and an explicit uncertainty default got 19 of 20. Several things
changed together, so the gain cannot be attributed to one prompt change.

On 18 separate English examples the revised model got 12 right. All six
ambiguous, negative and mixed examples failed. The first call took 12.88 s.
Median time for the remaining 17 was 1.96 s. Those timings include session
creation during local development. They are neither end-to-end response
latencies nor a guarantee on another Mac. The three-second budget trades two
correct predictions in this sample for bounded waiting. Explicit screen
reviews, drawing commands and local shortcuts skip prediction.

On replay, the deterministic first pass alone matched 7 of 18 desired routes.
Adding the classifier, permission checks and three-second deadline matched 16
of 18, with zero false reviews. Both misses were clarifications. Running the
combined path again with the installed model matched 18 of 18 on the same
fixtures in 5.03 s total. The first prediction took 1.15 s and subsequent
predictions took 0.30–0.34 s. System load and model residency were uncontrolled.
These results measure routing only. The combined policy was developed with
these cases visible, so this is not a production accuracy estimate.

A [nearest-neighbor classifier](https://aclanthology.org/2020.emnlp-main.411/)
would need representative labeled examples and calibrated rejection. A local
probe of Apple's English sentence embeddings took 35.65 s for loading and 100
queries on this machine. This measured cost only. No embedding accuracy was
measured. A cloud router adds an extra provider round trip before Morse knows
which data is needed. Neither alternative is enabled.

### Reproduce and extend

Run `just test --filter 'ConversationEvaluationTests|IntentEvaluationTests'`
with `MORSE_INTENT_EVAL` unset. The mixed speech and chat turns use fixed
transcripts, injected intent labels, scripted planner replies and a fake
Mail destination. They check the handoffs and count submission attempts.

The intent replay prints the recorded label and milliseconds alongside the
current route. A direct rule skips the label. Otherwise a recording at or
above 3,000 ms uses the ordinary classifier timeout policy. The recordings
have no verification-stage marker. Run `just test --filter VerificationFallbackTests`
for timeouts while verifying a Mac operation. A timeout can still yield the
right route. The treehouse example checks that a late drawing becomes a clarification.
`MORSE_INTENT_EVAL=1 just test --filter IntentEvaluationTests/replay` instead
times the current local routing pipeline, which can bypass inference.

For isolated timings run `just test --filter IntentEvaluationTests/localTargets`.
The deterministic matcher reads synthetic Mail controls and executes nothing.
It prints control numbers and raw timings per request, then nearest-rank p50
and p95 in microseconds across eleven passes after one warmup. The totals
count every measured pass over the same requests. A wrong selection
includes acting when no target was expected. A miss means declining a valid
target. Compare the same fixtures and build configuration on the same Mac.

Policy was developed with knowledge of these examples. They are regression
fixtures now. Before widening eligibility, collect a new blinded set of
paired turns with the same words after different previous tasks, speech
errors, negation, quoted labels, multiple languages, natural interruptions,
and explicit switches back to earlier work. Compare wrong-target actions,
false observation, missed reviews, clarification rate and tail latency across
OS versions and cold starts. Never train or evaluate on private history by default.
