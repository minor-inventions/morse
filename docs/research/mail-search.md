# Finding a message in Apple Mail

A one-day spike on 2026-12-22, run from a signed Morse Dev build on the shared Mac mini
(macOS 26.6.2). The code is parked on the `spike/mail-search` branch. It isn't merged.

**Question:** can Morse find the right message in Apple Mail quickly without asking for Full
Disk Access?

**Answer: not through Spotlight.** Spotlight returns no Mail messages to Morse. Outside reports
say that since macOS 10.15 Mail keeps its search index inside Mail, out of reach of other apps
even with Full Disk Access. So the plan's "Spotlight first, then AppleScript" route doesn't
exist. Finding the message has to go through Mail itself, over Apple Events. The AppleScript
timings were not measured: macOS asked whether Morse Dev may control Mail, and nobody was at
the Mac to click Allow (see "Still to measure").

## How it was run

- The build: Morse Dev, signed with the Apple Development certificate, hardened runtime on, not
  sandboxed. On the spike branch it also had `com.apple.security.automation.apple-events` and an
  `NSAppleEventsUsageDescription`. It was launched through `just run --here`, not a terminal or
  a test runner. Release builds are signed with Developer ID instead. Privacy permissions treat
  the app the same either way; Full Disk Access isn't tied to the kind of certificate.
- No Full Disk Access, checked from inside the app: it was refused on `~/Library/Mail` (error
  257), on Mail's container (257), on `~/Library/Safari` (257) and on the system permissions
  database (`EPERM`). An app with Full Disk Access can open all four.
- Only counts, timings and attribute names were recorded. No subject, sender, address, body
  or message ID was printed, logged or saved.

## Timings

| What | Runs | Median | Slowest | Result |
| --- | --- | --- | --- | --- |
| Spotlight (`MDQuery`), `kMDItemContentType == "com.apple.mail.emlx"` | 3 | 3.4 ms | 16.9 ms | 0 messages |
| Spotlight (`NSMetadataQuery`), same query, whole Mac | 1 | 3.3 ms | 3.3 ms | 0 messages |
| Spotlight, any email (`kMDItemContentTypeTree == "public.email-message"`) | 1 | not timed | not timed | 0 messages |
| Control: Spotlight for app bundles | 1 | 71 ms | 71 ms | 350 apps |
| AppleScript lookup by message ID, reply window, new message, `whose` search | 0 | not measured | not measured | stopped at the Automation prompt |

The control shows Spotlight answers Morse; it just has no Mail in it. A terminal without Full
Disk Access also got 0 from `mdfind`. There was no Full Disk Access process or second Mac to run
the same query as a positive control, and the AppleScript pass didn't run. So this Mac alone
can't rule out that its Mail is just empty. Mail has no preferences file in its container,
which suggests it was barely set up here. The forum reports below cover the case where Mail
does hold messages.

## What outside reports say

- From macOS 10.15, mail in `~/Library/Mail` stopped appearing in Spotlight's public index;
  developers suspect it moved to Mail's own Core Spotlight store
  ([Apple developer forums](https://developer.apple.com/forums/thread/121187),
  [Michael Tsai](https://mjtsai.com/blog/2019/08/29/spotlight-excludes-mail-folder-on-macos-10-15)).
- Full Disk Access doesn't bring it back: the same thread reports `mdfind` and `MDQuery` both
  come back empty with it granted. Houdah (HoudahSpot) says no setting gets an outside app into
  that index.
- On Monterey one developer could match a `.emlx` file by its file name, but searches on its
  subject or body returned nothing ([forums](https://developer.apple.com/forums/thread/683459)).

These reports are from 2019 to 2022. What we measured on macOS 26 matches them.

## Which route Milestone 3 should use

1. **Search inside Mail over Apple Events**, the plan's step 2 without step 1. Keep the search
   narrow so `whose` doesn't walk every mailbox: the inbox first, newest messages first, with
   sender and a subject word, then other mailboxes only if that misses. Open the match with
   `reply … opening window yes`.
2. **Measure it on Savi's Mac before building on it.** The spike measures how long a `whose`
   search, a lookup by message ID and opening a reply take. Without those numbers we don't know
   whether a big inbox makes this too slow.
3. **If `whose` is too slow:** Mail's own search box is the third route. It uses Mail's index,
   which is fast. AppleScript can't reach it, but Morse could type into it through Accessibility,
   which Morse already holds. That's visible on screen and brittle across Mail versions. It
   wasn't tried in this spike.
4. **Not recommended:** reading Mail's database files (`Envelope Index`) directly. It would be
   fast, but it needs Full Disk Access, which is the thing we're trying to avoid.

## Still to measure

Savi, on the Mac with your real mail:

1. Check out `spike/mail-search` and launch it with
   `just run --here MORSE_MAIL_SPIKE=/tmp/mail-spike.json MORSE_MAIL_SPIKE_ASK_MAIL=1`.
2. Click **Allow** when macOS asks whether Morse Dev may control Mail.

It picks up to five random inbox messages and keeps their details in memory only. It times:

- the lookup by message ID, in the inbox and across every mailbox;
- the `whose` search by sender and subject words;
- opening a reply window;
- making a new outgoing message.

It closes every draft window without saving and never sends. The JSON holds only counts and
timings. The Automation choice stays in System Settings → Privacy & Security → Automation; you
can remove it afterwards.

## Decisions for Savi

- **A new permission.** Anything that finds or drafts mail through Mail needs Automation
  permission for Mail: a macOS prompt the first time, plus the Apple Events entitlement and a
  usage description in the shipping app. The approved plan already assumes AppleScript, so this
  just makes the cost explicit. When it ships, `docs/guide.md` needs a line saying Morse controls
  Mail on this Mac and nothing leaves it.
- **No Full Disk Access.** The recommendation is to keep it that way, even though it would allow
  the fastest search.

Temporary line to test the review filter.
