---
name: morse-debug
disable-model-invocation: true
description: Diagnose Morse dictation, paste, setup, permission or model failures from local traces and exported diagnostics. Use for incident triage, reproducing a failure, or verifying a fix against another build.
---

# Morse debugging

Start from the reported symptom, approximate time, build and affected Mac. Work from the repository root. Prefer the supplied **Export Diagnostics** ZIP over traces from the developer Mac. An older plain-text log can support a hypothesis but cannot supply missing trace events. Keep recordings, history and diagnostic archives out of git.

## Find the failing step

- For an export, run `just investigate "Morse Diagnostics.zip" --json`, then `just trace UUID "Morse Diagnostics.zip" --json`. Use `--build` on investigate to isolate a release. For local development use `just investigate --dev --last 1h --json` and `just trace UUID --dev`. A time window is relative to now, so omit it for old exports.
- Inspect both the affected trace and any evidence IDs. For a missing finding, use `just diagnose` and `just health` with the same source. Check which feature actually handled the request. An empty result can mean the recorder rolled over, history was cleared, or this build lacked that signal.
- For paste, prefer the delivery decision over launch grants. If trust and key posting disagree, check the running app's signature and location before recommending permission resets. For speech, distinguish digital silence, empty recognition, cleanup degradation and copy fallback. No metadata proves which words were lost.

## Reproduce and verify

Run `just investigate "Morse Diagnostics.zip" --save-cases --json` and pass the returned fixture to `just eval-cases FILE`. These synthetic cases test expected behavior for a failure class. If they pass before the fix, find a narrower reproducer. Never treat a passing safety fallback as proof that the original issue disappeared.

When asked to fix the issue, preserve a minimal test that fails before the fix and passes afterward. Use `just test --filter SUITE` and `just quality --json`. For independent exports run `just quality after.zip --baseline before.zip --json`. Inspect sample counts, excluded shared IDs and unmatched groups. Report direct observations separately from suspected causes, what changed, which checks ran, and remaining gaps. See docs/development.md for recorder limits.
