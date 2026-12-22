# Morse intent classifier

Morse bundles a fine-tuned Google BERT uncased L-4 H-256 A-4, WordPiece vocabulary,
schema and attribution. Inference is local on CPU. No training tools, corpus, key
or model download are needed in the app.

The [Mac specialist and blind review protocol](MAC_REVIEW.md) cover a second
checkpoint for selected blocked actions. Build the base model first. The Mac
expert cannot independently grant input, trigger a screen review or overrule
a text answer. Only these two model packages and their supporting assets ship.

## Rebuild on Apple silicon

From the repository root with Python 3.12 and Xcode installed, run

~~~sh
python3.12 -m venv .build/intent-train
source .build/intent-train/bin/activate
pip install -r Tools/intent/requirements.txt
python Tools/intent/public_data.py
python Tools/intent/mix.py
python Tools/intent/fit_public.py --model google
python Tools/intent/evaluate.py --model google
python Tools/intent/export.py --model google
just test --filter IntentClassifierTests
~~~

The importer retrieves several GB of pinned public data. It verifies SHA-256
before parsing. Raw shards may include unfiltered text, audio and metadata.
Only text and selection fields are used. Keep the ignored, private
.build/intent-real directory local. Delete it when finished with evaluation.
Never publish the splits or token caches. Rebuilding them requires the pinned
sources to remain available. The importer reads no app history or user traces.

For the three-way comparison use --model all for fitting. Add --pilot for a
5,200-example balanced dry run. CPU training supports --device cpu. The full
run uses four epochs, inverse class frequency raised to 0.65, four jointly
trained heads and linear warmup and decay. Each checkpoint gets the mean of
public development accuracy, synthetic development accuracy and mean recall
across all ten labels. The holdout is excluded from checkpoint selection.
Training kernels can change exact weights. Export replaces the package after
checking at least 99% agreement with PyTorch on 500 synthetic development
examples. Only embedding lookups use half precision.

For the old synthetic-only baseline, run python Tools/intent/train.py first and
pass --baseline .build/intent-data/best.pt to evaluate.py. The two-layer
checkpoint, [four-layer checkpoint](https://huggingface.co/google/bert_uncased_L-4_H-256_A-4)
and [MiniLM](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2)
use the same vocabulary. Revisions and digests are in train.py, public_data.py
and sources.sha256.

## Sources and transformations

| Training source | Rows | Supervision |
|---|---:|---|
| [WildChat](https://huggingface.co/datasets/allenai/WildChat-1M) | 20,196 | Inferred from turn position and wording |
| [OpenAssistant](https://huggingface.co/datasets/OpenAssistant/oasst1) | 10,784 | Reviewed English prompter messages, inferred labels |
| [SLURP](https://github.com/pswietojanski/slurp) | 5,412 | Selected source intents mapped to answer or act, annotations only |
| [Mind2Web](https://github.com/OSU-NLP-Group/Mind2Web) | 482 | Filtered task descriptions mapped to act |
| [MINDS-14](https://huggingface.co/datasets/PolyAI/minds14) | 126 | Selected English transcription questions mapped to answer |
| Generated | 23,000 | 5,000 original, 5,000 safety contrasts, 13,000 variations |

See [attribution and terms](../../Packages/MorseKit/Sources/MorseShell/Resources/INTENT-NOTICES.txt).
The project license does not relicense any source dataset. The app bundles text
classification models without the source records. Public examples can include templated,
crowdsourced or machine-assisted text. They are not labeled Morse usage.

The 37,000 public training rows consist of 31,133 answers, 4,211 actions,
1,596 follow-ups and 60 visual requests. The other six routes depend on
synthetic supervision. More general chat logs alone will not close that gap.

The importer filters language, length and sensitive patterns, excludes known
fixtures and groups chat turns by tree or first prompt. The mixer removes
normalized duplicates and repeated ten-word beginnings or endings before
splitting. This does not eliminate paraphrases or pretraining overlap. Public
context tags are simulated, and follow-ups always have conversation context.
This correlation and the use of wording to infer labels can inflate accuracy.
We recombine source splits for Morse and make no claims on upstream benchmarks.

The development set contains 1,000 public and 500 synthetic requests. The frozen
5,000 public requests cover only four classes. The separate 1,100 synthetic
fixtures cover ten classes with 110 each. They use distinct patterns with shared
vocabulary. They and the smaller 96-case suite informed policy development.

## Replay without executing anything

~~~sh
export MORSE_GEMMA_STORE="$HOME/Library/Application Support/Morse/Models"
MORSE_INTENT_CORPUS="$PWD/.build/intent-real/holdout.json" just test --filter IntentClassifierTests.evaluate
MORSE_INTENT_CORPUS="$PWD/.build/intent-data/test.json" just test --filter IntentClassifierTests.evaluate
MORSE_ROUTER_EVAL=1 just test --filter AssistantIntentTests.benchmark
~~~

The corpus test uses simulated app lookup and prewarms Gemma. Omit the store
variable for classifier-only evaluation. Unsupported requests count as misses.
The test prints only indices, labels and aggregate metrics. A local shortcut
counts as a match for act. The safety assertion checks action versus non-action
and unexpected screen review, not exact app, payload or execution success.

## Limits

The model sees current words and conversation kind. It scores valid combinations
of task, workspace, output and continuity. A low margin or weak component can
defer to another local model. Thresholds are heuristic. Unsupported characters
and requests beyond the 48-token input bypass the fast path. Current-request
evidence still gates observation and input. The model cannot issue commands.
For release decisions, measure the complete route on independently annotated,
consented Morse tasks covering all destinations, paired histories, unfamiliar
apps, negation and speech errors. Public label agreement alone is insufficient.
