---
name: tdd
description: Build a feature or fix test-first in Morse with Swift Testing in Packages/MorseKit, one red-green slice at a time. Use when implementing a ticket, fixing a bug with a regression test, or when someone says "TDD" or "red-green".
---

# Test-driven development

Red, then green, one small slice at a time. Tests live in `Packages/MorseKit` and use Swift
Testing (`import Testing`, `@Test`, `#expect`, `#require`), not XCTest.

| Command | What |
|---|---|
| `just test` | Run the MorseKit tests |
| `just check` | Format lint, no audio in git, tests, app build. Must pass before any commit |

## Agree the seams first

A **seam** is the public interface you test at, where you can see behavior without reaching
inside. Before writing any test, list the seams you'll test, with one line each on what it
catches and what it misses. If the ticket names a seam, use it. If not, pick the highest one
in MorseKit and note it in the PR.

Keep logic out of the app target. Anything worth testing (text cleanup, vocabulary, app
detection rules, state transitions) belongs in MorseKit behind a small interface, so it can
be tested without a mic, a window or permissions.

## Good tests

- Test what a caller sees, not how it's done. A good test reads like a line of the spec:

```swift
@Test("'use effect' becomes useEffect in a code editor")
func codeWordsInEditor() {
    let text = Formatter(app: .cursor).format("use effect on mount")
    #expect(text == "useEffect on mount")
}
```

- Expected values come from somewhere independent: a literal, the spec, a worked example.
  Never recompute them the way the code does.
- Use `@Test(arguments:)` for tables of inputs instead of copy-pasted tests.
- Fake only at the edges Morse doesn't own: the mic, the clock, the clipboard, the model,
  the network, macOS permissions. Put each behind a protocol and pass a fake in. Don't fake
  MorseKit's own types.
- Audio fixtures go in the package's test resources, small (a few seconds), and never a
  recording of a real person without their OK.

## Anti-patterns

- **Testing internals:** private methods, call counts, or checking state behind the
  interface's back. The test breaks on refactors when behavior didn't change.
- **Tautologies:** the assertion can't disagree with the code.
- **All tests first:** writing every test up front tests imagined behavior. One test, one
  implementation, repeat.

## The loop

1. Write one failing test for the next slice of behavior. Run `just test`; watch it fail
   for the right reason.
2. Write the least code that makes it pass. Run `just test`.
3. Repeat until the ticket's "Done when" is covered.
4. Run `just check`. Tidy-ups and refactors happen at review (`code-review`), not mid-loop.

If something can only be checked in the running app (a permission prompt, the menu bar mark,
how fast text lands), cover the logic in MorseKit and check the rest with `run-morse`.
