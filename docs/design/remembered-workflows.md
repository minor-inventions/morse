# Remembered workflows

Phase 6 design for user-taught Do it workflows. This is a storage contract.
The app must not enable it until the phase 4 review and replay path enforces
the same restrictions. No automatic learning from history.

## What the user controls

Teaching creates a session draft. After a successful run, the user can review
the name, ordered app opens and optional search destination, then explicitly
remember this version. Opening a search means opening the requested address.
It says nothing about whether the page loaded. Changing an app or destination
invalidates the old review. A failed, stopped or uncertain run cannot replace
a working version.

Show the current and previous versions by name. Restore changes the definition
only. It never launches anything. Forget deletes both versions. A fresh run
requires a new request, fresh input and all the usual privacy and stop checks.
If a saved app is missing, ask the user. Never substitute a website or another app.

## Data and deletion

Keep one versioned, owner-only file beside history in this installation's
Application Support folder. Store only a user-chosen short name and up to two
versions per name. Each version contains an ordered list of allowed app names
and an optional site identifier. Do not put secrets in names. Exclude query
values, addresses, transcripts, screen data, field values, coordinates,
credentials, raw commands, results, model instructions and approvals. Do not
pass the file to a model, logs, diagnostics or memory retrieval.

No access from private chat. Saving and replay require saved history.
Clearing history or turning retention off must clear the session and the file.
Otherwise keep definitions until forgotten or replaced. Report deletion and
save failures. Never silently overwrite a malformed or newer file. Test this
with temporary files, including a restart, a third revision and a failed save.

## Evidence before enabling

Run two distinct inputs through one reviewed definition. Inspect the persisted
file for both inputs. Confirm that rollback preserves the earlier app order,
and that rollback, deletion and inspection dispatch no actions. Compare
planner calls and actual destinations against independent direct commands.
Measure end-to-end latency separately. Never claim a speedup from saving alone.
