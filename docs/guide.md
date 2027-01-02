# Using Morse

The full guide to what Morse does and how to use it: the key, where text goes, your words,
history, providers, search, meeting notes and privacy. For install and a short overview,
see the [README](../README.md). If something isn't working, see
[troubleshooting.md](troubleshooting.md).

This describes `main`. Some of it hasn't reached a release yet; each release's notes on
[morse-releases](https://github.com/minor-inventions/morse-releases/releases) say what it has.

## Getting around

Look for Morse’s two eyes on a warm paper square in Finder. The same face appears in
the menu bar. The dot beside it changes to sound bars while Morse listens, three dots
while it works, and `!` when something goes wrong. A pill at the bottom of the screen
shows what Morse is doing even in full-screen apps. On a screen with a notch, the notch
itself opens instead. At rest Morse stays out of sight behind the camera. Bring the pointer up
close below it and his face slides out on the right, his dot on the left. Click him to dictate, or pause there to see the
shortcut. He also stays out while a coding agent waits. In full screen he
stays tucked away. Pause on the camera to open it.
**Settings → General → Morse position** has a picture of each choice: Automatic, or the top or the
bottom of every screen.
With **Top**, a screen without a notch gets one too: bring the pointer up close below the middle of the
menu bar and he slides out there. In full screen, pause at the middle of the top edge. Wherever this guide says
the pill, it means whichever one you use. On first launch Morse
downloads its speech model (Cohere Nano, about 570 MB) and walks you through setup.

Morse no longer has Parakeet Clean and Parakeet Verbatim. If you dictated with one, Morse starts on
Parakeet Ultra if it's already on your Mac. Otherwise it downloads Cohere Nano, set to English, and you
can dictate once that's ready. If the download fails, Morse says so, and **Retry** in
**Settings → Dictation → Speech recognition** or **Settings → Local models** downloads and loads it. Once
another speech model has loaded at launch, Morse deletes its downloads of the two, up to about 880 MB. If
you needed **Retry**, that waits until the next time you open Morse. Another app that uses the same copy, or another
copy of Morse, has to download it again.

Parakeet Ultra runs on your Mac's Neural Engine, and macOS compiles it before its first
use: up to two minutes on an M1 Pro. It compiles it again after a macOS update, or after it clears
caches to free space on a nearly full disk, and the pill says "Preparing the speech model" until you
can dictate. Updating Morse usually doesn't repeat this step.

Choose **Take meeting notes** to start notes manually or have Morse ask when a call starts.
The preview button does not record. You only need to set up one feature.
You can choose **Set up later** and return from **Settings → Set up Morse**.

For dictation, choose **Dictate text** and **Continue**, allow Microphone and Accessibility,
then hold **Hold to talk** or use your shortcut. Release to see your words. While you speak, the dot in the pill
opens into bars that move with your voice. A practice
recording started in the practice window stays in that window, out of the clipboard and
history. Review your own words, then choose **Continue** to finish without an account.
**Try polishing…** lets you choose a local model, sign in with ChatGPT, or save
a provider key in Keychain. Morse transcribes speech on your Mac without an API key.
You can skip polishing. Review the draft before clicking **Polish
my words**. Only that text goes to the model you chose. A plan or API may charge for
usage. **Just this once** leaves future dictations alone. **Use for dictation** lets you
review and enable cleanup for future dictations. The optional GitHub link opens the public
project in your browser. When you choose **Done**, look at the bottom center of your
screen, or at its notch. Morse shows your shortcut there. Tap it to start talking and tap again to finish,
or hold your dictation shortcut and release to paste.

Choose **Open Morse** from the menu bar. The sidebar has five tabs for
Dictation, Meetings, Dictionary, Insights and Settings.
Can’t see Morse in the menu bar? If the notch hides the icon, open Morse
again from Applications or Spotlight and the same window comes up.

While the window is open, Morse appears in the Dock and **⌘Tab**. Close the
window with **⌘W** to keep dictating in the background. To stop Morse completely,
choose **Morse → Quit Morse** or press **⌘Q** while Morse is in front.

Press **⌘,** or choose **Settings…** in the menu bar to open Settings in the same
window. Use the sidebar to return to your place. Inside Settings, click the back
arrow or press **⌘[** to return to the previous page.
When you reopen **Set up Morse** from Settings, **Back to Settings** leaves practice
in the same window. Saving a model returns you to the feature you were configuring.
**Models and connections** groups accounts, local models and coding agents.
Morse leans toward your pointer and dozes off after 30 seconds of stillness
in the active window. Move the pointer to wake it. Rub the top of the face
back and forth for a smile, or press and hold to squish it. Click the face beside
the name for a wink. Try three quick clicks to make Morse dizzy. Copy a dictation
to see a smile. With Reduce Motion on in macOS, Morse shows still expressions.
The window picks up a soft tint from the desktop. Reduce Transparency or Increase
Contrast in macOS gives you a solid background.

**Cohere Nano** listens for English unless you pick one of 13 other languages beside it in
**Settings → Dictation → Speech recognition**: Arabic, Chinese, Dutch, French, German, Greek, Italian,
Japanese, Korean, Polish, Portuguese, Spanish or Vietnamese. It runs on the graphics chip, so while a game
or a video export keeps that chip busy, your text takes longer to appear: about two seconds with the chip
fully busy on an M1 Pro. It uses about 680 MB of memory while Morse is open.

**Parakeet Ultra** doesn't use the graphics chip, so it stays quick then. It has two modes in one download (about 630 MB).
**English** applies English formatting rules for numbers and code. **Multilingual** supports
25 languages including English and keeps digits as transcribed. If you previously picked
Parakeet Multilingual, Morse keeps that selection as Ultra’s Multilingual mode.

**TinyASR** is a smaller English option (about 34 MB). It runs on this Mac and listens for
words from your vocabulary. It makes more mistakes: about 6 in 100 words on clear English
recordings in our test, and names suffer most. Choose TinyASR in **Speech recognition**
or download it first in **Local models**.

## Development updates

For developer previews, look for a release with `-development.` in its name on
the [releases page](https://github.com/minor-inventions/morse-releases/releases).
Install its **Morse.dmg** in Applications, then select **Settings → Updates →
Development**. Stable is the default on a fresh installation. Development
replaces the regular Morse app and shares its settings and history. Switching
channels waits for a higher build number. Previews are published manually.

## Beta updates

Open **Settings → Updates** and pick **Beta**. Morse checks right away and offers the newest
beta. The page shows the build you're on, like **0.4.0 (286)**, and the Updates row in
Settings says which channel you follow: **0.4.0 (286) · Beta**.

If you don't see the choice, your copy was built on your Mac, or it's older than this page.
Download `Morse.dmg` from the newest entry with `-beta.` in its name on the
[releases page](https://github.com/minor-inventions/morse-releases/releases), quit Morse,
open the disk image and drag Morse to Applications (choose **Replace** if asked). Then pick
**Beta** in **Settings → Updates**.

**Going back to Stable.** Pick **Stable**. Morse can't install an older version over a newer
one, so you stay on the beta you have until a newer stable release comes out, and the page
says so. To go back now, use **Download Stable** there and install it over the beta. A stable
build older than your beta keeps your words, keys and permissions, but:

- Cleanup set to on-device or ChatGPT stops cleaning until you update again (your text still
  pastes).
- Cohere Nano, TinyASR or Parakeet Ultra is replaced by Parakeet Clean, which downloads again (about 440 MB).

## Switches and shortcuts

**Dictation** has a switch beside the title. Turning it off frees its shortcut for other apps, hides the
idle pill, and keeps your shortcut, model and history.

Click the key below the title and press a shortcut, even while dictation is off. Press Esc to keep the
old shortcut. The arrow offers suggestions. Use ⌃, ⌥ or ⌘ with a key, or a modifier on its own. In the
shortcut menu, choose **Hold and tap settings…** to use the same key for both gestures or a
different one for each. When switching layouts, Morse leaves a taken key’s field empty.

**Settings → Shortcuts** has the Dictation shortcuts and the one that opens [Search this Mac](#search),
⌃⇧Space unless you change it. If Dictation is off, you can turn it on from that page.
You can also change or clear **Mark** (⌃⇧B) and **Quick note** (⌃⇧N).
They work across apps only while Morse records a meeting.

## Dictating

**The key.** Hold ⌥Space and talk, then let go. Or tap it, talk hands-free, and tap again
to finish. You can also use a modifier on its own like Right ⌥ or 🌐 Fn.
After a second of holding that modifier, a mouse click
keeps the recording going. Esc still cancels.

**Where the text goes.** For a modifier alone, Morse checks that the same app is
still in front before recording. When Morse detects there’s no text field to paste
into, it copies the full dictation. The bottom pill shows **Copied instead** and ⌘V
for five seconds. The camera notch keeps a preview. Click a text field and press ⌘V to paste. Morse also copies
ordinary dictation if you switch apps or it can’t verify the original app.
In T3 Code and some other editors and terminals, Morse still tries to paste when
focus is unclear because these apps can accept text without reporting a field. If Accessibility reports a
different text field when transcription finishes, Morse copies ordinary dictation instead of pasting.
A switch between tabs or conversations can still go undetected when the app reuses
the same field or doesn’t identify it. If the microphone stops
delivering audio, Morse tries to recover what it heard locally. It tells you whether
it copied partial text. It never pastes the fragment, sends it to cleanup or adds it to History.

**Music while you talk.** Turn on **Settings → Dictation → Turn other sound down while I dictate** and
Morse lowers what your Mac plays to a fifth of its volume while you talk, then puts it back. If you change the volume
meanwhile, yours stays. It leaves calls alone, and outputs with no volume of their own, like some
displays. It’s off unless you turn it on.

**Recovering a dictation.** The bottom pill shows **Partial text copied** only when
the clipboard accepted the fragment. Press ⌘V and check where the text ends. If
Morse couldn’t transcribe your words, use the shortcut shown to dictate again.
When a permission blocks dictation, **Open Settings** takes you to the relevant
pane. For private dictation, **Nothing copied or pasted** means you’ll need to
dictate again after allowing access. Click × to dismiss the message.

**Format as you speak.** Finish a dictation with a separate sentence such as
“Can you turn that into bullet points?” or “Make that shorter.” Morse uses a
local model to edit the words in that recording before pasting. Try “Make that a list”, “Bullet points please”
or “Can you organize that into three points?” List requests can work without
a sentence break. Tone changes still need one. If the model can’t produce a usable edit,
Morse keeps the full dictation. This skips terminals and private fields.

**Speak punctuation in prose.** If Morse hears “Are you ready? Question mark”
with the question already punctuated, it can drop the redundant cue. Short
questions like “Are you ready question mark?” also become “Are you ready?”
when the speech model puts punctuation after the cue. To split
two short sentences, try “Thank you new paragraph see you tomorrow period”.
Both cues matter. A lone “period” can be an ordinary word. These shortcuts
apply to English prose, outside code, terminals and private fields. Ambiguous phrasing can stay literal.

**Correct yourself in one recording.** Say “Let’s meet on Friday. Morse, replace
Friday with Monday” or “Let’s meet on Friday, actually make that Monday” before
releasing the shortcut. Morse applies the correction locally before pasting.
You can also say “Let’s meet on Friday. Replace Friday with Monday.” The phrase
must occur exactly once. Without a pause, repeat the phrase immediately before
and after “replace”. A separate recording still needs “Morse, replace…”.
“Actually make that”
works for a final weekday or time. If the target is unclear, the full utterance
can remain. The same exclusions as formatting apply. Say “Morse, undo that”
on the next take within 45 seconds to restore the original draft.

**Change your mind as you speak.** In English, try “Send it to John, sorry, James”
or “Meet at three, no, four thirty”. Morse can resolve one clear correction in a
short recording locally, even with cleanup off. This covers common names, days,
times and amounts. Keep the unit in both amounts. For example, say “fifteen
thousand, actually fifty thousand”. Unrecognized wording follows your normal
cleanup settings. Check names and figures before sending.

**Clarify a spelling.** Finish with “My name is Savi, S-A-V-I”, “Email Sara,
Sara with an H” or “Live Kit, one word, capital L and K”. This depends on
the speech model hearing individual letters. When a spelling changes, the
menu bar can offer to save it in Dictionary. Saving is optional. These
corrections skip terminals and private fields.

**Fix a name by typing.** Correct a name in the text you just dictated, and Morse offers in the menu bar to
save the spelling in Dictionary. He looks at that text for up to half a minute, or until your next
dictation, in text fields that let him read it. Nothing is saved unless you choose **Save**. He offers
only another spelling of what sounds the same, like “Sara” and “Sarah”, or a longer name that’s close, like
“blood hacks” and “Blood Hex”. Another day, a name that sounds different, or just a first capital isn’t offered.

**Continue or correct a thought.** In a supported text field, leave the cursor
at the end of your last dictation and dictate again within 45 seconds. Morse
adds a space between takes where needed. In recognized code editors (including T3 Code)
and AI chat apps, start a separate edit with “Morse” so ordinary instructions like
“Make it more reliable” go to your agent. Formatting at the end of a single recording
still works as above. Try these English follow-ups:

- Say “Morse, new paragraph. Here’s the next point.” to start a paragraph.
- After “Let’s meet Thursday at three”, say “Actually, make that Friday at four.”
  This works for a day, a time after “at”, or both at the end of a sentence.
- Say “Morse, replace Sara with Sarah” to replace a unique word or phrase in
  the last take. After a short replacement, open the menu bar and choose Save
  to remember that spelling in Dictionary. You can also say “Morse, remember that
  spelling” as your next dictation in the same app within 45 seconds while the offer
  is available. This saves the offered change across apps. Dismiss the offer to skip it.
  Morse matches a unique whole phrase, including in lists. If the match is missing
  or ambiguous, try a longer phrase within the original 45 seconds.
- Say “Morse, undo that” on the next take to restore the draft before the last
  voice edit, including formatting in one recording. This keeps one previous version
  in memory for up to 45 seconds. It never invokes the app’s Undo command.
- Try “Make that sound more professional”, “Turn that into bullet points” or
  “Actually, move that meeting to Friday”. For a free-form edit, address Morse
  directly, for example “Morse, give the opening a warmer tone”. The transcript
  needs a pause marked by a comma, period or colon after Morse for free-form edits.
- “Remove the last sentence” works locally without a model if another sentence remains.

For a likely rewrite, Morse uses Apple Intelligence or an installed Gemma model.
It prefers Gemma when OpenWhispr cleanup is active. This works even with
cleanup off. The previous take stays on-device. Ordinary dictation still follows
your cleanup settings. Rewrites are limited to the previous 2,000 UTF-16 units
(a longer take is skipped entirely). An unavailable model or a rejected rewrite
leaves the text alone. Review edits before sending, since models can change meaning.

Morse checks the field, cursor position and previous text before editing.
If it recognizes a correction to a tracked take but can’t verify or edit the
text, it can copy the revised sentence instead. When you see “Revision copied”,
select the original text before pressing ⌘V. This includes T3 Code when it
reports only a web view. In terminals, private fields,
and other editors that never report a cursor, dictation works as usual and you may
get the literal words. A follow-up edits text only.

**Add to what’s there.** Put the cursor anywhere in your text and dictate. Morse adds a space if one is
missing, and in the middle of a sentence starts common English words small: “I went to” and “The store”
become “I went to the store”. If the next words look like a name or a title, the capital stays. A single small word right
after a full stop or colon gets no space, so “self.” and “title” stay together. This needs a text field that tells Morse
where its cursor is, so some editors and web apps leave it out. Terminals do too.

**Permissions.** Dictation setup asks for Microphone to hear you and Accessibility to press ⌘V
and detect a modifier used alone. Without Accessibility, paste ordinary dictation
yourself. Morse treats a password field or secure input detected in the starting
or current app as private for the rest of the take. If the target changes or
becomes unknown while the take is private, Morse discards the text even if
you switch back.

When Morse opens Accessibility in System Settings, turn on Morse.
If it’s missing, drag it from the small panel under the window into the list first.
After a drop, the panel shows how to turn on the switch. **Already listed?** takes you
straight to that instruction. If you minimize System Settings or switch Spaces, the panel
hides and returns with Settings. The panel closes when Morse detects access. You can also
close it with ✕. Setup
checks access again when Morse returns. If you chose Later, use **Reopen** in setup,
even if you opened Accessibility in the meantime. If you had to add Morse again,
turn on its switch and choose **Reopen Morse** to check access again.
Outside setup, Morse reopens when it detects the change and nothing is in progress.
For Microphone, just turn the switch on.

Opening Settings again leaves your switches alone. If Accessibility is already on
and setup is still waiting, click **Reopen Morse** in setup. Morse checks again and
continues setup. Outside setup, quit and reopen Morse yourself. If it still asks,
check that you’re running the copy in Applications and looking at the right row
(Morse Dev has its own). An older copy signed differently can leave a stale entry.
In that case, select the affected row, click **−**, then add the current copy and
turn it on again.

## Your words

**Your words.** Morse knows about 200 common developer words. In terminals, code editors
and the Claude and ChatGPT apps, “use effect” becomes `useEffect`. In prose, including
browsers, “use state funds” and “our local host” keep their ordinary spelling.
If the speech model hears “git div” in a coding app, Morse writes `git diff`.
If you use a Git alias called `div`, add `git div -> git div` to your dictionary.
In any app, if the focused window shows a distinctive spelling like `OpenWhispr` or
`auth_token_cache`, Morse can use it when you say “open whispr” or “auth token cache”.
This also works for terms like `API`, `Qwen3`, `Node.js` (“node dot js”) and
`react-query` (“react query”).
Morse uses up to 24 window spellings per dictation. An existing spelling in your dictionary,
the project or the starter list takes priority for the same phrase. On Mac, if Morse
applies a code rule such as joining a spoken path, it skips window spellings for that dictation.
If you say “dash” or the model hears a flag like `--json`, Morse skips window spellings for that dictation.
An app may expose little text or respond too slowly, in which case Morse continues without those hints.

When the terminal in front is in a project (Claude Code is working there,
or the prompt sits in a git repository), a code editor's window shows a file or workspace in
a git repository (Cursor, VS Code and Xcode; other editors when their window names the file),
T3 Code shows a “project / thread” title matching a Git folder directly under your
home folder, or the Claude app is in front with Code
sessions open, it also learns that project's file and function names (in the Claude app, the two
projects whose sessions worked most recently), and in code apps the code names on screen
near the cursor. In T3, a project label can match a different checkout with
the same name. Morse skips hidden folders and symbolic links for this lookup.
In large projects, when the filename list fills up, Morse gives source files
priority over other files. This can leave out some asset and document names.
When space in the Parakeet word checker is limited, your own spellings get
priority, then nearby identifiers, then other project names. When the speech model nearly hears one of those names ("app modal dot
switch", or "app model docs work" said fast), Morse writes the real name
(`AppModel.swift`). If Parakeet hears a listed filename like “core tests dot swift”,
its word checker keeps it even if another file sounds similar. It also keeps
matched dictionary names written as two or more capitalized words, such as
“Jordan Blake”, when checking a similar spelling. The list of names stays
in memory on this Mac. Add your own in **Dictionary**, or in
`~/Library/Application Support/Morse/words.txt`, one per line, how you say it and how it's
written:

```
app model dot swift -> AppModel.swift
fluid audio -> FluidAudio
```

Right-click a dictation in the menu bar popover and choose **Fix a Word…**. Or select a row
with ↑ or ↓ and press ⌘E. Click a word or Shift-click to select a phrase.
With the keyboard, use ← or →, hold Shift to extend, then press Return. Check **You say** against what you actually said,
edit **Write** and press Return. For example, to undo `useState`, put “use state” in both
fields. Each word is also a button you can reach with the keyboard.
Use **Dictionary → Add a word** to save a spelling. The sidebar face nods when the new entry saves, unless Reduce Motion is on. **Undo** restores the last
removed spelling while the page is open. Your own entries in Dictionary take priority over learned fixes. **Dictionary** →
**Try a phrase** previews code spellings locally, using the starter list and your saved
words. It skips project names, speech recognition and cleanup.

In code apps, “lower camel case token count” gives `tokenCount`, “dot env” at the start
gives `.env`, and “open app model dot swift” includes `AppModel.swift`. In terminals and
editors, “open a P R for CI CD” gives “open a PR for CI/CD”. “Dot product” and “forward
slash key” stay literal. The speech filter keeps brackets and parentheses in `items[0]`,
`map(transform)` and “(only on failure)”. It removes only the standalone noise markers
`[BLANK_AUDIO]` and `(keyboard clicking)`.

## History

**If history is damaged.** Morse recovers the entries it can read and tells you if it had to skip
any. If it can’t read any entries, it leaves the file untouched. New entries then last until you
quit. To start fresh, choose **Clear all Morse history…** in History options. If the files can’t be deleted then,
Morse says so and doesn’t show what was in them again. The deletion finishes on a later successful save or retry,
including when you next open Morse.

If Morse can’t read the separate daily counts file, Insights uses recent dictations and
keeps new counts in memory until you quit. Morse tries the original file again at the next
launch. Clearing history or turning off saving still deletes it.

**Polish with Claude (Beta, Development and standalone Morse Dev).** Choose a Claude model in
**Settings → Dictation → Polish with Claude** first ([how to connect it](#providers-and-cleanup)).
With Claude.ai reported as the sign-in, hover over a dictation and
click the wand or right-click **Polish with Claude…**. Review the original and
the model, then click **Send to Claude**. Compare the result and click **Copy**
to put it on the clipboard. Closing the sheet leaves the original in history.
This doesn’t change your automatic Cleanup choice or replace text in another app.

**Chats from the Assistant.** Earlier versions had an Assistant and kept its chats with your history.
Morse no longer shows them. They stay in the history file until the day they would have expired: 30 days
after the chat, or 7 if you had chosen that. To remove them now, choose **Clear all Morse history…**,
which also clears your dictations.

**Browse dictations.** Open **Dictation** to see dictations grouped by day.
Choose an app from **All apps** beside the title. In a narrow window, click
the filter icon. Choose **All apps** again to include dictations with no
app identifier. Widen the window to see how you're doing beside the list: your words a
minute (after 2 minutes of timed talking in the last 7 days), this week's words against the 7 days
before, and code names Morse spelled right (left out while there are none). Before there's a
speed, this week's words come first, with "Speed shows after 2 min of talking" and how much
is timed so far in whole seconds ("· 38 s so far"). Words filled in from history have
no timing. A change that rounds to zero percent shows as “up less than 1%” or
“down less than 1%”. Only identical counts show as the same.
Under the numbers, every day since you started is written as Morse code, one line per
7 days ending today: a light day (under 600 words) is a dot, a heavier day a longer dash,
a day off a gap. Today's mark is red. Nothing in the column moves.
The menu bar popover shows this week's line too, beside your words a minute (or, before 2
minutes of talking, today's words). Click it to open Insights. It isn't there until you've
dictated this week.

**Insights.** Click **Insights ›** under the column, or **Insights** in the sidebar, for the
whole printout: words a minute and how much of your speech they were measured from, this
week's words, dictations, code names and words taught in the Dictionary, every week of tape
with its first day and its words, and "Dictations by app" this week. Point at a
day for its words and dictations. The page, Dictation summary and both share cards use Allo.
Before there's a speed, the big number is this week's words, with when the speed shows;
the week's words aren't repeated in a Words line, and its "first week" (or change against the
week before) follows the dates.
A line with nothing in it (no code names, no words taught) is left out rather than printed as
0, and in your first 7 days the week reads "first week". **Share…** sits at the top right, and
the privacy line is the printout's last line. In a wide window the page opens into two: this
week on the left (the speed, the week's numbers, its apps) and every week's tape on the right. In the narrowest window each week's first day and
words sit above its marks, and a line too long goes on to the next row. It reads the daily counts file; it never goes back through your history.
On the day your total passes 100,000 words (then 250,000, 500,000 and each million), the
page prints "crossed 100,000 today" on its own line above the companion, which looks up at
it once (in the narrowest window, the line goes under this week's marks). The next day it's gone.
The companion also celebrates once when you see it on the day you cross 10,000 words
or one of those larger milestones. Reduce Motion skips the celebration. Morse remembers
the highest milestone celebrated on this Mac and never sends a notification about it.

**Share…** at the top of Insights, or beside "Insights ›" on Dictation, shows the card
you'd post: your words a minute, this week's words and code names (once there are some), and your tape since you
started, with what Morse is and where to get it. Pick **Terminal** or **Paper** at the top
(← and → switch). **Copy Image** (or Return) puts it on the clipboard as a 1200 × 630
picture; **Save Image…** saves the same PNG; **Share** opens the Mac's share menu (Messages,
Mail, AirDrop and the rest, with Copy Image and Save Image… at the top) and sends the
picture with the line "Made with Morse: https://github.com/minor-inventions/morse", so the
link can be clicked; Copy Image copies the picture alone. Esc closes it. It
isn't there in a week you haven't dictated.

In the menu bar, click a dictation or use ↑ and ↓ to select one and press ⌘C or Return.
The menu closes once Morse copies the text.
Hover over the sleeping face to see your dictation shortcut.
Move away to collapse the pill. A smile and checkmark briefly confirm insertion.
The bottom pill shows a waveform and elapsed time while you dictate. Click the
square to finish, release a held shortcut or tap again in hands-free mode.
Click **×** while recording or transcribing to discard this take. This prevents
delivery but can’t recall text already sent for cleanup. At the camera notch,
hover during hands-free recording to reveal **Finish**. The light around Morse swells with
your voice. It turns green when meeting notes are ready and amber when something went wrong.
For a solid pill or notch without the light, turn on **Reduce transparency** or **Increase contrast** in System Settings →
Accessibility → Display.

## Providers and cleanup

**Choose models.** Open **Settings → Dictation** for **Speech recognition** and
**Automatic polishing**. The gear on the Dictation page opens the same settings. The back arrow returns to where you started.

Manage connections in **Settings → Accounts & API keys**. To set several models at
once, choose **Use defaults**, pick a provider and check the changes you
want. They start checked, except meeting summaries that would go to a provider: check that one yourself. You can review the old and new models before you apply them.
When you add an account or a key in **Accounts & API keys** that Morse has a model to recommend for, it shows
the same review: dictation cleanup and, for ChatGPT, OpenAI and Anthropic, meeting summaries. If you add one while choosing a
model for a task, you go back to that task instead. Connecting a provider or downloading a model
leaves your choices alone until you confirm.

**Settings → Local models** lists downloads by task. Choose **Download**, then **Use** to switch speech or cleanup models.
A checkmark shows the current model. Pick the mode under **Parakeet Ultra** here or in
**Speech recognition**. Switching modes reuses the same download. Morse uses the mode selected
when it starts transcribing, so switching while you’re still speaking can affect that dictation.
If another model is in use, Morse saves the mode for the next time you use Ultra.

If your connection drops while TinyASR, Cohere Nano, OpenWhispr, Gemma 4 E2B or EmbeddingGemma 2 downloads, Morse
picks the file up where it stopped. If the connection stays down for about ten seconds, or
goes silent for a minute, the download fails. **Retry**, or **Download** after you quit Morse,
continues from what arrived. That part waits in macOS’s temporary folder. **Cancel** deletes it,
and Morse deletes one left for two days when it next opens or downloads a model.

Open the **•••** menu to delete a download or open its source on Hugging Face in your browser.
Switch away from a model first.
Apple Intelligence is part of macOS and has no download to remove.

**Settings → Search this Mac** lets you find apps, documents, pictures and recordings.
The optional **EmbeddingGemma 2** download (about 839 MB) adds search by description.
When search is on and the model is installed, Morse indexes apps in the background at launch.
**Manage…** there opens Local models at the search download. If indexing fails,
choose **Retry**. Deleting EmbeddingGemma 2 turns off search and retains your index and locations.
The same model finds meetings by what was meant (see [Search](#search)).

You can open apps by name while indexing runs. A search by description waits for
indexing to finish. Morse keeps the index in memory until you quit and releases the
model after a minute of inactivity, so a later search may need to reload the model.

For on-device cleanup, choose **OpenWhispr Text Edit 0.8B** (529 MB) or Apple Intelligence
where available. OpenWhispr runs locally in a separate process. Morse releases the model after
90 seconds of inactivity. **Gemma 4 E2B** (about 3.6 GB) is a separate download for meeting
notes and revisions. You can dictate without downloading Gemma.

If you used Gemma or Qwen3 for local cleanup, Morse switches that selection to OpenWhispr
and tries to download it at launch. A failed download retries on up to two more launches.
**Cancel** stops automatic retries. You can download it later in **Local models**.
The switch leaves existing model files in place.

Local cleanup can leave spoken corrections in place. If an edit drops the
replacement or rewrites the sentence, Morse keeps the original dictation. A dictation with no filler,
repeat or correction doesn't go to local cleanup, however long it is.

**Connect providers.** Settings shows saved connections. Choose **Add provider…** for another
account, an API key or a server. Ollama and LM Studio are optional server presets.
Keys stay in Keychain. Open a provider to see which tasks would be affected by
replacing or removing a key. Morse never changes the paying account on its own.
The first launch after the update that removed Fish Audio, Exa, Phonon and the echo
canceller deletes, once, the Fish Audio and Exa keys Morse saved in Keychain and the Phonon
and LocalVQE models it downloaded (under `~/Library/Application Support/FluidAudio/Models`).
It touches nothing else; if a removal fails, it tries again at the next two launches.

**Cleanup (optional, off by default).** In **Settings → Dictation → Automatic polishing**, choose a
local model, ChatGPT, or a connected provider. You can use an
API key for OpenAI, Anthropic, OpenRouter, Google Gemini or Groq, or connect a
server that speaks OpenAI’s API. Morse sends only the current text when it needs
cleanup. It skips private dictations.
If the reply is slow or changes a number or a negation like “without”, Morse falls
back to the text from before cleanup. It also checks for lost instructions when a
request sounds like a correction. For example, in “Text John. Sorry, Jane, can you
call him instead?” Morse keeps both names and the instruction to text John.
When checking a spoken correction, Morse also compares the words inside each
quotation. If cleanup moves an instruction into or out of a quote, Morse keeps
the original text.
In code apps it also checks the spelling and order of flags, paths and identifiers
such as `--dry-run`, `AppModel.swift` and `API_KEY`.
A direct correction like “Old.swift, no, New.swift” can keep just the replacement.

**Claude Code (Beta, Development or standalone Debug builds of Morse Dev).** The installed app
offers this connection while Beta or Development is selected in **Settings → Updates**. It’s only for
[Polish with Claude](#history), one past dictation at a time. Automatic polishing never uses it. Joining Beta
doesn’t run Claude Code. Switching to Stable stops any Claude Code request and removes
the connection. This applies even while you’re still on the same build. Other providers keep their settings.

Open **Settings → Dictation → Polish with Claude**, then **Use Claude…**. If Claude Code is missing, choose
**Install Claude Code** to install Anthropic’s command-line app for your Mac account.
Morse checks for a saved sign-in and available models. If needed, choose **Sign in
with Claude** and finish in your browser. Polish with Claude only works with a Claude.ai sign-in.
If Claude Code uses an API key, Anthropic Console or another provider, Morse says so and offers no
models, because the request would be billed or sent somewhere else.

Review the model and what Claude Code receives, then confirm.
On restart, Morse can resume a verified Claude.ai choice after checking the same
installation, account, organization and model. If these change or can't be verified,
choose Claude again. A Claude model you had picked for the Assistant carries over if the Assistant
was on. The separate Anthropic API choice for polishing keeps its key.

**OpenRouter.** Save the key once under **Accounts & API keys**. Under Automatic polishing, choose
**Search models…**, then **Load models**. Search the list and review your choice.
OpenRouter may charge for requests.

**Use your ChatGPT plan without an API key.** Open **Settings → Dictation → Automatic polishing**, click
**Continue with ChatGPT** and approve plan access in your browser. Choose one of
your account’s models. Speech recognition stays as it is.

Morse keeps a separate sign-in. Cleanup sends one transcript at a time with
storage off, outside your ChatGPT and Codex conversations. It uses the selected
plan or credits and never falls back to a paid API key. If Morse pauses at a
limit, Settings says **Usage limit reached**: check **Manage usage** and choose
**Resume** once you have usage available.
You can add another workspace with **Add provider…**. Signing out clears that
account’s tokens from Morse and leaves the ChatGPT app and Codex signed in. An account
whose sign-in is gone from your Keychain drops off the list, and a task that used it asks
you to choose a model; continue with ChatGPT again or pick another account.

## Search

Press **⌃⇧Space** in any app to open **Search this Mac**. It finds apps and what was said in your
meetings right away. Files, photos and recordings need a one-time setup. You can change the shortcut in **Settings → Shortcuts**.
Everything you search for stays on this Mac.

If you used the Assistant in an earlier version, search opens with the shortcut you had for it, or
stays off if you had none. Search isn’t affected by the Assistant having been turned off.

**Opening apps.** Type the start of an app’s name, or of any word in it, and press **Return** to open the
first match. Click another match to open that one. Names work without a model, an account or any
permission. Morse checks the Applications folders for your account, all users and macOS, including
subfolders, and running apps kept elsewhere.

**Finding what was said.** Ask about a meeting in your own words, such as “What did we decide about pricing?”.
Morse shows up to two lines from each of the three best meetings, from the transcript or the summary. Press **↓**
and **↑** to choose one and **Return** to open its meeting, or click it. A line from the
transcript opens there. Private typed and spoken notes are left out.

It matches words at first. With search on and EmbeddingGemma 2 downloaded, it also finds what was meant:
“when do we run out of money” finds “eleven months at the current burn”. Use two words or more. Morse reads each
finished meeting for this in the background, once its summary is written and again if either changes, and waits while you dictate. Until it has, that meeting is found by its words.

With search on and EmbeddingGemma 2 downloaded, you can also describe an app: “database manager” or
“app for annotating PDFs”. Morse uses what each app tells macOS about itself, such as its
category and supported file types, plus extra descriptions for some common apps. If nothing is a clear
match, it shows no app.

**Find files.** Choose **Set up search…** in the window, or go to **Settings → Search this Mac**
and turn it on. Morse preselects Desktop, Documents, Downloads,
Pictures, Movies and Music when available on an internal drive. It also preselects
projects it finds in common development folders. Uncheck any folders or projects
you want to leave out. Use **Add folder…** for other locations, including folders
on a locally connected drive with a stable volume ID. Network shares are excluded.
If a drive is disconnected, Morse keeps its index and hides its results. Reconnect
the same drive and open search or choose **Refresh index** to check for changes.

Choose **Privacy & exclusions** to see what Morse skips.
Choose **Continue**, then **Use basic search** or **Download and turn on**.
If you already have the search model, choose **Turn on search**. You can uncheck
all locations for apps and meetings only when the model is installed. macOS may ask for access to individual folders.
**Apple Photos** is checked in new setups. Uncheck it to skip the Photos prompt.
Existing setups keep their choices. Removing the last location keeps app and meeting search on
if its model is installed. Otherwise search turns off until you choose locations
or download the model and turn it back on. To add or remove Photos later, use the
**Apple Photos** switch in **Settings → Search this Mac**. You can
also select just Photos. If you denied access, you can allow Morse in
**System Settings → Privacy & Security → Photos**. Folder search works either way.
Selected folders include their subfolders and projects. Use **More → Exclude
subfolder…** to leave out a nested project. Morse remembers your selections and
exclusions when it restarts.

Try “lease renewal”, “invoice from last month” or “the project I was working on yesterday”.
Choose **Show in Finder** on one of up to 30 matches. Library results have an **Open in Photos** action.

Morse searches filenames and words in plain text, Markdown, RTF and PDFs with
selectable text. It reads up to 64 KiB from text files and up to 20 pages of PDFs
up to 32 MiB. With EmbeddingGemma 2, it also matches the beginning of supported
documents and the names of folders and projects by meaning. Other files such as
source code are searchable by name. Project folders are recognized by
markers such as `.git`, `Package.swift` and `package.json`. Dates use modification
times, last use when available from macOS and recent files inside a project.

**Images and screenshots.** Try “screenshot with payment declined”.
Apple Vision reads words on saved screenshots locally, even without downloading
EmbeddingGemma 2. Morse recognizes screenshots by their macOS marker, a name
starting with Screenshot or Screen Shot, or a parent folder named Screenshots.
File names are searchable first. The words on screenshots follow, one screenshot at a time.
With EmbeddingGemma 2, describe what you see, like “picture of a red bicycle”.
Results show small previews. Morse searches image files in your chosen folders,
including JPEG, PNG, HEIC and WebP. Images in folders over 32 MiB or 100 megapixels
remain searchable by name only.

With Apple Photos enabled, Morse uses PhotoKit to search your System Photo Library.
It skips hidden photos and videos and never crawls library packages. Photos results use
the date taken when available. Morse watches for library changes and uses only
locally available images for previews, screenshot text and visual search.
A picture stored in iCloud may match by filename alone. Morse won't download
originals for indexing. Opening a match in Photos can let Photos download it.

**Videos and audio.** Try “video of a dog jumping into the pool” or
“podcast where they talked about sleep”. Morse searches local recordings
in selected folders and videos in Apple Photos when enabled. It supports movies
such as MOV, MP4 and M4V and audio such as M4A, MP3, WAV and FLAC that macOS can
decode. Filenames are searchable without a model.

After documents and pictures, EmbeddingGemma 2 indexes a frame every three seconds,
skipping similar frames, and listens to overlapping 30-second windows of recorded
audio, including video soundtracks. Choose **Play at** to start at the strongest
matching frame or the start of the matching audio window in Morse. Brief scenes
can be missed, and speech matches are by meaning. Morse stores no transcript.

Morse shows indexing progress in Settings and in the search window. It checks for
changes at startup and watches selected folders while running. It rescans changed
directories and reuses unchanged embeddings. If monitoring is unavailable, opening
file search triggers a check. **Pause** stops indexing and monitoring and leaves
existing results available. **Resume** checks for changes. Turning off **Search this Mac** also
hides results and stops searches by description. It keeps the model, locations and index.
Opening apps by name still works. Under **More**, you can exclude subfolders or refresh manually.
Expand a group to review its locations. **Clear index…** turns off search and forgets your
selections and indexed data. The download stays on your Mac.
Removing a folder from search leaves its files in place.

## Agents waiting

Claude Code, Codex and T3 Code can tell Morse when a session finishes or needs an answer. Each
tool runs a hook, a command in its settings, which calls a small helper inside Morse
(`Morse.app/Contents/Helpers/morse-notify`).

While anything waits, Morse's dot turns orange: beside him at the top, or in the
bottom pill. When something arrives while nothing waited, he looks at the
dot once and his eyes rest there; something that needs you adds one small hop of his eyes.
Anything else that arrives only joins the list. Asleep, the dot changes quietly and he looks
at it when you're back. Hover over him to see the list: each tool, whether it finished or needs
you, and the project folder's name. Nothing about it shows or moves while you dictate, and there's
no sound, notification or count. Clicking Morse while something waits takes you to the first
session on the list (see **Going back** below).

**Connecting them.** Open **Settings → Coding agents**. It lists Claude Code and Codex if
they're on this Mac (their folder in your home folder, or the command where installers put it)
and shows each one's state:

- **Not connected.** **Connect** adds Morse's hooks.
- **Connected.** **Remove** takes them out again.
- **Needs trust in Codex.** Codex runs a new hook only after you trust it once: type `/hooks` in
  Codex, or open **Settings → Hooks** in the Codex app, and trust Morse's. Morse reads Codex's
  record of that in `~/.codex/config.toml`, so the state turns to Connected on its own.
- **Set up for another copy of Morse**, or **Out of date.** The hooks call a Morse that moved
  (Morse Dev, say, or a copy outside Applications), or an older set of events. **Connect** brings
  them up to date.
- **Changed by you.** Morse's hooks were edited by hand. Connect and Remove ask first.
- **Can't read its settings.** The file isn't valid JSON or isn't in the shape the tool reads.
  Morse leaves it alone until you fix it.

Connect writes the hooks below into `~/.claude/settings.json` (merged into what's there; nothing
else in the file changes) or `~/.codex/hooks.json`, with the path of the Morse you're running.
Before it first changes an existing file, it keeps a copy next to it, such as
`settings.json.morse-backup-20261226-210525`. It never touches the `notify` line in
`~/.codex/config.toml`, which Codex Computer Use relies on. Remove takes out only Morse's hooks,
including the sections it created. Existing empty hook lists stay in place. If you leave the
settings alone between Connect and Remove, an existing JSON object comes back byte for byte.
A Codex `hooks.json` left with no keys is deleted.
**Other tools** copies the helper's command for a tool that isn't listed.

**By hand.** You can also add the hooks yourself. Back up the file first. For Morse Dev, write
`m="/Applications/Morse Dev.app/Contents/Helpers/morse-notify"` in the commands below, with the
quotes. Hooks written exactly like this show as Connected.

**Claude Code** (also Claude sessions in T3 Code): add this to `~/.claude/settings.json`. If
the file already has a `"hooks"` section, add these five events to it.

```json
{
  "hooks": {
    "Stop": [{ "hooks": [{ "type": "command", "timeout": 5,
      "command": "m=/Applications/Morse.app/Contents/Helpers/morse-notify; [ -x \"$m\" ] && \"$m\" --tool claude || true" }] }],
    "Notification": [{ "hooks": [{ "type": "command", "timeout": 5,
      "command": "m=/Applications/Morse.app/Contents/Helpers/morse-notify; [ -x \"$m\" ] && \"$m\" --tool claude || true" }] }],
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "timeout": 5,
      "command": "m=/Applications/Morse.app/Contents/Helpers/morse-notify; [ -x \"$m\" ] && \"$m\" --tool claude || true" }] }],
    "SessionEnd": [{ "hooks": [{ "type": "command", "timeout": 5,
      "command": "m=/Applications/Morse.app/Contents/Helpers/morse-notify; [ -x \"$m\" ] && \"$m\" --tool claude || true" }] }],
    "PostToolUse": [{ "hooks": [{ "type": "command", "timeout": 5,
      "command": "m=/Applications/Morse.app/Contents/Helpers/morse-notify; [ -x \"$m\" ] && \"$m\" --tool claude || true" }] }]
  }
}
```

Stop means the session is done, a permission prompt or a question means it needs you, your
next message takes it off the list, and closing the session takes away a question it was still
asking. PostToolUse runs after each tool the agent uses, so once you approve a prompt and the
tool runs, the session stops needing you (a subagent's tools don't count: one working in the
background mustn't clear a question the main agent is still asking). Claude Code picks up the
change in sessions already running.

**Codex** (the CLI and the app): create `~/.codex/hooks.json`.

```json
{
  "hooks": {
    "Stop": [{ "hooks": [{ "type": "command", "timeout": 5,
      "command": "m=/Applications/Morse.app/Contents/Helpers/morse-notify; [ -x \"$m\" ] && \"$m\" --tool codex || true" }] }],
    "PermissionRequest": [{ "hooks": [{ "type": "command", "timeout": 5,
      "command": "m=/Applications/Morse.app/Contents/Helpers/morse-notify; [ -x \"$m\" ] && \"$m\" --tool codex || true" }] }],
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "timeout": 5,
      "command": "m=/Applications/Morse.app/Contents/Helpers/morse-notify; [ -x \"$m\" ] && \"$m\" --tool codex || true" }] }]
  }
}
```

Codex runs a new or changed hook only after you trust it once: type `/hooks` in Codex, or open
**Settings → Hooks** in the app, and trust these. Leave the `notify` line in
`~/.codex/config.toml` alone; Codex Computer Use relies on it.

**Any other tool** that can run a command when it stops can call the helper and say the state
itself, from the project's folder:

```sh
/Applications/Morse.app/Contents/Helpers/morse-notify --tool cursor --state done
```

`--state` is `done`, `needsYou`, `clear` (working again), `ended` (closed) or `answered`
(what it asked about was answered: "needs you" goes, "done" stays);
`--session <id>` keeps two sessions in the same folder apart. The helper prints nothing,
always succeeds, takes about 5 ms (under 8 ms with a megabyte of tool output after
PostToolUse) and does nothing when Morse isn't running, so a hook never gets in your agent's way. If you delete Morse, the `[ -x … ]` check makes the hooks above do
nothing; remove them when you like.

**Going back.** Clicking Morse while something waits takes you to the first session on his list,
the newest that needs you, else the newest that finished, and takes it off the list. When the
list empties the orange dot goes. It doesn't start the mic: press ⌥Space to answer. (A Debug
build's menu bar popover also lists each session to click.)

- **T3 Code:** opens that exact thread. Codex sessions inside T3 Code don't say which thread
  they're in, so T3 Code just comes forward.
- **Terminal:** comes forward with the window showing the session's folder on top. If that
  session is in a tab behind another, or no window shows the folder, Terminal just comes forward.
- **iTerm2, Ghostty, VS Code, Cursor:** the same way, by the window's folder or a title naming
  it, else the app comes forward. Not yet tried on a Mac that has them.
- **Codex and Claude apps, Warp, Zed:** the app comes forward.

Morse picks the window through Accessibility, which it already has for pasting; no new
permission, and no Automation prompt.

A finished session also leaves the list when you go to it yourself: when its app comes to the
front showing a window with its folder, or you switch to that window inside the app. A session
that needs you stays until you answer it, and a T3 Code thread stays until you click it or send
it a message, since T3 Code's window doesn't say which thread is open.

## Meetings

Morse can take notes on a Zoom, Google Meet or Microsoft Teams call. Nothing joins the call: Morse
records your microphone and what your Mac plays. Tell people you're taking notes. In many places you
need their agreement to record.

In **Settings → Meetings**, choose **Start manually**, **Ask when a call starts** or
**Start automatically**. The Meetings tab uses these same preferences.
To get a prompt, choose **Ask when a call starts**. When a call starts, Morse
asks from the notch or the pill, wherever you have him. Choose **Take notes** to record or **Not now** to leave that call alone. Recording stops when
the call ends or when you choose **Stop**.

**Without asking.** Turn on **Start without asking** and Morse starts once you've joined a call. Morse
shows it's recording. A lobby doesn't count. When Morse can't tell whether
you've joined, it asks as usual. After **Stop** or **Not now**, it won't start again by itself in that call. That takes Accessibility and the meeting app in English.

**Any other app.** For a Slack huddle, a FaceTime call, a webinar or anything else that makes sound,
choose **Take notes now** on the page or **Take Meeting Notes Now** in the menu bar. Morse names the
meeting after the app, calls the other side “Them”, and stops when you choose **Stop** or after 10
quiet minutes.

**While it records.** The red dot and timer are one button. Click either, then choose **Stop**
to finish recording or **Cancel** to return to your note. If you dictate meanwhile, a red dot
stays on the notch or the pill, and Morse leaves what you say to him out of the notes. People on the call
still hear you unless you’re muted. If you share your whole screen, others may see him. Share one
window to keep it private.

**Mark a moment.** Press ⌃⇧B or click the filled bookmark on the pill or notch to mark what someone
just said without leaving the call. Tap again quickly to give the same point more weight.
The summary model weighs that interest alongside the conversation. A mark alone doesn't mean
anyone agreed to something.

**Quick note.** Press ⌃⇧N or click the pencil icon to type, muted or unmuted. Open it within five seconds
of a mark to add to that moment. Otherwise the note marks when you opened it.
Press Return to save and go back to the call, or Shift-Return for a new line. Press ⌃⇧N again
or click the diagonal arrows for a floating notepad that stays open after you save. Drag it by its title.
Esc hides either view and keeps your draft. Morse saves an unfinished note when recording ends.

**Review marks.** After the call, open **Your marks** in the meeting to see marked speech
and your private notes. Choose an excerpt to jump to the transcript. You can mark other lines,
edit a note or remove a mark. If Morse picked the wrong speaker, choose **Add note** or
**Edit note**, then **Previous** or **Next** to move the mark and its note. Choose **Write again with…** to use your changes in a new summary.
In **Meetings → All marks**, search meeting titles and marked speech across calls.
Private notes stay out of search, **Copy**, Markdown and summaries.

The first time, macOS asks to let Morse record your Mac's audio. If you don't allow it, Morse only
hears your side and says so on the meeting. Turn it on in **System Settings → Privacy & Security →
Screen & System Audio Recording**.

After the call Morse writes a transcript, then a summary with decisions and to-dos. On this Mac, the summary
needs Gemma (**Settings → Local models**) or Apple Intelligence. With both, Morse uses Gemma, then Apple
Intelligence if Gemma can't write it. Without a model you still get the transcript.
If nothing anyone said was transcribed, the meeting says so and has no summary.
Morse says when they're ready: choose **Open** to read them, or find them in **Meetings** later.
**Show in Finder** opens the meeting as a Markdown file.

**Who writes the summary.** This Mac does, until you choose another model. Open **Meeting summaries** in
**Meetings** or **Settings → Meetings** to use one from your ChatGPT plan, an API key or a server. Morse
recommends GPT-6.1 Terra from ChatGPT or OpenAI and Claude Sonnet 5.6 from Anthropic. Models from other
providers work too, but we haven't tested them on meetings. This choice is
separate from the one for dictation. It applies to meetings that start after you make it, and Morse sends that
provider what everyone said, their names and the emphasis on marked lines.
If you picked the provider before you could mark moments, automatic summaries still send only the
transcript. Choose **Write again with…** to include emphasis for one meeting, or switch to this Mac
and choose the provider again for future meetings. If you use an online model, tell people that too.

If the model you chose can't write a summary (you're offline, say, or it reached a limit), a model on this Mac
does and the meeting says so. By then the provider may already have some or all of the text. Morse never sends a
meeting to a different provider instead. Removing the key, signing out or changing a server's address puts
summaries back on this Mac, and they stay here until you choose again. If the key or sign-in went away while Morse
was closed, the same happens at the next launch, or before you connect again. Replacing a key keeps your choice: the
new key is used from then on. If you turn summaries off and on again, meetings recorded before that stay on this Mac.

Each meeting says which model wrote its notes. **Write again with…** beside that has another model write them
again. Choosing a provider's model there sends that one meeting's text to it. If it fails, or you cancel, the
notes and title stay as they were. If you've connected ChatGPT, OpenAI or Anthropic and this Mac writes your
summaries, a meeting's page offers to show you how the provider's model writes that one. After a provider's model
has written one again, the page asks whether to use it for future meetings. Say no to either, or choose a model for
summaries, and Morse doesn't ask again. **Try again**, on a meeting without a summary, waits for any call still being written up. Meetings from before Morse kept the model's name don't show one.

**While you're muted.** When Morse detects mute in the call, he leaves out what you say.
Open Quick note on the pill or notch. The waveform lights up automatically when Morse detects mute.
Hover over a dimmed waveform to see what’s needed.
Click it, speak, then click the checkmark or unmute. Your text draft stays available.
If Morse loses sight of the mute control during a voice note, he keeps the note private until
you click the checkmark or he detects an unmute. Check mute in your call before speaking.
Opening Quick note during voice capture takes you straight to the floating notepad.
After transcription the voice note appears beside the mark and under **Your notes**.
Removing the mark leaves the voice note under **Your notes**. The transcript, summary, **Copy**
and Markdown file leave it out.

The menu bar also has a voice note button. If you turn on **Add a note whenever I'm muted**
in **Meetings**, anything you say while Morse detects mute is kept as a note, even if you're
talking to someone in the room. Mute detection needs Accessibility and the meeting app in
English, and works in Zoom, Meet and Teams. If Morse can't detect mute, the waveform stays
disabled and your speech can enter the transcript.

**Names.** Your side is “You”. Morse names the others from the meeting's window, which needs
Accessibility. Seeing who is talking in Meet, Teams and some Zoom views also needs Screen Recording.
When it isn't clear, the transcript says “Them”: when people talk at once, share a room's
device, or the call is minimized or behind another tab. Names need the meeting app in
English. Opening its list of people helps.

**Better transcripts.** If dictation uses TinyASR, which makes more mistakes, **Meetings** offers Parakeet Ultra
(about 630 MB).
Once it's downloaded, Morse writes meetings up with it and dictation keeps its own model. The first write-up
can take a few minutes longer while macOS gets it ready. If dictation uses Parakeet Ultra or Cohere Nano,
meetings use that too.

**Search them from a terminal or an agent.** The app includes a `morse` command that finds what was said in any
saved meeting. It works while Morse is closed, matches words rather than meaning, and can't change anything.

```sh
alias morse=/Applications/Morse.app/Contents/Helpers/morse   # add this to ~/.zshrc
morse search "What did we decide about Stripe pricing?"
morse show ab12cd34 --at 18:42                               # the minutes around a moment
morse search "Stripe pricing" --json                         # for scripts
```

Each result has the meeting’s ID and up to three lines that matched, with their times. Notes and summaries have no time. `morse show`
with the ID alone prints the whole meeting. To let a coding agent search, and read the minutes around a moment,
add it once over MCP:

```sh
claude mcp add --scope user morse -- /Applications/Morse.app/Contents/Helpers/morse mcp
codex mcp add morse -- /Applications/Morse.app/Contents/Helpers/morse mcp
```

Any other agent that runs local MCP servers takes the same program with the argument `mcp`. Once it’s connected,
what the agent reads goes to whoever runs its model ([Privacy](#privacy)).

**Ums.** In English, Morse leaves “um”s out of the transcript, and a few small words said twice (“the, the plan”).
Other repeated words stay as they were said, and so do answers like “uh huh” and “uh uh”.

**Languages.** Parakeet Ultra hears 25 languages in meetings, whichever mode you picked for dictation. Cohere
Nano hears the one you picked beside it. Without either, Morse hears only English.

Morse transcribes everything your Mac plays during the call, music and videos included. Headphones
keep the other side out of your microphone.

## Privacy

Morse transcribes dictation on your Mac. You choose whether to send text to
cleanup. Morse listens during a hold or a hands-free recording. Morse never saves your voice, except
during a meeting you take notes on (below).

After pasting a dictation, Morse looks at that text again for up to half a minute, to offer to save a name you
fix there. He reads only as far as the dictation reached and a few characters more, never in a password field
or a terminal. The text stays in memory, isn't logged and isn't sent anywhere.

Before pasting a dictation, Morse reads up to 64 characters before your cursor, to fit the text to them. He
doesn't do this in a password field or a terminal. They stay in memory, aren't logged and aren't sent anywhere.

**Meetings.** With **Offer to take notes when a call starts** on, Morse checks which apps are using a
microphone or camera, and the address of a browser's front tabs while that browser uses the microphone.
It doesn't listen. With **Start without asking** on, it also reads the call's window to tell when you've
joined. After you choose **Take notes**, or once you've joined with that on, it saves your microphone and
your Mac's audio to this Mac until the transcript is written, then deletes both. While you dictate,
your side is saved as silence. If transcribing fails, the recording stays so
you can try again, or delete the meeting. During the call it reads the names in the meeting's window
and takes pictures of that window alone to see who is talking. Pictures stay in memory and are thrown
away at once. A model on this Mac writes the transcript. One on this Mac writes the summary too, and nothing about
a meeting leaves the Mac, unless you connect an agent (below) or choose a provider's model under **Meeting
summaries** or **Write again with…**. Then Morse sends that provider its instructions and the transcript: what everyone said, with their
names and emphasis on marked lines. It never sends the audio, the pictures, private notes you typed or spoke, other meetings or where files
are kept. Nothing said in a meeting goes into logs. Meetings stay until you delete them. **Clear all Morse
history…** doesn't delete them.

**Meetings and your agents.** The `morse` command reads your meetings on this Mac and sends nothing itself. If you
connect it to an agent, the agent can search every meeting and read a few minutes around a moment: what
people said, with their names, and the summary. **That text goes to the company that runs the agent’s model**,
under your terms with them. The others on the call didn’t choose that, so tell them if it matters. Private typed and spoken notes
are left out. Removing the connection stops it. An agent that can
already run commands or read files as you can read your meetings without being connected.

Morse bundles [Swift package notices](../App/SwiftPackageNotices.txt) as plain text.
You can read them offline. Morse never contacts the sites listed in that file.

Morse keeps one local history. Your dictations, on the Dictation page, stay for 7 days, at most 500 of them.
Open **History options** (•••, beside the page title) to turn off saving and keep only this
session in memory. **Clear all Morse history…** clears it, along with
entries hidden by an app filter. These controls only affect Morse’s own history.

If you used the Assistant in an earlier version, its chats stay in the same file, unseen, until they
expire: 30 days after each chat, or 7 if you had chosen that, and 7 for the steps it took and the
text it typed. What it remembered about you, its saved workflows and its step timings stay beside it
(`about-you.json`, `workflows.json`, `turns.jsonl`, `agent-steps.jsonl` and
`agent-steps.jsonl.old`), and how long its drawings took
stays in Morse's preferences. Morse never reads those or sends any of this anywhere. Clearing history or turning off saving deletes all of it.

**Export Diagnostics…** in the menu bar saves a ZIP with up to 100 recent traces.
It covers dictation and paste, setup and permissions, model loads and downloads. If you used
the Assistant in an earlier version, its older traces can be in there too: which step of a request or
drawing ran, when, how long it took and how it ended, never what you asked or what it drew.
It includes timestamps,
known provider and model names, timings, diagnostic codes, app build and Mac
configuration. Codes can indicate silence, possible clipping, a clipboard fallback,
permission status or the type of app signature. A clipboard fallback can show
that the destination changed, was unknown or lacked paste permission. The
diagnostics exclude destination app names and process IDs. Unknown model IDs
are withheld.
The traces exclude dictated text, prompts, replies, credentials and audio. Morse
doesn't upload the file. Choose a local folder if you don't want your cloud storage
provider to sync it. Review the ZIP before sharing.

With history saving on, the traces stay in a separate file on this Mac until replaced
or cleared. Turning saving off removes the file and keeps new traces in memory only.
Clearing history clears the recorder. Copies you've exported stay where you saved them.

**Coding agents.** Settings → Coding agents edits only `~/.claude/settings.json` and
`~/.codex/hooks.json`, and only reads `~/.codex/config.toml`; its backup copies stay next to
those files. With the [agents waiting](#agents-waiting) hooks added, Claude Code or Codex
runs Morse's helper when a session stops, asks for permission, gets your next message, finishes
running a tool or closes. The tool hands the helper what it knows about that moment, including
its last reply, a tool's input and output, and the path to the session's transcript. The helper keeps only the tool's name, the session's id,
whether it's done or needs you, the session's folder, and which app or T3 Code thread it runs
in. It drops the rest and never opens the transcript. It passes that to Morse through a
connection only your Mac account can reach (a socket in your account's private system folder,
`/var/folders/…/0/Morse/waiting.sock`). Morse keeps the list in memory, never saves it, and
logs only how many sessions are waiting. None of it leaves the Mac. Morse never opens a link or
runs a command that arrives this way: when you click a session, it builds T3 Code's link itself
and hands it only to T3 Code, or brings forward an app from a fixed list. To pick that app's
window, and to notice you've gone to it yourself, it reads the titles and folders of that
app's windows through Accessibility at that moment, and keeps none of them.

**Opening apps.** Each time you open search, Morse reads from the apps on this Mac their names, what each one
says it does (its description, category and the kinds of file it opens), when you last used it and whether
it's running. It does this with or without the search model. With search on, it reads them again when it
gets the model ready: after the download, when you turn search on and when Morse starts. The model compares
your words with the names and descriptions, on this Mac. The last-used date and whether an app is running only
decide which of several matches comes first. All of it stays in memory, and Morse keeps no history of
what you searched for or opened.

**Finding meetings by meaning.** With search on and EmbeddingGemma 2 downloaded, the model reads each finished meeting's
transcript and summary on this Mac. Morse keeps the numbers it makes of them as `meaning.bin` in that meeting's folder,
readable by your account. They aren't words, but someone with the file could work out part of what was said.
They're deleted with the meeting, and for every meeting with **Clear index…**. Turning search off or
deleting the model stops their use and keeps them. Private typed and spoken notes are never read for this.

**File search** has separate storage. When you open setup, Morse checks which
standard folders exist. It also looks for project markers up to two levels inside
common development folders in your home directory, such as Developer, Projects
and Code. It waits for you to confirm the selection before indexing names, document text or media. PhotoKit uses a read/write
permission for library access. Morse only reads photos and videos. Turning off Apple Photos
or revoking access removes library entries when Morse next updates the index.
The index in
`~/Library/Application Support/Morse/File Search` contains selected paths, Photos identifiers, file names,
dates, sizes, searchable words (including screenshot text) and optional text, image,
video frame and sound embeddings with timestamps. The index contains no media copies. Morse makes previews in memory. Other software running as
you may be able to read it. Morse skips hidden items (including `.git` and `.env`),
symbolic links, app bundles, common credential filenames and common dependency,
build and cache folders such as `node_modules`, `Pods`, `vendor`, `build` and
`__pycache__`. These filters use names. Sensitive information can
still appear in documents and screenshots, so choose sources accordingly. Clear this
data in **Settings → Search this Mac → Clear index…**.
Nothing you search for and nothing Morse finds leaves this Mac. No provider can query the index.

For the numbers beside Dictation and on Insights, Morse also keeps a small file of daily counts
(`totals.json`): for each day, how many words, dictations and corrected code names, how long you spoke, and how many
dictations went to each app, by the app's bundle ID (such as `com.apple.mail`). It never holds what you said. It follows the same switch:
clearing history deletes it, and with saving off the numbers last only until Morse quits.
The share cards are drawn on your Mac from those numbers alone: never what you said, app
names or file names. A card goes nowhere until you paste it or save it, or pick a target in
the share menu, which sends the picture and a line with Morse's link only to the target you pick.
Nothing typed into a password field is
kept, and what you said never goes into logs.
When you start dictation in any app, Morse uses Accessibility to read up to 6,000 characters
around the cursor and a limited set of labels in the focused window. It skips secure fields
and takes no screenshots. It extracts temporary spelling hints on your Mac and discards the
window text. It never adds hints to your dictionary automatically or sends the window text
to a provider. A spelling used in your transcript is part of that transcript, including for
history and any cleanup provider you have chosen. In a code editor (including T3 Code) it also reads which file or workspace the front window shows, to find the project.
For up to 45 seconds, Morse can keep a local reference to the last nonprivate
insertion point and up to 4,096 UTF-16 units of dictated text for follow-ups.
After a voice edit it can also keep one pre-edit draft in memory for undo.
During a follow-up or retry, it can compare that range of the same field
with the previous text, including in prose apps. The comparison stays on your Mac.
Morse never monitors typing. Saving a suggested spelling writes it to Dictionary.
What it pastes stays on the clipboard, so ⌘V pastes it again, marked so clipboard managers
like Raycast, Maccy and Paste don't keep it, and never sent to your other devices through
Universal Clipboard. After a private paste Morse restores the previous clipboard
on this Mac only, or clears it if it was marked as a password too. A newer copy wins, even between two private pastes.

The Anthropic API connection uses the key you choose in Morse. On Beta, Development and in standalone Debug builds of Morse Dev,
**Claude Code** uses the installed program’s own sign-in and configured provider.
Morse passes your Mac account name to the local CLI through the `USER` environment
variable so it can find your saved login. Morse leaves that name out of what it asks Claude.
Its sign-in method alone cannot tell you how a request will be charged.

Morse goes online for these purposes:
- **Install Claude Code** contacts downloads.claude.ai for the current version and
  the installer for your Mac’s processor. Morse checks Anthropic’s code signature
  before running its installer. Claude Code handles browser sign-in and keeps the
  login. Leaving prerelease channels doesn’t uninstall Claude Code or sign you out of it.
- Opening Claude Code setup or restoring a verified choice at launch runs Claude Code
  to check sign-in and available models. Morse saves fingerprints of the installation
  and reported account details to compare at launch, alongside the selected model.
  Nothing you said goes with that check.
- **Send to Claude** in dictation history sends the selected text with polishing
  instructions through Claude Code. Morse includes no audio, screenshot, app name
  or other history entries. The request uses the model you chose for Polish with Claude and can
  count toward usage limits. Cancel stops waiting but cannot recall sent text.
  Morse uses a fresh temporary folder and requests no session persistence. It
  rejects unexpected capabilities but cannot verify which plugins ran or what the CLI
  or its provider logs, retains or shares. Check the [Claude Code data
  policies](https://code.claude.com/docs/en/data-usage) and your provider’s settings.
- Downloading models: the speech models (Cohere Nano by itself on first launch, or if
  dictation used a Parakeet that Morse no longer has), OpenWhispr Text Edit 0.8B (on request or
  when replacing Gemma or Qwen3 cleanup), Gemma 4 E2B and EmbeddingGemma 2 (on request), each from a fixed version on
  Hugging Face, checked against hashes built into Morse. After a dropped connection, Morse asks
  for the rest of the file by position. Choosing or downloading TinyASR requests the English
  pack and Silero voice detector from TelegramMessenger/TinyASR on Hugging Face. Audio
  and vocabulary hints stay on your Mac during recognition.
- Cleanup sends text only to the provider you picked. Local cleanup stays on your Mac.
- Meeting summaries send a meeting's transcript, with names, to the provider you picked for them, once the
  call has ended. **Write again with…** sends one meeting's to the provider you name. A very long meeting, or
  any but a short one with a server you set up yourself, goes in several requests: its parts, then the points the
  model drew from them. If one fails, what went before it has already been sent. Deleting a meeting stops the rest and drops the request under way. Morse asks OpenAI not to store what goes through a ChatGPT plan. With OpenRouter,
  the routing rules below apply. Until you pick a provider, summaries stay on your Mac.
- For OpenRouter, Morse fetches public model and endpoint lists without a key, request
  or text when you load models and when preparing to use a model. It reuses public routing
  information for up to a minute. With OpenRouter chosen for cleanup, Morse asks for these lists
  once a dictation has been recording for a second, unless it still has them. That
  happens before it knows whether your words need cleanup, so OpenRouter can see your IP address and
  roughly when you were dictating even if no text follows or you then cancel. Quick taps and dictations
  under a second skip this early request, as do practice and ones where Morse finds a password field or secure input. For a dictation, other cleanup providers are contacted only when there is
  text to clean. Cleanup applies the same routing rules to OpenRouter’s
  global, EU and US addresses under Other, and keeps the chosen address for the transcript.
  If discovery takes more than half a second,
  Cleanup keeps the original transcript and sends no words. OpenRouter forwards each request to an
  inference provider. Morse requests zero data retention, denies data collection,
  restricts routing to endpoints listed without Safety Retention and disables fallback.
  With no eligible route, cleanup leaves the transcript alone. OpenRouter can keep usage metadata. Check
  [its privacy settings](https://openrouter.ai/settings/privacy) for optional logging
  and set both groups to **ZDR only** for account-level enforcement.
- Loading other cloud models sends your credential to the chosen provider, with nothing you said.
  Opening Automatic polishing or Meeting summaries in Settings, or a meeting's notes, can load the
  signed-in ChatGPT account’s model list. While a meeting's page could offer a provider for summaries, it also loads
  the list of an Anthropic or OpenAI key you've saved. Reviewing what to use a provider for loads that provider's list. Morse also contacts OpenAI to sign in to ChatGPT, renew that sign-in
  and sign out.
  The browser returns to a temporary address on this Mac. Credentials stay in Keychain. The local iPhone version signs in separately and never receives the Mac’s credentials. What it sends is in `iPhone/README.md`.
- When you set up iPhone control in the local iPhone version, it downloads Apple’s developer image from GitHub (or jsDelivr) and
  keeps it. Then, and after each restart when you next use it, it asks Apple to sign the image, sending the iPhone’s chip
  identifiers. Nothing you said goes with either.
- A daily update check: one request for the feed on GitHub, carrying Sparkle's User-Agent
  (Morse's and Sparkle's versions) and, like any request, your IP address. No system profile,
  nothing you said, no settings. Beta and Development checks go to `raw.githubusercontent.com` with the same
  request. Builds you make yourself never check.

You can use Morse locally without an account or subscription. Morse has no server of its own:
each of these goes straight from your Mac to that service (ADR 0085).

**Something not working?** [docs/troubleshooting.md](troubleshooting.md) covers permissions,
the microphone, and text that didn't paste.

**Updates.** Morse checks for a new version about once a day and asks before installing it.
What a check sends is in the list above.
