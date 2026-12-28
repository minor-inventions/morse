# Browser navigation fixtures

Run `just do-suite --only tab-next,tab-previous,tab-first,tab-twins,tab-find-bar --runs 2`
on a free Mac with Chrome as default. Add `--typed` with the debug chat runner.
Use `--json` with a file path to compare the app's browser outcome and read
timings, when available, with the independent task grade.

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
