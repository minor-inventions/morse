---
code: [project.yml, scripts/release-identity.sh, scripts/release.sh, scripts/promote.sh, scripts/install-app.sh, Packages/MorseKit/Sources/MorseCore/AppIdentity.swift, App/MorseApp.swift]
---

# 88. Builds made on a Mac are Morse Dev, a separate app with its own id, settings and keys

macOS keeps each privacy grant (Microphone, Accessibility, Screen Recording) for one bundle
id and one code requirement, and the requirement names the kind of certificate. Downloads
are signed with Developer ID and builds made on a Mac (`just run`, `just install`) with
Apple Development, and both were `fyi.savi.morse`. So System Settings showed one Morse row
that belonged to whichever copy was allowed last. The other copy found the switch on and
was still refused. Allow… clearing the row and asking again (PR #241) only moved the switch
from one copy to the other.

Every build is now "Morse Dev", `fyi.savi.morse.dev`, unless `scripts/release.sh` builds it.
That is the one place that sets `MORSE_APP_NAME=Morse` and `MORSE_BUNDLE_ID=fyi.savi.morse`,
and it, `promote.sh` and the beta workflow (which runs `release.sh`) refuse to ship any other
name or id (`scripts/release-identity.sh`). The default is the development identity, so a
build that forgets to say otherwise can't ship as Morse. Keying it off the configuration
wouldn't work: `just install` and betas are both Release builds. Keying it off the signing
identity wouldn't either, because betas build unsigned and are signed afterwards.

To macOS the two are separate apps, so each keeps its own grants, preferences
(`fyi.savi.morse.dev.plist`), Keychain items (service `fyi.savi.morse.dev.cleanup`) and
history and words (`~/Library/Application Support/Morse Dev`). Keys stay apart on purpose:
reading Morse's items would make macOS ask for the other signature, and a ChatGPT refresh
token works once, so two copies sharing one could sign each other out. Morse Dev originally copied settings, history, daily counts and words on
first launch. That put private text in development builds without asking. The one-time
copy now requires explicit opt-in (`just run --here MORSE_IMPORT_RELEASE=1`).
Existing Dev data stays in place. Downloaded models (`Morse/Models`, `FluidAudio/`), recordings for evals and the
assistant's debug files stay in the shared folder, because they are large or are read by
the repo's tools rather than by an app. The log subsystem stays `fyi.savi.morse` for both,
and the process name tells them apart. Both may be installed. Opening Morse still quits Dev to take
the shortcuts. Dev leaves Morse running and takes input only when launched alone.
Capture runs never take input, even on a Mac without Morse.

Earlier decisions on signing and storage, deleted when ADRs were trimmed:
[0060](https://github.com/minor-inventions/morse/blob/0fe1b36a1e0ec694cc9c97b9f466c4165983a96c/docs/adr/0060-builds-for-savi-s-macs-are-made-and-signed-on-th.md)
(builds for Savi's Macs are signed on the check host) and
[0013](https://github.com/minor-inventions/morse/blob/0fe1b36a1e0ec694cc9c97b9f466c4165983a96c/docs/adr/0013-local-history.md)
(local history). ADR 0084 still covers the release id and team that every shipped copy
trusts.
