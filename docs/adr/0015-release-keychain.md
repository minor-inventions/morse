---
status: accepted
date: 2026-12-08
deciders: [Savi]
area: [release, process]
supersedes: []
extends: [0010]
related: [0048]
code: [scripts/release.sh, scripts/release-keychain.sh, docs/RELEASING.md, .agents/skills/release/SKILL.md]
---

# 15. Release keys live in a keychain of their own that locks itself

Date: 2026-12-08. Status: accepted.

**Context.** Two keys make a Morse update that every installed copy accepts: the Developer
ID Application identity (Apple's signature) and Sparkle's EdDSA key (the feed's signature,
ADR 0010). Both sat in Savi's login keychain, which is unlocked whenever he's logged in.
The same Mac runs several agent sessions as his user, each reading web pages, issues and
dependencies. After one "Always Allow", any of them could sign a build with `codesign` and
`sign_update` without a prompt; `generate_keys -x` writes the EdDSA key to a file. The
threat model ranks this first (`docs/security/threat-model.md`, section 10, brief 1).
Options: a separate keychain that locks itself, or a separate macOS user that only
releases. A separate user is stronger but means switching users for every release. Savi
picked the keychain.

**Decision.** Both keys move to `~/Library/Keychains/morse-release.keychain-db`, which
locks after 5 minutes idle and on sleep. Its password is Savi's alone, kept in his password
manager, and differs from his login password. It stays in the keychain search list so
`codesign` and Sparkle's tools find the keys without new flags.

- `scripts/release-keychain.sh create` makes it; `status` and `verify` show where the keys
  are, reading names and attributes only, and never touch a locked keychain (that would
  put macOS's password dialog on screen).
- `just release` checks the keychain exists and is on the search list, then asks for the
  password once: in the terminal, or in macOS's own dialog when there's no terminal. It
  never takes a password as an argument or from the environment. For that run only, the
  idle timer goes to 30 minutes, because app signing and feed signing are two
  notarizations apart (about ten minutes) and 5 minutes would ask again in between. A
  trap puts the 5 minutes back and locks the keychain however the run ends.
- Before signing, it refuses to go on if a Developer ID identity or Sparkle key is still in
  any other unlocked keychain, and signs with `codesign --keychain` pointed at the release
  keychain.
- `codesign`, `generate_keys` and `sign_update` get "Always Allow" on the release keys.
  The lock is the barrier, not the per-app prompt: a locked keychain asks for its password
  whatever the app.
- The notarytool profile stays where notarytool keeps it. It can submit a build for
  notarization and read the submission history, but it can't sign anything, and a
  notarized build still needs the two keys above to become an update.
- Agents never unlock, export or read this keychain (AGENTS.md). Savi runs the moves
  himself (`docs/RELEASING.md`, "The release keychain").

**Consequences.** One password per release, and a few extra prompts the first time while
each tool earns its "Always Allow". An agent can no longer sign a release unless Savi types
the password. The gap that's left is the release itself: for up to 30 minutes the keychain
is open, and any process on the Mac could sign with it. So the dialog is only for a
release Savi has just started or approved; a password dialog at any other time means
something else is asking, and he clicks Cancel. Things this doesn't cover: the `gh` login
that can publish to `morse-releases`, and the notary profile's app-specific password,
which can also read his iCloud mail, contacts and calendars. Revisit with a separate macOS
user if an agent is ever caught triggering the dialog, or if releases get frequent enough
that the open window matters.
