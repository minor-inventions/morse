---
name: qa
description: Release QA for Morse - re-run the app compatibility matrix (docs/qa/compat-matrix.md) against the build about to ship, the automated rows with just live-test --app and the hand tests with the requester, and report what changed. Use before a release (the release skill points here), after a change to pasting, places, the key or password handling, or when someone says "QA", "test across apps" or "compat check".
disable-model-invocation: true
---

# QA

The matrix in `docs/qa/compat-matrix.md` is the checklist. This skill is the order to run
it in and what to report. Run on the commit being released.

For a single hand-test request (Terminal, IDEs, Messages or Claude), give the person the
relevant manual steps. Skip unrelated automated suites. Never drive those apps.
If the check host drops out, the command can fall back here. Verify this Mac is free too
before allowing that fallback. On a busy desktop, keep to offline checks and say which
live checks are still pending.

## 1. Automated (an agent, a free Mac)

`just live-test` takes over the keyboard of the Mac it runs on: the check host when this
Mac has one and it answers (`docs/check-host.md`), else this one; `--here` keeps it here.
The downloaded Morse must already be closed on the test host. If it's running, leave it
alone and wait for a free host through the coordinator.
The matrix is about apps on that Mac, so say which one you tested. Check nobody is using it
first (on the host: `ssh <host> "ioreg -c IOHIDSystem"` and the same awk):

```bash
ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {print $NF/1000000000; exit}'
```

Under a minute idle means someone is there: ask through the coordinator, or wait. The
script stops by itself if the target app loses the front.

1. `just test --filter CompatTests`: the bundle ID table. A known issue that no longer
   happens fails here; move its row into the matrix test.
2. The six `just live-test --runs 2 --mode hold …` lines at the bottom of the matrix
   (TextEdit, Notes, Safari and Chrome, text box and password field). Notes needs a
   scratch note with the cursor in it; delete it after. For every run, record:
   - ✓ and the milliseconds, or what went wrong;
   - `dictation left on the clipboard` (or `clipboard put back` on the password page);
   - the `Morse saw front: …` line: the place, and `password field true` on the password
     page.
3. `just live-test-release --runs 4` for speed numbers like an installed Morse's.
4. If needed, restore Morse Dev with `just install`. Leave downloaded Morse untouched.

Agents don't drive terminals, IDEs, Messages or the Claude app (a paste there can run a
command, reach a real person, or land in the agent's own box). Those are hand tests.

## 2. Hand tests (a person at the Mac)

Send the requester the "Hand tests" list from the matrix, numbered, through the
coordinator. Ask for one line back per test: worked, or what happened. Skip a test whose
area hasn't changed since the last release and say which you skipped.
Set `last` to the previous version without its `v` prefix.

```bash
git diff -M "v${last}..HEAD" --stat -- App/ \
  Packages/MorseKit/Sources/{MorseInsert,MorseDictation/Paste,MorseDictation/Projects,MorseContext,MorseShell/Dictation}
```

## 3. Report

- Update the matrix in the same PR as anything that changed it: a new mark, new
  milliseconds, a fixed bug's ❌ gone. Date the first paragraph.
- A new failure: an issue with steps and the `just live-test` line that shows it
  (diagnose it before fixing), and a ❌ with its number.
- For a release: one line per app group (browsers, Apple apps, terminals, editors, chat
  apps) in the release report: pass, or the issue numbers holding it back. A new ❌ in
  paste or password handling stops the release until the requester decides.
