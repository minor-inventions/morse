# Browser navigation fixtures

Run `just do-suite --only tab-next,tab-select-next,tab-previous,tab-first,tab-twins,tab-find-bar --runs 2`
on a free Mac with Chrome as default. Add `--typed` with the debug chat runner.
Use `--json` with a file path to compare the app's browser outcome and read
timings, when available, with the independent task grade.

The `tab-select-next` task uses the same destination as `tab-next` with
the explicit instruction “select the next browser tab”. Count them as two
phrasings of one action.

Tab one is the suite's unique marker. Each following page sends its visibility
under a distinct run ID. One visible page is required unless the marker is
selected and every other page is hidden. A missing report fails the check.
The twins case has two copies of the shop at positions three and five. First
starts at position three so moving back by one cannot pass.

On English Chrome the Find field appears in a separate panel. The runner
checks focus, dismisses the panel with Escape only in the frontmost isolated
test browser, then counts tabs again because Chrome hides the strip while
Find is focused. The app under test never dismisses Find. A browser with
different Accessibility labels can fail this fixture.

## Single-field edits

Run `just do-suite --typed --only contact-name --runs 2 --decider off`
to check the quoted text command. The two fields swap places between
attempts. The grader checks the exact name and treats a city change,
Save or Return as an unintended effect. This test asks only for entry.
Keep `set-name` as a separate case that requires saving.
