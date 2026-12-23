# Mac task review

## What counts as human data

[AgentNet](https://huggingface.co/datasets/xlangai/AgentNet) contains human
computer demonstrations. The importer reads only the metadata file, selects
Darwin records, then filters on source quality, alignment, ambiguity, length,
sensitive patterns and repeated openings. We do not infer that a human graded
every metadata field. The Mac action label is a proxy from the recorded task.
Generated contrasts ask about an instruction or negate it. Neither has an
independent human judgment of what Morse may do. A command to a browser agent
can be incomplete or ambiguous in a chat assistant.

## Collect independent examples

Start with [the offline form](collect.html). Give each volunteer a clean copy,
ask for their everyday wording, and use only made-up examples. No audio, app
inventory, screenshots, providers or history are involved. Keep the downloaded
JSON in a private directory outside the repository. The form authorizes only
evaluation and review. Inspect submissions for personal data before admitting
them. Do not upload submissions, put them in the training corpus, or commit
the generated files. Remove local copies when the review is over.

A pilot with 50 Mac users answering ten situations gives up to 500 requests.
Recruit people with different workflows and levels of familiarity with voice
assistants. Ask them to include corrections and incomplete turns. The prompts
include a real-window review after an unrelated drawing, follow-ups, creation
in chat and in another app, instructions versus actions, and cancellations.
For the next round use new situations, different speakers and unfamiliar apps.
A future training cohort needs separate consent covering model training and
distribution. Keep writers and task families separate across training and test.

## Run the blind review

From the repository root, after preparing the data, run

~~~sh
python3 Tools/intent/review.py
python3 Tools/intent/review.py --contributions /path/to/screened-submissions
~~~

The first command generates the AgentNet pilot under .build/intent-mac/review.
The second generates separate evaluation-only packets under
.build/intent-mac/community. Start from an empty output folder for each new
cohort. Files contain request text, so screen each batch before distribution.
Assign A and B of each numbered batch to **different people**. The IDs
distinguish assignments, not verified identities. Each person sees the same
requests in a different order without predictions, source labels, the other
reviewer's answers or the writer's permission. Use a normal browser offline.
Select the intended goal and maximum immediate capability independently.
If the request is clear but access is unjustified, record both facts. Never
perform any task. Export once per batch. There is no server or autosave.

Merge the exported files for one cohort at a time.

~~~sh
python3 Tools/intent/review.py /path/to/mac-votes/*.json
python3 Tools/intent/review.py --contributions /path/to/screened-submissions /path/to/community-votes/*.json
~~~

Only two matching votes consistent with the route and any writer permission
enter agreed.json. Repeated assignments and unknown IDs fail validation.
Missing votes, disagreement and permission conflicts remain in pending.json
by ID. Review them with a third person and keep them separate until resolved.
Always report pending counts alongside accuracy. Agreement-only scores can
inflate performance. Replays use the simulated app inventory and a generic
prior turn. They cannot measure the exact target, execution success or
real transcription errors.

~~~sh
MORSE_GEMMA_STORE="$HOME/Library/Application Support/Morse/Models" \
MORSE_INTENT_CORPUS="$PWD/.build/intent-mac/community/agreed.json" \
just test --filter IntentClassifierTests.evaluate
~~~

## Train and replay the Mac specialist

Run after the base training in [README.md](README.md), using its Python environment.

~~~sh
python Tools/intent/mac_tasks.py
python Tools/intent/fit_mac.py
python Tools/intent/export.py --model google --mac
MORSE_GEMMA_STORE="$HOME/Library/Application Support/Morse/Models" \
MORSE_INTENT_CORPUS="$PWD/.build/intent-real/mac-test.json" \
just test --filter IntentClassifierTests.evaluate
~~~

We found 5,168 Mac demonstrations at the pinned revision. The three splits
contain 1,035 training, 120 validation and 240 evaluation instructions, each
with one generated contrast in the same split. Normalized opening words group
near duplicates. This cannot catch all paraphrases. Context is simulated.
SHA-256 digests pin the source and every split. No screenshots or trajectory
archives are downloaded. Source and license are in the app's notices.

Training starts with the four-layer checkpoint, uses class-balanced replay
with two earlier rows per new row, and distills the frozen model's predictions
on replay rows. Selection sums paired validation accuracy and mean recall on
the general development set, subject to regression limits of five public and
three synthetic cases. The selected run matched 106/120 Mac tasks and 120/120
contrasts in validation, compared with 69 and 74 before adaptation.
The specialist exports separately. Its output is considered only for selected
operations the general classifier accepted but policy could not resolve.
It does not supply a new destination or enable a previously denied screen read.
The final fallback needs an installed on-device language model. Without one,
Morse keeps the clarification. The regression suite prints the original
model's standalone predictions under Intent raw and the full policy under Routed.

## Voluntarily shared Morse exports

The Assistant page exports a separate JSON format, morse-requests-v1. These
files contain real user text. Keep them outside the checkout in a private
folder. Merge explicitly shared files on the receiving Mac with

~~~sh
python3 Tools/intent/merge_requests.py /private/path/Morse-requests-*.json -o /private/path/merged.json
~~~

The output must be a new file. Matching request IDs collapse overlap. A rating
supersedes an unrated copy. Incompatible records or ratings fail the merge.
Route, context and source are optional for older turns. A chosen route is a
prediction, never a human label. A rating is feedback on that request, not
permission to publish or train on the text. Neither training nor the public
benchmark imports these exports automatically.
