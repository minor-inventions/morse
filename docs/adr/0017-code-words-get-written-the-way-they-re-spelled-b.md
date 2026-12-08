---
status: accepted
date: 2026-12-08
note: "Savi approved the field-text read on 2026-12-08, going with the coordinator's recommendation."
deciders: [coordinator, Savi]
area: [text, pipeline, privacy]
supersedes: []
extends: [0005]
related: [0013, 0016]
code: [Packages/MorseKit/Sources/MorseCodeWords/, Packages/MorseKit/Sources/MorseContext/NearbyNames.swift, Packages/MorseKit/Sources/MorseContext/NearbyText.swift]
---

# 17. Code words get written the way they're spelled, by a local stage after the rules

**Context.** At 0.3.5 the eval sets scored 26.4% (synthetic) and 28.5% (holdout) word
error rate. About 22 of those points came from code words; ordinary English inside the
same prompts was 3.7% and 5.4%. Most missed code words were heard right and written wrong:
17 of 23 on the synthetic set, 10 of 20 on the holdout. Parakeet wrote "open app model.swift",
"the speech to text protocol", "recorder. stop", "go test dot slash dot dot dot". Every
letter is there. What's missing is the casing, the joins and the punctuation, and a word
list can only fix names someone listed ahead of time.

Two things can fix the rest without a better speech model. Patterns: "dot swift" after a
run of words is a file, "protocol" after a run of words names that protocol. And what's on
screen: if `ParakeetSpeech` sits in the terminal, "parakeet speech" means that.

**Decision.** A new stage, **code words**, runs right after ADR 0005's rules stage and
before cleanup. It lives in its own target, `MorseCodeWords` (depends on `MorseCore` only),
and is a `TextRules` like the rules stage, so it gets the same machinery: it runs in code
places only (terminal, editor, chat), never writes inside a span the word lists wrote, and
records each change as a rule id and a span, never words. Its rules:

- `code-files`: up to four name-like words before a said or written dot and a known
  extension become one file name, cased the way that language names files: Pascal case for
  Swift, Kotlin, Java and C# (`AppModel.swift`), snake case for Python, Ruby, Rust and Go
  (`test_helpers.py`), Pascal case for two or more words before `.tsx`/`.jsx`/`.vue`, and
  only the dot fixed for the rest (`project.yml`). `README.md` and its kind in capitals.
- `code-members`: a said dot between two names, or the model's "recorder. stop", is member
  access. Case stays as heard; whether `audio` is a type only the code knows. Not after
  "polka", "red" and other words that make "dot" the noun, not after a verb or a past tense
  before ". " ("it failed. retry"), and not in chat apps.
- `code-paths`: "dot slash", "src slash app", "run slash review". Needs a said "slash".
- `code-hyphens`: "content dash type header" → `Content-Type header`. Only before
  "header": "door dash tonight" and "a new dash cam" are English.
- `code-names`: words right before a code noun name it. Types (class, struct, enum,
  protocol, actor, trait, component) in Pascal case, functions and values (function,
  method, property, prop, param, callback, handler, hook…) in camel case. Two words or more,
  except one word before class, struct or enum. Small words like "to" and "by" count only
  when "the" or "a" starts the run. In chat apps only the nouns that can't be English
  (struct, enum, func, var, prop, param, callback, getter, setter), because people write
  "the wedding function", "a personality trait" and "the Montreal climate protocol" there.
- `code-attributes` ("at published" → `@Published`, terminals and editors only: "we stayed
  at published rates") and `code-http-methods` (`curl -X POST`).

The stage has its own span in the latency trace (`code words`), so it can be timed and,
under ADR 0005's removal rule, taken out on its own. With it, Morse has 15 rules across the
two stages, near the "about 20" where ADR 0005 says to look again at rules as an approach.

Each rule needs a trigger plain English doesn't produce, has tests for what it must leave
alone, and does nothing when unsure, as ADR 0005 asks of rules.

**Names near the cursor.** In a code place, at key-down, Morse reads up to 6,000
characters around the cursor of the focused text element through Accessibility, which it
already has for pasting (`NearbyText`). It takes the code names out (`NearbyNames`: camel
and Pascal case with two parts or more, snake case, file names, `Type.member`, at most 200)
and turns them into a word list with `SpokenForms`, the way project names already are.
That list sits under the project's words and the user's, so theirs win. It is never read:

- in prose apps (Notes, Mail, browsers, anything Morse doesn't know);
- in a password field (checked by the caller and again in `NearbyText`), or while the app
  in front holds secure input (ADR 0016);
- when the app doesn't answer within 50 ms per question, or the text's length can't be
  read without fetching all of it.

The read runs alongside the project scan, so a slow app can't hold up the project's
words. Its key-down cost in real apps hasn't been measured yet. The text is dropped as soon as the names are out. The names stay in memory for that one
dictation, go to the speech model's word checker and the spelling stage, and nowhere
else: not to the cleanup provider, not to history, not to logs (the log line has a count).
This moves the line in `docs/security/threat-model.md`, which said Morse reads "the kind
of the focused field, never its contents". That's the part of this ADR Savi decides.

**Consequences.** Measured with `just scoreboard` on this branch, against `just eval` on
main (`adba999`), which matched 0.3.5's scoreboard row:
synthetic WER 26.4 → 13.9%, holdout 28.5 → 20.4%; code words written wrong 17 → 9 and
10 → 5; prompts with a code word wrong 20 → 14 of 30 and 17 → 13 of 20. Misheard code words
(6 and 10) don't move; that's the speech model. Everyday sentences (`evals/prose.json`, run
as a terminal and as a chat app) stay at 3.8%, unchanged. With the text of three source
files standing in for the screen (`just eval --nearby`), the synthetic set goes from 10 to
15 prompts right on names alone, and 20 with the rules too. Rules plus code words cost about
0.5 ms per dictation in a debug build, up from about 0.2 ms.

The rules will sometimes be wrong: "the birthday party package" is why "package" isn't a
code noun, and a sentence that really ends "it failed. retry" in lowercase would join into
`failed.retry`. A wrong guess costs a retyped word; the tests hold about 50 ordinary sentences
that must come through unchanged, in a terminal and in a chat app. A first review found
14 more ("polka dot dress", "door dash tonight", "a strong personality trait"); each is now
a test, and the rules behind them were narrowed or taken out of chat apps. When the eval sets stop improving from a rule, or cleanup
gets these right on its own, ADR 0005's removal rule applies. Reading the field is
revisited if an app answers slowly enough to show in key-down timing, or if Savi wants it
off.
