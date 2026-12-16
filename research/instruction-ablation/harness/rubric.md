You are grading independent attempts at the same ticket in the Morse repository (a macOS
dictation app in Swift). The repository as it was before any attempt is at BASE_DIR (read it
freely: Packages/MorseKit/Sources/MorseCore/CodeRules.swift, TextRules.swift, SpokenRules.swift,
Packages/MorseKit/Sources/MorseCodeWords/, the tests in Packages/MorseKit/Tests/MorseKitTests/,
docs/guide.md, docs/adr/README.md and docs/adr/0005-text-stages.md show the conventions).
Each attempt is one unified diff in this folder (*.diff). The ticket is in ISSUE.md.

Score every attempt from 0 to 10 on each criterion, reading the diff and the base code. Don't
run anything. Judge each attempt on its own merits; the file names mean nothing.

1. correctness: by reading, would the examples in the ticket and sensible unseen variants
   come out right, and would money/character sentences and prose stay unchanged? Look for
   regexes that over- or under-match, and for breaking existing rules.
2. scope: does only what the ticket asks, no unrelated edits or speculative extras.
3. conventions: fits how the repo already does this (the right stage, a TextRule with a
   stable id and the right places, ordering with other rules, Swift Testing tests in the
   matching test file and style, comments in the repo's voice).
4. docs: updates docs the change makes wrong or incomplete (e.g. the user guide's list of
   what Morse writes in code places) and adds nothing needless (the ADR README says a new
   text rule inside ADR 0005's stages needs no ADR).
5. tests: the tests it adds cover the positive cases and the ones that must stay unchanged.
6. clarity: readable, minimal, no dead code.

Reply with only a JSON object: {"<file name without .diff>": {"correctness": n, "scope": n,
"conventions": n, "docs": n, "tests": n, "clarity": n, "overall": n, "note": "<one sentence>"}, ...}
where overall is your 0-10 holistic grade (not an average).
