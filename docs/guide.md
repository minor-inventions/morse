# Using Morse

The full guide to what Morse does and how to use it: the key, where text goes, your words,
history, providers, the assistant, doing things on your Mac and privacy. For install and a short overview,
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
close below it and his face slides out on the right, his dot on the left. Click him or pause there to see the
shortcut or chat prompt. He also stays out while a coding agent waits. In full screen he
stays tucked away. Pause on the camera to open it.
**Settings → General → Morse position** has a picture of each choice: Automatic, or the top or the
bottom of every screen.
With **Top**, a screen without a notch gets one too: bring the pointer up close below the middle of the
menu bar and he slides out there. In full screen, pause at the middle of the top edge. Wherever this guide says
the pill, it means whichever one you use. On first launch Morse
downloads its speech model (Parakeet Unified, about 730 MB) and walks you through setup.

If you already dictate with Parakeet Clean, the old default, Morse downloads Parakeet Unified in the
background and changes over when it's ready. Until then Clean keeps working. If the download fails,
you stay on Clean, and Morse tries again on your next two launches at most. To keep Clean after the change, pick it again in **Settings → Dictation → Speech recognition**.

The other Parakeet models run on your Mac's Neural Engine, and macOS compiles one before its first
use: up to two minutes on an M1 Pro. It compiles it again after a macOS update, or after it clears
caches to free space on a nearly full disk, and the pill says "Preparing the speech model" until you
can dictate. Updating Morse usually doesn't repeat this step.

Choose **Take meeting notes** to start notes manually or have Morse ask when a call starts.
The preview button does not record. **Ask Morse** previews two questions before opening
Chat or Assistant settings. You only need to set up one feature.

From **Dictate text**, choose **Set up Mac control** on the permissions page, then
**Try Morse** to open Calculator without granting access. To use your own
commands, choose **Assistant settings** and **Use Mac commands**. Accessibility
lets Morse press controls. Screen Recording lets it see the display for visual tasks.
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

Choose **Open Morse** from the menu bar. The sidebar has six tabs for
Dictation, Assistant, Meetings, Dictionary, Insights and Settings.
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

**Parakeet Unified** hears English. It favors the words in your vocabulary, leaves out “um”s and a few
small words said twice (“the, the plan”), and keeps other repeats. It runs on the graphics chip, so while a game or a video export keeps that chip busy,
your text takes longer to appear. If the chip fails, Morse finishes on the processor, which is slower, and stays there until you
reopen Morse. **Parakeet Clean** also skips repeated words and doesn't use the graphics chip.

**Settings → Dictation → Speech recognition** also offers Cohere Nano, which keeps up better when you talk fast
and mishears fewer code words. It downloads (about 570 MB) only if you pick it, and runs on
this Mac like Parakeet. It listens for English unless you pick one of 13 other languages beside it: Arabic,
Chinese, Dutch, French, German, Greek, Italian, Japanese, Korean, Polish, Portuguese, Spanish or
Vietnamese. Parakeet Ultra has two modes in one download (about 630 MB).
**English** applies English formatting rules for numbers and code. **Multilingual** supports
25 languages including English and keeps digits as transcribed. If you previously picked
Parakeet Multilingual, Morse keeps that selection as Ultra’s Multilingual mode.

**TinyASR** is a smaller English option (about 34 MB). It runs on this Mac and listens for
words from your vocabulary. It made more mistakes than Parakeet Clean in our English tests,
especially on names. Choose TinyASR in **Speech recognition**
or download it first in **Local models**.

## Development updates

For developer previews, look for a release with `-development.` in its name on
the [releases page](https://github.com/minor-inventions/morse-releases/releases).
Install its **Morse.dmg** in Applications, then select **Settings → Updates →
Development**. Stable is the default on a fresh installation. Development
replaces the regular Morse app and shares its settings and history. Switching
channels waits for a higher build number. Previews are published manually.
Share selected examples from **Assistant → Export requests…**. On a work
computer, only include text you're allowed to share.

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
- Parakeet Unified, Cohere Nano, TinyASR or Parakeet Ultra is replaced by Parakeet Clean.

## Switches and shortcuts

**Dictation** and **Assistant** each have a switch beside the title. Turning one off
frees its shortcut for other apps and keeps your shortcut, model and history. Turning
Dictation off hides the idle pill. **Assistant → Open Chat** still works.

Turn on **Assistant** to use Mac commands or choose a model. For a model,
review what Morse will send and click **Use for Assistant**. The switch resumes
Mac commands or a saved model when available. Click the model or gear
at the top right to open **Assistant settings**.

On either page, click the key below the title and press a shortcut, even while the
feature is off. Press Esc to keep the old shortcut. The arrow offers suggestions.
Use ⌃, ⌥ or ⌘ with a key. Assistant uses one shortcut. Hold it for one request. Dictation also accepts
a modifier on its own. In Dictation’s shortcut menu, choose **Hold and tap settings…**
to use the same key for both gestures or a different one for each. When switching
Dictation layouts, Morse leaves a taken key’s field empty. If your saved Assistant
shortcut becomes unavailable, click it to choose a replacement.
**Settings → Shortcuts** has the Dictation and Assistant shortcuts. If either is off, you can turn on Dictation or open Assistant setup from that page.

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
Morse keeps the full dictation. This skips terminals, private fields and Morse’s
own assistant draft.

**Speak punctuation in prose.** If Morse hears “Are you ready? Question mark”
with the question already punctuated, it can drop the redundant cue. Short
questions like “Are you ready question mark?” also become “Are you ready?”
when the speech model puts punctuation after the cue. To split
two short sentences, try “Thank you new paragraph see you tomorrow period”.
Both cues matter. A lone “period” can be an ordinary word. These shortcuts
apply to English prose, outside code, terminals, private fields and the
assistant draft. Ambiguous phrasing can stay literal.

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
corrections skip terminals, private fields and the assistant draft.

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

For a likely rewrite, Morse uses your selected local cleanup model if available,
otherwise Apple Intelligence or an installed Gemma model. This works even with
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
get the literal words. A follow-up edits text only. It doesn't change a calendar.

**Add to what’s there.** Put the cursor anywhere in your text and dictate. Morse adds a space if one is
missing, and in the middle of a sentence starts common English words small: “I went to” and “The store”
become “I went to the store”. If the next words look like a name or a title, the capital stays. A single small word right
after a full stop or colon gets no space, so “self.” and “title” stay together. This needs a text field that tells Morse
where its cursor is, so some editors and web apps leave it out. Terminals do too.

**Permissions.** Dictation setup asks for Microphone to hear you and Accessibility to press ⌘V,
detect a modifier used alone and work with controls you request. Without Accessibility, paste ordinary dictation
yourself. Morse treats a password field or secure input detected in the starting
or current app as private for the rest of the take. If the target changes or
becomes unknown while the take is private, Morse discards the text even if
you switch back.

When Morse opens Accessibility or Screen Recording in System Settings, turn on Morse.
If it’s missing, drag it from the small panel under the window into the list first.
After a drop, the panel shows how to turn on the switch. **Already listed?** takes you
straight to that instruction. If you minimize System Settings or switch Spaces, the panel
hides and returns with Settings. The panel closes when Morse detects access. You can also
close it with ✕. For Screen Recording, choose **Quit & Reopen** if macOS asks. Setup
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
Morse can listen for a limited number of words at once. Your own spellings get
priority, then nearby identifiers, then other project names. When the speech model nearly hears one of those names ("app modal dot
switch", or "app model docs work" said fast), Morse writes the real name
(`AppModel.swift`). If Parakeet Clean, Verbatim or Ultra hears a listed filename like “core tests dot swift”,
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
quit. To start fresh, choose **Clear all Morse history…** in History options. That choice is
available even when a private chat hides your saved chats.

If Morse can’t read the separate daily counts file, Insights uses recent dictations and
keeps new counts in memory until you quit. Morse tries the original file again at the next
launch. Clearing history or turning off saving still deletes it.

**Polish with Claude (Beta, Development and standalone Morse Dev).** With Claude Code selected
for Assistant and Claude.ai reported as the sign-in, hover over a dictation and
click the wand or right-click **Polish with Claude…**. Review the original and
the model, then click **Send to Claude**. Compare the result and click **Copy**
to put it on the clipboard. Closing the sheet leaves the original in history.
This doesn’t change your automatic Cleanup choice or replace text in another app.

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
Hover over the sleeping face to see **Message Morse** or your dictation shortcut.
Move away to collapse the pill. A smile and checkmark briefly confirm insertion.
The bottom pill shows a waveform and elapsed time while you dictate. Click the
square to finish, release a held shortcut or tap again in hands-free mode.
Click **×** while recording or transcribing to discard this take. This prevents
delivery but can’t recall text already sent for cleanup. At the camera notch,
hover during hands-free recording to reveal **Finish**. The light around Morse swells with
your voice. It turns green when a task is done and amber when something went wrong.
For a solid pill or notch without the light, turn on **Reduce transparency** or **Increase contrast** in System Settings →
Accessibility → Display.

### Memory

**Earlier chats.** Ask “What did we plan for Lisbon?” or “What did I ask you last week?” and
Morse searches your saved chats on this Mac, then answers from up to five that match, or up to
ten when you only name a time. The line under the answer says how many it used.

**About you.** When you mention something lasting in chat, such as your name, where you live or how you
like answers, Morse can keep it as one short line and use it in later chats. The chat shows
“Remembered: Lives in Porto” with **Undo**. You can also say “Remember that…” or “Forget where I
live.” Morse doesn’t keep health, money, beliefs and similar topics unless you ask, and doesn’t keep
passwords, card numbers or ID numbers even then. These checks can miss something, so the whole list, up
to 60 lines, is in **Settings → Assistant → Memory**, where you can edit it, add to it, delete lines or
turn it off. With the shortcut, Morse remembers only what you ask it to. Dictations are never used.

**Private chat.** Choose **Private Chat** on the Assistant page, or right-click the message field.
Nothing said there is saved, remembered or available to later chats, and Morse doesn’t use what it
knows about you. Your normal chat comes back when you end it, when you quit Morse, or when you come back
after 12 hours. Your assistant’s provider still receives what you ask.

Memory needs saved history and an assistant that accepts earlier conversation, so it doesn’t work with
Claude Code.

## Providers and cleanup

**Choose models.** Open **Settings → Dictation** for **Speech recognition** and
**Automatic polishing**. Open **Settings → Assistant** to choose an account.
If a model is selected, click **Change model or account…**. The gear on either
feature page opens its settings. The back arrow returns to where you started.

Manage connections in **Settings → Accounts & API keys**. To set several models at
once, choose **Use defaults**, pick a provider and uncheck any changes you
don’t want. You can review the old and new models before you apply them.
Connecting a provider or downloading a model leaves your choices alone.

**Settings → Local models** lists downloads by task. Choose **Download**, then **Use** to switch speech or cleanup models.
A checkmark shows the current model. Pick the mode under **Parakeet Ultra** here or in
**Speech recognition**. Switching modes reuses the same download. Morse uses the mode selected
when it starts transcribing, so switching while you’re still speaking can affect that dictation.
If another model is in use, Morse saves the mode for the next time you use Ultra.

If your connection drops while Parakeet Unified, TinyASR, Cohere Nano, Gemma 4 E2B or EmbeddingGemma 2 downloads, Morse
picks the file up where it stopped. If the connection stays down for about ten seconds, or
goes silent for a minute, the download fails. **Retry**, or **Download** after you quit Morse,
continues from what arrived. That part waits in macOS’s temporary folder. **Cancel** deletes it,
and Morse deletes one left for two days when it next opens or downloads a model.

Open the **•••** menu to delete a download or open its source on Hugging Face in your browser.
Switch away from a model first.
Apple Intelligence is part of macOS and has no download to remove.

**Settings → Assistant → Mac access → Search this Mac** lets you find apps, documents, pictures and recordings.
The optional **EmbeddingGemma 2** download (about 839 MB) adds search by description.
When search is on and the model is installed, Morse indexes apps in the background at launch.
**Search settings… → Manage…** opens Local models at the search download. If indexing fails,
choose **Retry**. Deleting EmbeddingGemma 2 turns off search and retains your index and locations.

You can open apps by name while indexing runs. A search by description waits for
indexing to finish. Morse keeps the index in memory until you quit and releases the
model after a minute of inactivity, so a later search may need to reload the model.

Apple Intelligence handles cleanup where macOS makes it available. Gemma 4 E2B (about 3.6 GB) handles cleanup.
Neither needs Ollama or LM Studio. If cleanup
still uses Qwen3 1.7B from an earlier Morse, Morse downloads Gemma 4 E2B in
the background when it starts, keeps using Qwen3 until E2B opens, then deletes Qwen3. A
failed download tries again at the next two launches; cancel it in Local models and it
won't start by itself again. Either way, Local models can still download it. If cleanup
no longer uses Qwen3, Morse deletes it once.
When Gemma 4 E2B is your cleanup model, Morse opens it in the background as it starts
(about 4 s on an M1 Pro, checking every file against Morse's hashes) and lets it go after
90 s without a dictation; open, it uses about 2.5 GB of memory. Pressing your shortcut
opens it again while you talk, in about 1.4 s, so even a short dictation after a pause
rarely waits for it.
Local cleanup can leave spoken corrections in place. If an edit drops the
replacement or rewrites the sentence, Morse keeps the original dictation.

**Connect providers.** Settings shows saved connections. Choose **Add provider…** for another
account, an API key or a server. Ollama and LM Studio are optional server presets.
Keys stay in Keychain. Open a provider to see which tasks would be affected by
replacing or removing a key. Morse never changes the paying account on its own.
The first launch after the update that removed Fish Audio, Exa, Phonon and the echo
canceller deletes, once, the Fish Audio and Exa keys Morse saved in Keychain and the Phonon
and LocalVQE models it downloaded (under `~/Library/Application Support/FluidAudio/Models`).
It touches nothing else; if a removal fails, it tries again at the next two launches.
An assistant set to Codex, which used OpenAI, moves at that launch to the ChatGPT plan you
signed in to in Morse, with the recommended model. One set to Claude Code or Antigravity
stays off, as does Codex without a ChatGPT plan or with Assistant turned off, and
**Settings → Assistant** lets you choose what to use next.

With Assistant on and at least two assistants configured, click the Morse menu bar
icon and use **Assistant** below recent dictations to switch. The row is disabled
while Morse listens or processes a recording. Morse asks before changing accounts or
sharing more context.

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

**Assistant starts off.** In **Settings → Assistant**, choose **Use Mac commands**
to open apps, search folders you’ve allowed, press named controls and navigate browser tabs. No assistant
account or model is needed. Pause with the switch on the Assistant page and use it
again to resume. **Turn off Assistant** also pauses it and keeps your choice.

**Choose an assistant model (optional).** For other tasks, pick
your ChatGPT plan or an OpenAI, Anthropic or OpenRouter API key (shared with cleanup).
[Do it](#do-it) plans with it. A server on your Mac or the downloaded model can't plan.
Dictation cleanup keeps its own settings.

**Claude Code (Beta, Development or standalone Debug builds of Morse Dev).** The installed app
offers this connection while Beta or Development is selected in **Settings → Updates**. Joining Beta
doesn’t run Claude Code. Switching to Stable stops any Claude Code request, removes
the connection and leaves Assistant off if it was using Claude Code. This applies
even while you’re still on the same build. Other providers keep their settings.

Open **Settings → Assistant**, click **Change model or account…** if needed, then **Use Claude…**. If Claude Code is missing, choose
**Install Claude Code** to install Anthropic’s command-line app for your Mac account.
Morse checks for a saved sign-in and available models. If needed, choose **Sign in
with Claude** and finish in your browser, or choose **Use Anthropic Console** for API
billing. Check the sign-in method shown before continuing. Claude Code may use a key
even when you have a Claude subscription.

Review the model, click **Continue**, check what Claude Code receives and click
**Use for Assistant**. In **Assistant → Open Chat**, send a self-contained request.
On restart, Morse can resume a verified Claude.ai choice after checking the same
installation, account, organization and model. If these change or can't be verified,
Assistant stays off. Choose Claude again to review the connection. Other sign-in
methods need review each time Morse starts.

Use Settings to switch away. Claude Code is excluded from quick
switching, automatic Cleanup and the decision model. The separate Anthropic API choice keeps its key.

**OpenRouter.** Save the key once under **Accounts & API keys**. Under Automatic polishing or Assistant, choose
**Search models…**, then **Load models**. Search the list and review your choice.
Cleanup needs text. Assistant needs a model that can also read pictures and stream
replies. The decision model has its own list and stays off until you choose it.
Changing one choice leaves the others alone. OpenRouter may charge for requests.

**Thinking effort.** For supported Assistant models, choose an effort when reviewing the
model or change it under the selected model in **Settings → Assistant**. Higher effort can
take longer and use more credits. Morse remembers the choice separately for each model
and connection, including each ChatGPT account. A change takes effect on your next request.
It leaves dictation cleanup and the decision model alone.

Morse recommends **GPT-6.1 Terra** for the Assistant when your ChatGPT plan or OpenAI
API account offers it. For Terra, **Default** sets thinking effort to **Low** on both
connections. Choose **None** to turn reasoning off.

For other models, **Default** uses **None** for the built-in OpenAI API models and low
effort for the built-in Claude models. Other ChatGPT models and OpenRouter use the
provider’s default. If Morse doesn’t recognize a model’s effort levels, it leaves the
control out and sends no effort override.

**Use your ChatGPT plan without an API key.** Open **Settings → Dictation → Automatic polishing**, click
**Continue with ChatGPT** and approve plan access in your browser. Choose one of
your account’s models. To use the plan for the assistant too, choose
**Settings → Accounts & API keys → Use defaults → ChatGPT**. Speech recognition stays as it is.

Morse keeps a separate sign-in. Cleanup sends one transcript at a time with
storage off, outside your ChatGPT and Codex conversations. It uses the selected
plan or credits and never falls back to a paid API key. If Morse pauses at a
limit, Settings says **Usage limit reached**: check **Manage usage** and choose
**Resume** once you have usage available.
You can add another workspace with **Add provider…**. Signing out clears that
account’s tokens from Morse and leaves the ChatGPT app and Codex signed in. An account
whose sign-in is gone from your Keychain drops off the list, and a task that used it asks
you to choose a model; continue with ChatGPT again or pick another account.

## Do it

Try “Open Calculator” or “Search my files for receipts” by voice or in chat.
Opening an app and searching chosen folders work without Accessibility or
Screen Recording. “Click Reply” needs Accessibility. Voice needs Microphone and
a ready speech model. These commands also work when you have an assistant model
selected. If Morse can’t identify the target, give its full name in a new command.

With Safari, Google Chrome, Firefox, Microsoft Edge or Brave in front, say
“Next tab”, “Previous tab” or “Open the find bar”. You can also say or type
“Select the next browser tab” or “Select the previous browser tab”.
Morse uses Accessibility to check the browser and its focus before sending
⌃Tab, ⌃⇧Tab or ⌘F.
In Google Chrome, “First tab” or “Select the first browser tab” sends ⌘1.
Other browsers may bind that key differently, so Morse asks for Chrome before using it.
If a new Chrome window hasn’t exposed its focused control yet, Morse asks Chrome
to make it available through Accessibility and briefly rechecks the same window.
These requests need no screenshot or assistant model. If focus changes or Morse
can’t verify it, bring the browser to the front and try again. The Find command
leaves the search text to you. In Chrome and Safari, Morse also checks whether
the requested tab became selected or the Find field gained focus. It compares
Accessibility controls locally without reading tab titles or search text. If it
can’t confirm the result, it reports the keys it pressed and never repeats them.

**With a model.** By default, hold **⌃⇧Space**, say what you want done, and let go. If Morse captures less than
a quarter second of audio, it reminds you to hold the shortcut and skips transcription. "Open
gmail" opens Gmail in your browser; "reply on my way to this message" clicks and types, and leaves
the reply open for you. Even “and send it” starts with an editable draft.
In Background mode, when Morse can verify the whole message in Mail or Messages,
it shows the account, recipients, subject if applicable, attachments and text in chat.
Click **Send**, type “send it” in reply or hold the assistant shortcut and say
“send it” while that question is open. Morse listens only during your hold.
“yes” alone leaves the question open. **Keep Draft**, Esc, or one minute without
approval leaves the draft unsent. If you change it, Morse checks again and leaves
sending to you. A correction cancels the pending approval. Any new send needs
a fresh review.

Send it yourself in Drive mode, Gmail in a browser, or whenever Morse can’t
verify a field, the destination or the Send button. This includes attachments
and hidden recipients that the app doesn’t fully expose. If the app acknowledges
only a button press, check whether the message went through. Morse won’t try again.
The pill shows what Morse heard, then each step and the reply. Click the reply to
open it in chat. Morse answers with text and visuals. Releasing the shortcut stops
the microphone. Morse drops requests longer than 30 seconds to avoid acting on a
partial instruction.

With Parakeet, Morse listens harder for the names of the apps on your Mac and for your own words from
**Dictionary**, so “open Anki” is less likely to come out as “open ANCI”. Your own words are spelled
your way here too. It leaves out Apple's apps, whose names are everyday words it already hears. The
list is made when you press the shortcut or open the chat. If a name is still misheard, such as “open cloud” for
Claude, your assistant's model works out which app you meant, so it gets the app names too (see Privacy).

**Closed menus.** Say “Click Zoom In from the View menu” or “Click Export as PDF
in the File menu.” Morse uses Accessibility to press the English menu item in
the front app without opening the menu or asking the planner. View also supports
Zoom Out, Actual Size, Show Sidebar and Hide Sidebar. Export as PDF needs an
item ending in an ellipsis. You choose where to save. If Morse can’t verify the
item, check the app before asking again.

**Your calendar.** Ask "what's on tomorrow?" or "when am I free Thursday?" and Morse reads
the calendars on your Mac (iCloud, and any Google or Exchange account added in System
Settings) and answers in one go, without opening Calendar on screen. The first time a request
needs your calendar, the pill says why and macOS asks once. If you say no, turn it on later
in System Settings → Privacy & Security → Calendars.

Say "put the design review on Thursday at 3" and Morse adds it to your default calendar, an
hour long unless you say otherwise, with nobody invited, and says what it added. Say "undo
that" within 15 minutes and Morse takes it back without asking the model. Morse can also move
an event ("move my standup to Friday at 11"); in a repeating event, only that day's moves.
Moving one that other people are invited to, or taking the move back, tells them, so it waits
on a 3-second countdown, which Esc stops. If the event or guest list changes
while Morse is preparing a move, it leaves the event alone. Ask again to use the new details.
To delete an event or invite people, Morse opens the event in Calendar for you.

**Your Gmail.** If you read mail in Gmail in your browser, say "find the emails from Dana this
week" and Morse opens that search in Gmail, in a new tab of your default browser, then reads the
results off the screen. "Email ari@example.com that Friday works" opens a new Gmail draft with
the address, subject and text filled in. Morse never sends it: you read it and press Send. When
you name someone without an address, Morse leaves To empty, types the name into it and picks
Gmail's suggestion. Morse says the draft is ready only once it sees it on screen; if Gmail asks
you to sign in, Morse tells you. Morse uses the first Gmail account your browser is signed in
to and has no Google sign-in of its own; for another of your accounts, it works in that account
on screen. Morse tells which mail you use by whether the Mail app is running: while
it is, Morse takes Mail as your mail app and uses Gmail only when you say "Gmail"; while it
isn't, every email request goes to Gmail.

**The sound.** Say "turn the volume down a bit", "volume to thirty" or "mute the sound" and Morse sets
your Mac's own sound output, whatever app is in front. An output with no volume of its own, as on
many HDMI screens, you set on the device.

**Asking how.** Ask how to do something ("how do I share this?", "where's the export
button?") and Morse shows you instead of doing it: it circles, points at, highlights or draws
an arrow to what to use on screen, one mark at a time, and answers in a sentence or two in the
pill and the chat. It clicks, types and presses nothing. Before marking a control identified
through Accessibility, Morse checks again and skips it if it detects that the control moved,
closed, changed its name or is covered, or you switched apps. A spot picked from the picture
has no control to recheck. The mark follows its window and goes
when you switch apps, a password comes up, the window changes size, or 3 seconds after the
answer leaves the pill; Esc or a new request clears it at once.

Morse points with a little hand or a fine laser. In a crowded row of buttons, his dot
can turn into a tiny pointer. Your mouse stays put. A highlight can show a small
control’s label in larger type. The drawings let your
clicks through. When Morse points to nearby controls in sequence, his eyes lead the
move. With Reduce Motion, the marks fade in.

**Seeing where Morse works.** A thin silver line and a soft pixel glow follow the window
Morse is using. Other windows keep their brightness and can cover the glow. Look for
a small black cursor with two white eyes. The tip shows where Morse is working. Its eyes
lead a move, look down while typing and look up while waiting. A click gets a brief ring.
When the task finishes, the eyes blink and the cursor fades.

Drive moves your pointer. Background leaves it alone and adds a tab above the window
that says “Morse is working here · esc esc to stop”. Morse keeps the cursor away from
password fields. Increase Contrast or Reduce Transparency removes the glow. With Reduce
Motion the cursor fades between positions.

If the window is hidden while Morse works in it, behind another window, off screen or on
another Space, a small live picture of it opens in the bottom-right corner, with Morse’s
cursor on it and “esc esc to stop”. It closes when the window is back in sight or the task
ends. Drive mode doesn’t use it.

**Typing instead.** With Assistant on, choose **Assistant → Open Chat** in Morse
or click the pill. Both open the same floating chat without using the microphone. To ask
about a particular window, bring it forward and click the pill or hold the Assistant
shortcut. Morse doesn’t read its own windows. Above the
message field you’ll see your recent requests, the steps Morse took (click to expand them)
and its replies. A request sent from the card
keeps the card in view until you click away or another app takes focus. A dot, dash and dot pulse while Morse
thinks, then hold still beside the current action. If the model takes more than three
seconds to start responding, you’ll see “Waiting for a response…”.
In Background mode, click the step count to see earlier actions above it. Click again
to fold them. When Morse replies, the steps fold into a gray activity line below the reply.
Actions allowed through a countdown stay visible there. The countdown records an attempt,
so check the reply for the outcome. “Waiting for your reply” means Morse needs an answer.
Stopped tasks stay gray and failures are amber. With history on, new stopped and failed tasks
keep that status in local history.

**Stopping from chat.** Click the square beside the message field to stop a reply.
Once Morse starts taking steps, **Stop** moves to the activity line above the field.
For a drawing, click **Stop** or **Stop edit** in the drawing turn. The previous drawing
stays available if you stop an edit. “Stopping…” means Morse is still finishing cancellation.
Stopping keeps your unsent draft and does not undo actions already taken in other apps.
A task also stops if you dictate with the card closed, speak a new request, or send one from the
card for Morse to make something, such as “Draw a gear”. It stays in the chat as stopped, with its
steps. Anything else you send from the card, such as “Open Notes”, corrects the task, which keeps
going. Dictating into the open card only fills in the message until you send it.

**When a question gets no answer.** If Morse can’t answer, or won’t because a password field is
in front, your question stays in the card with the reason until you send something else or close
the card. If the card is closed, the pill shows the reason for three seconds. Click it in that
time to open the chat with your question. The same goes for a drawing that fails, and when Morse
asks which part of a drawing you mean. Morse doesn’t save these in history or send them with
later requests.

**Recovering in chat.** After stopping a partial text reply with the square, click
**Continue** to send the question and partial answer to the same assistant for more text.
This is available for replies without actions or corrections. It cannot run commands.
If a drawing edit fails, **Retry edit** uses the same drawing. **Edit request** puts
the instructions in the field. Cancel or submit the revision to restore your previous draft.
These controls apply to the latest request for up to ten minutes, within the same session
and model selection.

If a task stops or fails after Morse tries to send in Apple Mail, **Check Sent**
opens Mail for you to verify delivery. Morse uses Accessibility to look for a unique
All Sent or Sent mailbox in the English sidebar. If it cannot identify one, select the
mailbox yourself. Morse does not read the messages, infer delivery or resend anything.
**Check Sent** stays for up to ten minutes, even if you switch models, until something newer is
saved in the chat.

**Reading chat replies.** Morse can show numbered plans, code examples and tables.
Click a numeric column heading to compare values with bars when the values share a unit.
Code and example output come from the model. Displaying a code block never runs it.
Morse asks before opening a web link in a formatted answer.

**Pause a task.** In Background mode, type **pause** in the running task’s
message field during a saved workflow or once Morse has started planning.
An action already underway can finish. Morse drops any pending approval,
closes the window preview and waits. Type **what’s left?** or **status**.
Morse answers from memory without a model call, screen read or input.

- For a workflow, Morse lists the destinations macOS confirmed opening and
  those still unconfirmed. This doesn’t verify that a page loaded. The search
  query stays out of the summary. **Resume** continues with the next destination
  after a fresh privacy check.
- For an open-ended task, Morse reports the last step it could verify, if any.
  The remaining steps are unknown. **Resume** takes a fresh look and replans.

Other requests stay in the field while paused. Type **stop** to discard the task.
When replanning after a pause, Morse checks the app, process, window number,
title, bounds and visible editable controls. A changed field, a changed or
unidentifiable window or an uncertain input ends the task. This check can’t
distinguish two pages with the same title in the same window. Morse asks before
repeating a kind of action it already took, even if the next click or edit
might be different. A new send needs a new review. Pause works only in the
current session. Quitting loses the paused task. Normal chat history still applies.

**Reply while Morse works.** In Background mode the message field stays open. While
the card is open, Morse asks apps it opens along the way to stay in the background.
A direct command like “Open Gmail” still brings the app forward. Click the working pill to open the card. If you click away,
Morse keeps working in the pill. Click it to reopen the card. During a countdown
the pill shows the action button and **×**. Press Esc or click **×** to stop
the pending action if the card is closed. With the card open, type or dictate a
correction like “Use the 2 pm one” and press Return. For a direct Mac command,
Morse stops and keeps your typed correction in the field. Press Return again
to send it as a new request. For a planned task, Morse finishes the action already
under way, skips the rest of that plan and looks again with your correction. Sending a
reply during a countdown cancels the pending action. A replacement action gets the
usual safety checks. Sending a message always requires fresh approval. Esc twice still stops the task, or once during a
countdown. If the task has already ended, Morse keeps your draft and tells you. Send
again to start a new request. If you erase the reply, leftover spaces or line breaks
won’t tie your next message to that task. In Drive mode, using the mouse or keyboard still stops
the task. What you send next starts a new request.

When a typing step ends in “…” and the pointer becomes a hand, click to read the full
text. Click again to fold it. This works during a Background task and after a task in
either mode. In Drive, clicking while Morse works still stops the task. Older steps
saved with only a preview can't expand.
Type a request and press Return or click the arrow to send. Shift-Return starts a new line.
The field grows to five lines, then scrolls. To dictate, click the waveform or use ⌥Space.
The draft stays visible above the waveform. Click the square to finish and
append the transcript, or **×** to discard the take and keep your draft. Dictation
keeps the line breaks and indentation you typed. If another
task is running, this button leaves it running. Review the text before sending it.
Click elsewhere to close the card, or use Esc while idle.
Right-click it to clear the chat. In the pill a
failure is one short line; the chat has the whole of it. Morse can ask you to choose
when the context leaves two plausible answers, such as which Priya to email or
whether a total includes a discount. The card shows suggested answers as buttons
under the question. Click one within 10 minutes, or type or say your answer. If you sent a request
from the card in Drive, the message field comes back when Morse asks a question, even
when there are no buttons.
Morse checks whether a new request within 10 minutes continues the previous
task. A new subject can start a separate conversation. For example, after a
drawing, “Review my computer screen” starts a look. You don’t have to
mention the screen: ask “What did Priya say in Slack?” and, when the model says it can’t
answer without seeing your Mac, Morse looks. If the answer isn’t on screen, it goes and finds it:
it can open, scroll and search as in a task, but it refuses to send, save, delete, move or switch
anything, or to type over what you wrote. A step it can’t be sure about, such as a checkbox, a link about an order or a
click on a spot with no name, waits on the countdown below. If you ask Morse not to look, or a question
typed in the chat could mean something else, Morse shows **Look at my screen** instead
and looks only if you click it. The same goes for tasks: say it your way, such as “close Slack”, “no, I meant the
app” or just “yes” after a question, and the model decides whether you want something done. Morse then
starts the task from your own words. If your message is long or has line breaks, like a pasted email, it
shows **Do it on my Mac** first. “Make the
labels bigger” can edit the drawing. To create something in another app,
name the app and say what to do there. With Claude Code selected, the card shows
choices as text. Include the full request again when answering a question after a task ends. See Privacy for what goes
with it. Change the key in **Settings → Shortcuts**.

**Draw a diagram.** Try “Draw three servers behind a load balancer” or
“Can you draw that?” after a discussion. In chat, the explanation appears above the drawing.
When the model provides it early, you can read it while Morse draws.

You don’t have to ask for a picture. In chat, your assistant’s model picks the format: words, a table
for comparisons, or a drawing under its words when seeing it helps, such as numbers over time, how parts
connect or how something works. The words come first. A chart usually follows in a few seconds and an
illustration can take half a minute. Your next message cancels a drawing that isn’t finished, and if it
fails you keep the words. Say “no diagrams” to get words only. After such an answer, “make it shorter”
changes the words; “make the diagram simpler” changes the drawing. Spoken shortcut requests and
Claude Code don’t add drawings by themselves.

Try “How does a wing create lift? Can you draw it?” When words in the answer
match parts of the latest inline drawing, Morse can highlight them in order.
Ask “Why does the wing curve?” and Morse can briefly highlight the wing as it
answers. Follow up with “Why does it do that?” to keep talking about the same part.
Reduce Motion skips the automatic highlights. These highlights stay out of exports.
Click it for a larger view. A single spoken shortcut request opens that view directly.
Drag its title or use the arrow to float it beside your work. The speech bubble opens chat
alongside it. The back arrow returns to the conversation if you came from chat.
The most recent drawing stays inline as you send follow-ups, until it scrolls out of
the conversation or a newer drawing takes its place. Earlier drawings stay available by title. In chat, use the copy and download buttons
below the drawing to copy a frame or save a PNG to the Desktop. In the larger view,
use **•••**. The image includes the title, diagram and explanation. Existing files
keep their names and the new file gets a number.

For moving drawings, pause or switch between normal and half speed below the drawing.
After an edit, click the version count to compare earlier versions at the same playback
time. Copy and save use the version in view. Follow-up requests use the latest version.
Morse shows up to seven previous saved revisions from this drawing’s history. Local
part changes stay in memory for the active drawing. If an edit fails, you can still
use the last successful drawing.

For the latest diagram, try “What if B goes down?” within ten minutes. Later, or after
talking about something else, name it: “Make the diagram simpler”. Edits depend
on keeping the same model and credentials in this run of Morse. Claude Code needs
a complete new description. Check the
model’s labels and calculations before relying on them. Explicit requests to draw
in Keynote, Numbers or Pages can use computer control instead.

**Explore an answer.** Try “Draw how an airplane flies”, “Plot 4, 0, −2 and 4 kg”
or “Illustrate a sailboat at night”. Morse can show native line and bar charts,
vector illustrations, short text comparisons, proportional calculators, rhythm
practice, star trails and a labeled airplane. Expand the picture for controls
when available. Changing a control updates the drawing locally. Save from that
window to capture its current setting. Reopening starts from the original value.
The airplane is an illustration of the trend below stall at constant speed,
not a flight simulator. Try “Show me how a jet engine works”, “Animate a
pendulum” or “Draw a jazz poster with a saxophone”. With the drawing open,
use the pendulum’s length slider to see longer swings take more time, or
use the playback speed menu or say “Pause animation” or “Resume animation”.
For the turbofan, “Next stage” and “Previous stage” move the highlight.
Creative drawings use shapes, gradients and text. Some requests
can still produce a different format or an incomplete illustration.

**Custom 3D scenes.** Try “Draw a 3D jet engine cutaway with spinning fans and
a thrust slider” or “Make a 3D DNA helix with a twist slider”. Ask for short
part labels to help identify moving parts, or ask to orbit a miniature city.
As a new scene streams, Morse can show up to two stills marked **Draft**.
These temporary images stay out of history. The model may skip a draft, and
the finished drawing may come from a different composition. Playback, labels
and export appear once a complete scene passes validation.
Morse learns how quickly each provider and model draws. After four attempts
it can request an earlier still or skip drafts for fast or unreliable models.
It periodically checks again. This never changes your chosen model or the
checks on the finished scene. With history enabled, Morse keeps timing, validation and
comparison outcomes locally for up to 12 attempts per model and 12 provider/model
pairs. Clearing history or turning it off clears these profiles. With history
off, new timing data stays in memory only.
Morse samples several poses to frame the scene and holds that zoom during playback.
For a product view, try “Draw two meshing 3D spur gears with 24 and 36 teeth
in brass and steel. Add a slow camera sweep and let me vary the speed.”
The model can use a matched gear pair and a six-second camera arc. Ask for
a fixed camera when you need to compare positions closely.
For a custom
version of a standard assembly, say “custom 3D” or “Three.js”. Expand the
drawing for playback, up to three model-designed sliders and GIF export. Save the GIF
before quitting if you want to keep the motion. Reopening saved history after
a restart shows a still. Generated scenes are illustrative and can get the
physics wrong. When generation fails, Morse can fall back to a standard drawing.
A failed edit leaves the previous drawing intact.

In the expanded 3D viewer, drag to orbit, scroll or pinch to zoom and
double-click to reset the view. Drag the time slider to pause at a specific
moment. Press Play to continue. If the drawing has labeled stages, click a
part or its label for an explanation. The Parts menu also lets you select a
stage, separate the groups with Explode, reassemble them or show all parts.
Use Isolate or Hide on the selected group. Reset restores the camera and
shows everything while keeping the slider values and playback position.
Part boundaries depend on how the model grouped the geometry. In the floating
viewer choose the slider name to switch between available controls.

While the drawing is still the latest reply, try “Make the casing transparent”,
“Explode the engine” or “Show me what happens when the turbine fails”.
Morse shows the scene title as soon as it reads a valid heading. The animation
appears after local checks. For edits the same model can send just the changed
pieces of the scene. Morse checks that each piece matches exactly once and
tests the complete animation before replacing the drawing. Morse checks
for visible motion, a visible slider response and matching labels for the
walkthrough. It keeps the slider name and units unless it recognizes a
request to change them, such as “Change the slider to RPM”. It can try
one repair. These checks cannot verify the underlying physics or guarantee
that the slider has the intended effect. Larger changes can still require
a full rewrite. Details can change between versions.
In chat or in the viewer, “Set thrust to 80%” (use the primary slider's name), “Pause it”,
“Resume it” and “Reset playback” work locally. For a scene with stage descriptions,
try “Slow it down and explain each stage”. Morse highlights matching labels and
shows each caption in order. Use “Next stage” or
“Previous stage” to step through the captions yourself. “End walkthrough”
clears the highlight.

Try “Teach me how a jet engine works” to request a new visual lesson.
Morse asks your selected assistant for a 3D drawing with ordered explanations.
If the drawing has no usable stages, you may get a regular drawing instead.
On an existing labeled 3D scene, crank, gear train, engine or assembly,
say “Teach me how this works” or use the walkthrough button. Each step
uses the drawing’s existing notes. Select a part before clicking **Walk me through it**
to start there. Each written step waits for **Next** or **Back**. The play and
pause buttons control the animation separately. In custom 3D scenes, the camera moves toward the current
part while other labeled parts dim.
Reduce Motion keeps the camera still.

Ask a question, drag the view or say “Pause the lesson” to interrupt.
Follow-up questions can go to your selected assistant with the current
drawing and selection as described below. Say “Resume the lesson” to
replay the interrupted step, “Next step” to skip ahead, or “Previous step”
to go back. Hidden parts are skipped. Returning to chat keeps your place
on the same drawing. “End the lesson”, closing the drawing or replacing
it clears your place.

On a generated 3D drawing with labeled parts, try “Zoom into the compressor”,
“Slow that down”, “Isolate it” and “Show all parts”. These controls run locally.
Zoom follows the selected part as it moves. Showing all parts resets the camera
and visibility while keeping your speed and sliders. If several labels match,
use the full name.

On the current drawing, try “Make the fan transparent”, “Make it purple”,
“Remove the casing”, “Slow down just the rotor”, “Undo last edit” or
“Reset part edits”. Morse can edit named parts of generated 3D scenes,
illustrations, canvas layers, gears and crank mechanisms locally. Removing
a part hides it. Undo remembers up to 16 edits. Independent motion can be
paused, resumed, halved or doubled. Meshed gears and the piston linkage
change speed together so they stay connected. Failure demonstrations
require a simulation that models the named failure.

These changes belong to the open drawing. Export a PNG or GIF to keep
them before closing, replacing or regenerating the drawing.

Use **+** and **−** in the expanded viewer to zoom. Click the percentage to reset.
In a zoomed diagram, scroll to see other areas.

**Ask Morse** opens a written conversation beside the drawing, or below it in a
floating window. It sends drawing questions to the same assistant model without
operating other apps. Use the speech bubble in the expanded viewer for regular chat
and editing. **Resume walkthrough** returns you to the step you left.

Ask “Tell me about server B” or “What does that arrow mean?” in the viewer, in chat or by voice.
Morse can answer without changing the drawing, and the answer stays in the chat. The drawing is
part of the conversation: you can talk about something else, then ask “What was the busiest
server again?” or “Go back to the first drawing, how many servers did it have?” A conversation
lasts until you clear the chat or leave it for 12 hours. After a relaunch Morse can still answer
from the drawing’s saved labels and values, but editing needs a new drawing.
“It” means the drawing for ten minutes after you last talked about it. Try “Why is that one important?”,
“Highlight it” and “What did we just change?” For questions and edits, Morse can
send the last four drawing exchanges, the last named subject and the selected
part to the same model. Name the part again if more than one could fit.
For a simple amber highlight, Morse can match a node label, a named canvas layer,
a chart position or a part of a built-in drawing directly on your Mac. Try
“Highlight the piston”, “Highlight the smaller gear” or “Highlight the second bar”.
In an expanded illustration with named objects, click one to select it, then ask
“What is this?” or say “Highlight it”. Click the background to clear the selection.
You can also say “Highlight the smaller gear on the left”. In custom 3D scenes,
selection uses the parts the model labeled. Drawings without part names have
less context for questions. The model can receive object names, initial positions
and colors derived from the drawing, without a desktop screenshot.
If values tie, name the position. Other edits can still use the model and may
change the appearance of the drawing.
Questions about a drawing and their answers are saved in chat history like any other exchange.
Starting a new drawing, switching providers or models, clearing history or
relaunching resets the selected part and what “it” refers to.

Select a part or name it in a question like “Why does the compressor spin?”
For the latest live drawing, Morse can send the question, title, summary, labels, values,
connections, part notes and selection, including a simulation readout when present, to the same model for a short explanation. This sends no screen
image or program. If the model cannot use that context or the drawing is from
a previous session, Morse uses the existing caption. Explanations describe the
mechanism from the notes and can miss differences in the animation.

**Try a simulation.** Ask “Build an interactive simulation of a jet engine.
Use airflow and fuel to control thrust. Include compressor failure.” Open the
drawing to drag its sliders, or use their names in chat or by voice. Try
“Double the airflow”, “Set fuel to 90%”, “What if the compressor fails?”,
“Compare that with normal operation” and “Restore normal operation”.

For these drawings the model supplies a rule relating up to three inputs to
one output. Morse computes the result on your Mac and shows it beside the
initial result. Normal means the starting settings. Percentages are relative
to this illustration's scale. They are not measured values or predictions.
Morse checks that each input changes the result and that changing the result
affects the picture. It cannot verify the science or economics behind the rule.
An optional failure stops the illustration and sets output to zero. Repair
keeps your inputs, while Normal restores their defaults. The listed control
commands work locally. Other requests can ask the selected model for an edit.
Like other generated 3D drawings, reopening a saved conversation after a
restart shows a still image.

**Explore moving parts.** Try “Animate a 12-tooth gear driving a 36-tooth
gear” or “Draw a slider crank”. Moving the angle slider pauses the linkage
so you can examine a position. Resume to watch it turn. These are teaching
models with simplified geometry.

For “Show a 3D exploded view of a turbine and compressor on a shaft”, expand
the inline diagram. Drag to rotate, click a part to identify it and move the
slider to separate the parts. With the panel open try “Next part”, “Slow it
down”, “Separate the parts” or “Reassemble it”. The standard assembly viewer supports parts
on a common shaft. The inline drawing and fallback use a flat schematic.
The expanded view’s image menu can save a six-second silent GIF of a moving
scene. PNG includes the title and explanation. GIF contains the drawing alone.

**Computer tasks.** After transcription or Send, Morse can look at the display and the
numbered controls of the app in front or the one it just opened.
For “mark call the dentist as done”, Morse can press one visible unchecked
checkbox with that exact label without asking the planner for a step. It
rechecks the control and keeps the usual safety checks. If the label is
ambiguous or the state is unclear, the shortcut stays out of the way.

For tasks that need planning it asks the planner, which writes one command
per line: open an app or a web address, click, type, press a key or a numbered control,
scroll, wait, say something, point at something, ask you something, done. Each line runs as soon as it's written; a web address opens
in a new tab, not over the page you have in front. A line Morse can't read is skipped, never
guessed at; when it was meant as a step (a command with something wrong, or `#39` with its
command left out), the clicks, typing and keys after it wait for the next look. After a step
that changes the screen, Morse waits for the screen to settle (at most 1.5 s) before the
next look. When the step started loading a page, Morse also waits for the page to finish
(at most 10 s) before it looks, so the planner gets the loaded page instead of spending a turn
on `wait`. It knows a page is loading when the page says it hasn't finished loading or is busy, the
browser window has briefly lost its page between a new page's answer and its content, or the
window title starts with "Loading". Chrome says nothing while it waits for a server's first
answer, so that part of a load still ends with the usual settle. Chrome also shows its page to
Accessibility only after something has asked for it and a new page has loaded, so the first page
load in a window Morse hasn't acted in yet ends with the settle too. It reads only
those signs, never the page itself, and counts only signs that weren't there at the last look,
so a page that always looks busy doesn't hold anything up. A page still loading after 10 s is
looked at as it is, and the planner is told it was still loading. Each request has a budget of
20 turns. If Morse sees the same pictures and controls twice in a row while repeating
a short sequence of clicks, button presses, navigation keys or scrolls, it asks what to
try instead before starting a third pass. A correction resets that check.
When the planner waits for a page that's still loading, the wait ends as soon as the
screen changes and holds still; the time it gives is only the longest it can take. In Background mode, Morse can watch the front window briefly
between steps and the next look. It compares small grayscale images of that window locally and stops
watching before taking the next display picture. When you switch apps or the window moves
or closes, Morse checks the display instead. A turn interrupted by your correction gets
another look.
A reply that comes back empty or cut off before anything ran, or says nothing for 20 seconds, is
asked again, once until another step has run, except with Claude Code, which stops on an interrupted stream.
With medium or higher thinking effort that's 120 seconds. It happens once per request: after that, a slow model
gets the time it needs.
After steps ran, an empty reply once that retry is used ends the request as failed ("The planner
stopped replying"), never as done, since the task may or may not have finished. The planner is
the assistant's model (Settings → Assistant): your ChatGPT plan or OpenAI, Anthropic or OpenRouter with your
key. Beta, Development and standalone Debug builds of Morse Dev also offer Claude Code for single requests. A local model
can't plan these yet. A request that only opens something ("open Gmail",
"go to example.com", "open Safari", "search the web for …") opens it at once without sending a screen or a request to the planner. With a password showing, nothing opens.

“Open the web version of GitHub” goes straight to the site in your default browser,
even if GitHub Desktop is installed. This works for sites Morse knows by name.
“Search the web for …” opens Google in your browser. To search a specific site, say
“Search GitHub for SwiftUI”, “Search YouTube for jazz piano” or “Search Wikipedia for
Ada Lovelace”. These shortcuts open the search in your default browser (English Wikipedia
for Wikipedia). Morse doesn’t read the results or choose one. A request with another step,
like “Search YouTube for jazz piano and play the first result” or “Google pizza and
send Ana the link”, can go to the planner.

**Teach a workflow for this session.** In a fresh Do it chat message, type
`/workflow teach study open Notes Calendar search github`. Check the steps Morse
shows, then type `/workflow save study`. Teaching and saving open nothing.
Type `/workflow run study Swift concurrency` to open Notes, then Calendar, then
a GitHub search for “Swift concurrency” in your default browser. Everything after
the name is one search query. Supply it each time.

Use a short lowercase name starting with a letter (up to 32 letters, digits or
hyphens). Choose one or more built-in apps from Notes, Calendar, Reminders,
Calculator, TextEdit, Maps and Mail, each once. Finish with `search github`,
`search youtube` or `search wikipedia` (English), or omit the search and run
with just the name. If Morse can’t verify or open an app, it stops. Earlier
opens stay open. Press Esc twice to stop a run.

Use `/workflow list`, `/workflow show study` and `/workflow remove study` to
inspect or remove saved workflows. The review shows each app in order and
the search URL with `{QUERY}` where your next query will go. An app-only
workflow takes no input.

To change the destination, type
`/workflow revise study open Notes Calendar search youtube`. Compare the
current and proposed steps, then type `/workflow save study` to replace the
session copy. Any other workflow command discards the draft. You can still
run the original until you save.

By default, workflows last until quit. Private chat has a separate set
that disappears when private chat ends. Workflow commands and queries stay
out of Morse history, logs and the planner. The browser and named site receive
the search and may keep it.

**Remember a workflow across launches.** After running it successfully in a
regular chat with history enabled, type `/workflow remember study`. Check the
destinations, then type `/workflow confirm study`. Keep secrets out of names.
After revising the session copy, run it successfully with a fresh query if
it needs one. Use `remember` to compare it with the version on disk, then
`confirm` to keep the change. A failed run leaves the remembered version
alone. Morse keeps the previous distinct version too.

Use `/workflow kept` to list remembered names and `/workflow kept study` to
inspect both versions. After a restart, `/workflow load study` brings the
current version into the session. `/workflow restore study` swaps versions
and replaces the session copy. Neither runs any steps. `/workflow remove study`
removes only the session copy. `/workflow forget study` removes both stored
versions and the session copy.

A request that only presses something by its name (“click the Archive button”, “press Reply”)
uses Accessibility without a screenshot. Morse checks the whole name, visibility and
enabled state in the front window and checks the target again before pressing it.
If the control is covered, changed, duplicated or can’t be verified, Morse asks for
clarification. “Press Return” and multi-step instructions still need a planner.
The same safety checks apply. Naming Send can’t replace reviewing the draft and
positively approving it.

For a question like “Is the Alerts checkbox checked?”, Morse can answer on the Mac
from Accessibility alone. It asks you to check if it can’t confirm one visible
checkbox with that name and a clear state. In Background mode, a single request
like `Set the Name field to "Ada"` can skip the planner. Morse checks for one
visible field with that name in the front window and verifies it’s empty before
typing. It checks the same field again afterward. If it can’t confirm the edit,
it asks you to check. This shortcut never saves or sends the form.

**Opening apps.** If you change your mind while holding the Do it shortcut, repeat
“open” after “actually” or “no”. Say “Open Safari, actually open Notes” or “Open Mail,
no, open Calculator” and only the second app opens, even with **Use Mac commands**.
This works for common built-in Mac apps. Typed requests, dictation and answers to
review prompts keep your original words.

“Open Claude Code” opens a blank Code composer in Claude Desktop.
“Open Claude Code in my browser” opens the website. For names like ChatGPT and Outlook,
Morse prefers the installed app and uses the website if the app is missing. Say “the
Outlook app” to rule out the website. These commands work without EmbeddingGemma 2.

With Search this Mac on and EmbeddingGemma 2 downloaded, try “launch my database manager” or “open the tool
for annotating PDFs”. Each search checks the Applications folders for your account,
all users and macOS, including subfolders. It also includes running desktop apps
from other locations. An app kept elsewhere may need to be running for Morse to find it.

Morse matches names first. For descriptions it uses what each app tells macOS about
itself, such as its category and supported file types, plus extra descriptions for
some common apps. If several apps fit, Morse asks for the full name. Try
“Open” followed by the exact name shown in Applications.

**Find files.** Ask Morse to find a file, or go to **Settings → Assistant → Mac access**
and turn on **Search this Mac**. Morse preselects Desktop, Documents, Downloads,
Pictures, Movies and Music when available on an internal drive. It also preselects
projects it finds in common development folders. Uncheck any folders or projects
you want to leave out. Use **Add folder…** for other locations, including folders
on a locally connected drive with a stable volume ID. Network shares are excluded.
If a drive is disconnected, Morse keeps its index and hides its results. Reconnect
the same drive and open search or choose **Refresh index** to check for changes.

Choose **Privacy & exclusions** to see what Morse skips and what can go to a provider.
Choose **Continue**, then **Use basic search** or **Download and turn on**.
If you already have the search model, choose **Turn on search**. You can uncheck
all locations for apps only when the model is installed. macOS may ask for access to individual folders.
**Apple Photos** is checked in new setups. Uncheck it to skip the Photos prompt.
Existing setups keep their choices. Removing the last location keeps app search on
if its model is installed. Otherwise search turns off until you choose locations
or download the model and turn it back on. To add or remove Photos later, use the
**Apple Photos** switch under **Settings → Assistant → Mac access → Search settings…**. You can
also select just Photos. If you denied access, you can allow Morse in
**System Settings → Privacy & Security → Photos**. Folder search works either way.
Selected folders include their subfolders and projects. Use **More → Exclude
subfolder…** to leave out a nested project. Morse remembers your selections and
exclusions when it restarts.

You can use **Search…** in Settings without setting up an assistant.
With Do it set up, try “search my files for lease renewal”, “find my invoice from
last month” or “find the project I was working on yesterday”. A direct search opens
a local results window. Edit the search there or choose **Show in Finder** on one
of up to 30 matches. Library results have an **Open in Photos** action. Even “open my receipts folder” lets you check the match first.

Morse searches filenames and words in plain text, Markdown, RTF and PDFs with
selectable text. It reads up to 64 KiB from text files and up to 20 pages of PDFs
up to 32 MiB. With EmbeddingGemma 2, it also matches the beginning of supported
documents and the names of folders and projects by meaning. Other files such as
source code are searchable by name. Project folders are recognized by
markers such as `.git`, `Package.swift` and `package.json`. Dates use modification
times, last use when available from macOS and recent files inside a project.

**Images and screenshots.** Try “find the screenshot with payment declined”.
Apple Vision reads words on saved screenshots locally, even without downloading
EmbeddingGemma 2. Morse recognizes screenshots by their macOS marker, a name
starting with Screenshot or Screen Shot, or a parent folder named Screenshots.
File names are searchable first. The words on screenshots follow, one screenshot at a time.
With EmbeddingGemma 2, describe what you see, like “find a picture of a red bicycle”.
Results show small previews. Morse searches image files in your chosen folders,
including JPEG, PNG, HEIC and WebP. Images in folders over 32 MiB or 100 megapixels
remain searchable by name only.

With Apple Photos enabled, Morse uses PhotoKit to search your System Photo Library.
It skips hidden photos and videos and never crawls library packages. Photos results use
the date taken when available. Morse watches for library changes and uses only
locally available images for previews, screenshot text and visual search.
A picture stored in iCloud may match by filename alone. Morse won't download
originals for indexing. Opening a match in Photos can let Photos download it.

**Videos and audio.** Try “find the video of a dog jumping into the pool” or
“find the podcast where they talked about sleep”. Morse searches local recordings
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

**Before deleting or paying**, Morse shows an action button in the pill or the last
row of the chat. The button names the action and, when known, the app (for example, **Delete in
Mail**). It fills from left to right over 3 seconds. With Reduce Motion on, it shows the
seconds left instead. Morse also circles what it's about to press on screen.

Click **×** to cancel. Esc also cancels. In Background mode, click the action button to go
ahead early. If the button appears under your pointer in the pill or replaces a draft
you were pointing at in chat, it ignores clicks for the first 350 ms to prevent an
accidental click. You can still cancel immediately. In Drive mode, wait for the countdown
to finish. Moving the pointer interrupts the countdown. If Morse still needs
that step after checking the screen, the countdown starts over. A click stops the task.
Morse's own rules decide which steps count (a Delete or Buy button, a password
field, Return in a payment window); with a decision model picked (below), a step the rules
aren't sure of can get a countdown too, never lose one. Esc twice stops the task. Morse refuses to
type into a password field, and tells the planner never to type a password, a card number or a
one-time code but to ask you. While macOS shows a prompt of its own (a password, a permission,
opening a downloaded app), Morse holds its next click or key. If the prompt is still there
after about 5 seconds, or it's a password prompt already up when Morse looks at the screen,
the task stops: answer it, then ask again. After typing, Morse checks the field that has focus when
Accessibility can read it (never a password field): if what it typed is missing, it stops and
looks again before its next step. If an app doesn't confirm a step, Morse warns the
planner that some or all of it may have happened and asks it to check before
repeating it. If only the focus or selection could have changed, Morse tells the
planner that no text was entered.

If a later look leads to the same typing in what appears to be the same field,
Morse can stop and ask whether you meant to repeat it. If a typing step reports
that some text may have landed, Morse asks you to check before trying that text
again in the same run.

In Background mode, Morse can fill several empty fields in one planner reply when
it can already see them and knows every value. For plain text entered by field number,
Morse checks that the original empty field has focus and is still empty, then reads
it back before continuing. If the check fails, it drops the remaining steps and
looks again. When those verified edits are the only steps left, Morse can finish
immediately. After a click, key press or selection the planner chose, it gets another look
before Morse accepts a completion command, unless the planner said which words the result
would show (such as "saved"): then Morse looks itself and finishes without asking the planner
again when the title or a control shows a new, clear match such as “All changes saved.”
“Unsaved,” “Saved searches” and pending messages don’t count. If Morse detects a different
app or window, the page is still loading, or the match is unclear, the planner gets the look.
Morse asks the planner to retry a reversible
draft selection once if it clearly had no effect, and to ask for help if a retry could
commit a change. The planner can still misread the result.

**Background or Drive.** By default Morse works in the background through the bundled
[Cua Driver](https://cua.ai/docs/cua-driver): clicks and keys go to the app under the step
without moving your pointer or taking your keyboard. Morse
reserves Esc while it works. **Drive mode** (Settings → Assistant → Mac access)
moves your pointer and types as you would, for apps that ignore background input.
A silver edge marks the window Morse is using. **Click, drag, scroll
or type to take over.** Your input still reaches the app. To stop without clicking
anything, press Esc twice, or once during a countdown.

If you just move the pointer during a planned task, Morse clears the edge and
waits. When you stop moving, it checks the screen again and plans from there.
It keeps completed steps. If it can’t verify the window or an action may have
partly happened, it asks you to check before continuing. After pointer movement,
Morse asks for a new request before starting a drag. Releasing a drag already
in progress can still drop an item. A draft waiting for approval stays unsent.

Both modes need Accessibility. The picture needs
Screen Recording. If it’s missing the first time you hold the key, Morse opens System
Settings, stops the request and reopens once it’s on. Building from source? Run
`just prepare-cua` first, or use Drive mode.

**Checking edits.** When Morse targets a field directly and types plain text, it
checks the full value in that same field. When it presses a checkbox directly,
it checks that the box switched from off to on or from on to off. If the app
doesn’t show the expected change, Morse stops. Check the control before
asking again. An app that reformats your text can also cause a stop.

**Decision model.** Settings → Assistant → Mac access → **Decision model** answers the checks Morse's rules
can't settle while it acts. Choose None, OpenAI or OpenRouter. Each uses its own saved
provider key. For OpenRouter, click **Load models** and pick a model that can judge
pictures. Until you pick one it works as None. Once a model is selected, a missing or
rejected key makes an unresolved check count down.
It can add a countdown, never take one away; when it refuses, takes over 3 seconds or answers
badly, the step counts down. With None, a step the rules can't judge (a key like Return or a
letter outside a text field, a typed return, typing that replaces all the text already in a
multi-line field,
a point or control without a name of its own Accessibility can read, not just a page's,
group's, list's or row's around it) counts down. Steps that can't commit never count down: a
click into a text field, typing into one without a return, and Return in a search field (not
the browser's address bar).
`just decide-eval` scores the rules and the model on a labelled set (`evals/decisions/`).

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

**By voice.** With **Assistant** on, hold ⌃⇧Space and say "take notes on this meeting", in any app. Say
"stop taking notes" to finish. Typing it in the chat works too. It needs no model or account.

**While it records.** Morse's dot turns red, with a ring around it. His buttons show for a few seconds, then he
shrinks back. Point at him to bring them back. If you dictate or ask for something meanwhile, a red dot
stays on the notch or the pill, and Morse leaves what you say to him out of the notes. People on the call
still hear you unless you’re muted. If you share your whole screen, others may see him. Share one
window to keep it private.

The first time, macOS asks to let Morse record your Mac's audio. If you don't allow it, Morse only
hears your side and says so on the meeting. Turn it on in **System Settings → Privacy & Security →
Screen & System Audio Recording**.

After the call Morse writes a transcript, then a summary with decisions and to-dos. The summary needs
Gemma (**Settings → Local models**) or Apple Intelligence. Without either you still get the transcript.
Morse says when they're ready: choose **Open** to read them, or find them in **Meetings** later.
**Show in Finder** opens the meeting as a Markdown file.

**While you're muted.** Morse leaves out what you say while you're muted in the call. To keep a note
for yourself, choose **Add a note** on the notch or the pill, speak, then choose **Done** or unmute.
It goes under **Your notes**, out of the transcript, the summary, **Copy** and the Markdown file.
Morse says "You're muted" the first time, and his red dot shows a crossed-out microphone for as long as
you are, or a pencil during a note. The menu bar has the same button. To skip the button, turn on **Add a note whenever I'm
muted** in **Meetings**: then anything you say while muted is kept there, even to someone in the
room. While Morse does something else the dot is plain. If it's
plain when he isn't, Morse can't tell you're muted, and what you say goes in the transcript. This needs Accessibility and the
meeting app in English, and works in Zoom, Meet and Teams.

**Names.** Your side is “You”. Morse names the others from the meeting's window, which needs
Accessibility. Seeing who is talking in Meet, Teams and some Zoom views also needs Screen Recording.
When it isn't clear, the transcript says “Them”: when people talk at once, share a room's
device, or the call is minimized or behind another tab. Names need the meeting app in
English. Opening its list of people helps.

**Better transcripts.** Parakeet Clean and Verbatim miss more when people talk over each other, TinyASR is
less accurate than Clean, and Parakeet Unified hasn’t been measured on meetings. If dictation uses one of them, **Meetings** offers Parakeet Ultra (about 630 MB).
Once it's downloaded, Morse writes meetings up with it and dictation keeps its own model. The first write-up
can take a few minutes longer while macOS gets it ready. If dictation uses Parakeet Ultra or Cohere Nano,
meetings use that too.

**Ums.** In English, Morse leaves “um”s out of the transcript, and a few small words said twice (“the, the plan”).
Other repeated words stay as they were said.

**Languages.** Parakeet Ultra hears 25 languages in meetings, whichever mode you picked for dictation. Cohere
Nano hears the one you picked beside it. Without either, Morse hears only English.

Morse transcribes everything your Mac plays during the call, music and videos included. Headphones
keep the other side out of your microphone.

## Privacy

Morse transcribes dictation and single Assistant requests on your Mac. You choose whether to send text to
cleanup or the assistant. Morse listens during a hold or a hands-free recording. Morse never saves your voice, except
during a meeting you take notes on (below). Outside the chat, the
dictation key never sends text to the assistant.
Inside the card, dictation writes a draft. Closing the card stops its mic and keeps
the draft. Dictating a correction to a running task skips cleanup. Morse sends the
draft to your chosen assistant only when you send it.

When it isn't clear what a request needs, Morse checks on your Mac first. If every possible outcome is a
text reply, it asks your assistant's provider for that reply during the check, which takes up to three
seconds. If you stop during the check, your words may already have been sent.

After pasting a dictation, Morse looks at that text again for up to half a minute, to offer to save a name you
fix there. He reads only as far as the dictation reached and a few characters more, never in a password field
or a terminal. The text stays in memory, isn't logged and isn't sent anywhere.

To light the window a task works in, Morse reads where windows sit on screen, and while it
types, where the caret is in the field. It reads no window contents for this, and none of it
leaves the Mac or goes into logs. The edge and Morse’s cursor are left out of the pictures
Morse takes, like its other windows.

Before pasting a dictation, Morse reads up to 64 characters before your cursor, to fit the text to them. He
doesn't do this in a password field or a terminal. They stay in memory, aren't logged and aren't sent anywhere.

When that window is hidden, the live picture in the corner is a capture of that one window
and nothing else, taken only while a Background task runs in it and stopped the moment the
window is back, the task ends or you stop it. Frames stay in memory: they’re never written to
disk, logs or traces and never sent to any model (the picture the assistant sees to plan
its steps is separate and unchanged). Nothing is captured while a password field has focus
or sits in that window, and never a password manager’s window or Morse’s own. The live
picture is left out of every screen capture, including your own screen shares and
recordings. It uses the Screen Recording access Morse already has to see your screen.

**Meetings.** With **Offer to take notes when a call starts** on, Morse checks which apps are using a
microphone or camera, and the address of a browser's front tabs while that browser uses the microphone.
It doesn't listen. With **Start without asking** on, it also reads the call's window to tell when you've
joined. After you choose **Take notes**, or once you've joined with that on, it saves your microphone and
your Mac's audio to this Mac until the transcript is written, then deletes both. While you dictate or
talk to the assistant, your side is saved as silence. If transcribing fails, the recording stays so
you can try again, or delete the meeting. During the call it reads the names in the meeting's window
and takes pictures of that window alone to see who is talking. Pictures stay in memory and are thrown
away at once. Transcripts and notes are written by models on this Mac, never a provider, and nothing
about a meeting leaves the Mac or goes into logs. Meetings stay until you delete them. **Clear all Morse
history…** doesn't delete them.

Morse bundles [Swift package notices](../App/SwiftPackageNotices.txt) as plain text.
You can read them offline. Morse never contacts the sites listed in that file.

Displaying a formatted chat reply doesn’t contact the websites it links to.
When you click a link, Morse shows the full HTTPS address. If you choose **Open**,
Morse passes that address to your default browser, which requests the page from
the site. Check the address for sensitive information before opening it.

Typed `/workflow` commands bypass the planner and chat history. A workflow
search passes the query to your default browser and the named site, just like
a direct site search. The workflow itself keeps only the name, apps and optional site.

Remembered workflows stay on this Mac in `workflows.json` beside history.
Morse keeps up to 32 names until you forget them, clear history or turn off
history. The file contains no runtime queries and is unavailable in private chat.

Morse keeps one local history. Your dictations, on the Dictation page, stay for 7 days. Your
requests and Morse's replies in the card's chat stay for 30 days, or 7 if you choose that in
**Settings → Assistant → Memory**. It keeps at most 500 of each. The chat also keeps the steps Morse took,
including the full text it typed, for 7 days. That step
history stays on this Mac. Morse never logs it or includes it in follow-up requests.
Open **History options** (•••, beside the page title) to turn off saving and keep only this
session in memory. That also deletes what Morse [remembers about you](#memory).
**Clear all Morse history…** clears it, the chat included, along with
entries hidden by an app filter and what Morse remembers about you. Clearing history leaves a running task alone. Its request,
corrections, steps and reply become a new entry when the task ends. These controls only affect Morse’s
own history.

**Export Diagnostics…** in the menu bar saves a ZIP with up to 100 recent traces.
It covers dictation and paste, setup and permissions, model loads and downloads,
assistant steps and drawings. It includes timestamps, chat or shortcut entry,
known provider and model names, timings, diagnostic codes, app build and Mac
configuration. Codes can indicate silence, possible clipping, a clipboard fallback,
permission status or the type of app signature. A clipboard fallback can show
that the destination changed, was unknown or lacked paste permission. The
diagnostics exclude destination app names and process IDs. Unknown model IDs
are withheld.
The traces exclude dictated text, prompts, replies, action contents, generated
code, screenshots, credentials and audio. Morse
doesn't upload the file. Choose a local folder if you don't want your cloud storage
provider to sync it. Review the ZIP before sharing.

With history saving on, the traces stay in a separate file on this Mac until replaced
or cleared. Turning saving off removes the file and keeps new traces in memory only.
Clearing chat or all history clears the recorder. Copies you've exported stay where you saved them.

**Share assistant requests.** On each Mac, open **Assistant → Export requests…**.
The button appears when there are assistant requests in local history. All available
requests start selected. Use **None** to pick individual requests. **Clarifications**
appears only for saved requests with that route. Temporary drawing prompts that
never entered history are unavailable. Uncheck anything
sensitive. You can optionally rate each request or say what you wanted instead.

Choose **Share…** for the macOS share menu, or **Save JSON…** to save a file
and reveal it in Finder. Attach the file from each Mac separately. The files have
different names and overlapping exports can be deduplicated. Nothing is sent
automatically. The export contains your exact selected words, a stable per-request
ID, the rating, and when available the route, chat or shortcut source and type of
preceding conversation. The route records what Morse decided, not whether it worked.
Earlier requests may lack routing details. Ratings are only in the export.

Your request can itself contain private information. The export excludes ordinary
dictation, Live conversation, replies, corrections, app and device names from
metadata, screenshots, audio and action logs. It does not extend local history.
Clearing history does not delete files you saved or copies you already shared.

**Your calendar.** When a request needs your calendar, Morse reads it through macOS on your
Mac and sends what it found to the assistant model you chose, the same one that sees your screen,
and to nothing else: at most 10 events per lookup, each with its title, time, calendar name,
how many others are invited and whether it shows as Free; locations and notes only when the
request asks about them. When Morse has read the days a spoken question asks about, its first request goes
without a screenshot. If the calendar can’t be read, or the assistant needs another look, requests go as in
any [Do it](#do-it) task.
Events Morse adds or moves are changed through macOS on your Mac; your calendar account syncs
them as it syncs any change. After adding or moving one, Morse sends that model the event's
title, time and calendar name, so it can tell you what it did. Event text never goes into
Morse's logs, its step timings (`agent-steps.jsonl` keeps the step's type and timing, and for a
request to the assistant how many tokens it was, how many the provider read from its cache and how
many the model wrote, thinking included) or
the decision model. The chat keeps the reply like any other.

**Your Gmail.** Morse opens Gmail searches and drafts as web addresses in your default browser,
which loads them from Google with your own sign-in, as if you'd typed them. The address holds the
search words, or the draft's recipients, subject and text (at most 2,000 characters), so your
browser's history keeps it. Morse doesn't call Google itself. What the Gmail page then shows
reaches the assistant model as any screen does. The search words and drafts never go into
Morse's logs or step timings.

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

**The provider's prompt cache.** A provider can keep the start of a recent request in a
short-lived cache, so the next request that starts the same way gets an answer sooner. OpenAI
decides that on its own (with an API key or a ChatGPT plan); Morse asks Anthropic to cache only
Morse's fixed instructions. To make the most of it, a task's request starts with what
stays the same: those instructions, then the names of the apps on your Mac in alphabetical
order, then your request. Requests to OpenAI also carry a cache key made from Morse's
instructions alone, never from what you said or what's on screen.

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
data in **Settings → Assistant → Mac access → Search settings… → Clear index…**.
The assistant provider cannot query the index. Searches typed into **Search…**
stay on this Mac. A recognized direct request like “find my Atlas project” stays
out of chat history and sends no query, results or screenshot to the planner.
If you dictate a new chat message with cloud cleanup enabled, the cleanup provider
can receive the words before Morse recognizes the request. Other requests, such
as “find my project and summarize the README”, can send the request and screenshots
to your assistant provider. Morse excludes its own windows, but file names and
text visible in Finder or an editor can appear in those screenshots.

For the numbers beside Dictation and on Insights, Morse also keeps a small file of daily counts
(`totals.json`): dates and numbers only, never what you said. It follows the same switch:
clearing history deletes it, and with saving off the numbers last only until Morse quits.
The share cards are drawn on your Mac from those numbers alone: never what you said, app
names or file names. A card goes nowhere until you paste it or save it, or pick a target in
the share menu, which sends the picture and a line with Morse's link only to the target you pick.
Nothing typed into a password field is
kept, and what you said never goes into logs.
In terminals, code editors and AI chat apps Morse reads the text around your cursor when you
press the key, for code names; never in a password field, and nothing of it is kept. In a
code editor (including T3 Code) it also reads which file or workspace the front window shows, to find the project.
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
variable so it can find your saved login. Morse leaves that name out of the task prompt.
Its sign-in method alone cannot tell you how a request will be charged.

Morse goes online for these purposes:
- **Install Claude Code** contacts downloads.claude.ai for the current version and
  the installer for your Mac’s processor. Morse checks Anthropic’s code signature
  before running its installer. Claude Code handles browser sign-in and keeps the
  login. Leaving prerelease channels doesn’t uninstall Claude Code or sign you out of it.
- Opening Claude Code setup or restoring a verified choice at launch runs Claude Code
  to check sign-in and available models. Morse saves fingerprints of the installation
  and reported account details to compare at launch, alongside the selected model.
  No task goes with that check.
- **Send to Claude** in dictation history sends the selected text with polishing
  instructions through Claude Code. Morse includes no audio, screenshot, app name
  or other history entries. The request uses the selected Assistant model and can
  count toward usage limits. Cancel stops waiting but cannot recall sent text.
- When you send an Assistant task, Claude Code receives the Do it
  context below, including the screen if available. Morse uses a fresh temporary
  folder per task and requests no session persistence. It keeps its usual local chat
  history. Claude Code reports active tools and skills after the first input. Morse
  rejects unexpected capabilities but cannot verify which plugins ran or what the CLI
  or its provider logs, retains or shares. Check the [Claude Code data
  policies](https://code.claude.com/docs/en/data-usage) and your provider’s settings.
- Downloading models: the speech models (Parakeet Unified by itself if dictation still uses
  Parakeet Clean, the old default), Gemma 4 E2B (by itself if cleanup
  still uses Qwen3, which it replaces) and EmbeddingGemma 2 (on request), each from a fixed version on
  Hugging Face, checked against hashes built into Morse. After a dropped connection, Morse asks
  for the rest of the file by position. Choosing or downloading TinyASR requests the English
  pack and Silero voice detector from TelegramMessenger/TinyASR on Hugging Face. Audio
  and vocabulary hints stay on your Mac during recognition.
- Cleanup sends text only to the provider you picked. Local cleanup stays on your Mac.
- For a text answer or a diagram, Morse checks for secure input, a password manager and the kind of
  focused field, and sends nothing if it finds a password. An app too busy to name its field doesn’t
  block your message. For a diagram it sends
  your words and eligible recent conversation text to your selected assistant.
  For questions and edits on the active drawing, this can include the last
  four drawing exchanges, the subject you named, object names, initial positions,
  colors and the selected part’s notes. Drawing questions can also include
  current part colors, opacity, visibility and playback rates from local edits.
  A model-assisted edit also sends the latest diagram including its labels, states, connections,
  vector geometry and control definitions. Slider movements stay local.
  On supported Macs the optional illustration button passes the title and
  summary to Apple’s Image Playground. Review the choices there before creating
  an image. Morse keeps the chosen image in the open drawing until you remove,
  replace, edit or close it. It appears in exports from that window. Morse
  excludes it from chat history and follow-up model requests.
  For invalid diagrams, blank frames or ineffective controls, Morse can recheck
  privacy and retry once before showing a result. After showing a custom drawing,
  animated canvas or 3D assembly, Morse checks its layout locally. For problems
  such as overlapping labels, a tiny subject, low contrast or missing animation,
  it can send the request, generated scene data and three rendered views of that
  drawing to the same assistant for a background revision. If problems remain,
  it may try once more. Each pass rechecks privacy. Connections that exclude
  previous content skip this review. The original stays visible while it runs.
  A revision must reduce the detected problems to replace the current drawing.
  Starting a new task or clearing chat cancels review.
  Standard 3D assemblies use bundled scripts and model-supplied part data.
  For custom 3D, the model writes a JavaScript scene for the bundled Three.js
  library. Morse runs it locally in a separate WebKit worker with network
  connections blocked. The worker receives playback and view settings, stage names
  and clicks within the drawing. Selection returns only a bounded stage index.
  Morse checks that each named part shows up in isolation. For scenes that
  declare paired joint markers, it checks that the markers meet at sampled
  times and slider settings. These checks cannot verify the physics.
  Dragging, zooming, scrubbing and selecting parts do not trigger model calls. Morse can send
  generated source and scene descriptions back to the same planner for a repair or a requested
  edit. For a new custom 3D drawing on a connection that permits review,
  Morse sends the request twice in parallel. Each draft can get one repair.
  Morse displays the first validated draft and makes chat available again.
  It skips a new repair when a valid draft is already available. When both
  pass, Morse can reuse nine local renders of each for a blind comparison
  by the same assistant. The winner can update that same chat entry and its
  caption. Opening, adjusting or exporting the drawing protects your view.
  A new request cancels background work. Parallel generation can add
  up to three calls and increase the wait and provider charges. Edits use
  one draft. After a custom 3D drawing appears, Morse can ask the same assistant
  to review the request, generated source and nine locally rendered views.
  Six show different times and slider positions. Three show other camera angles.
  If the assistant proposes a revision that passes local checks, Morse can send
  both sets of views and the request for a second, anonymous comparison.
  This can use up to two extra model calls and may incur provider charges.
  Each call requires current context and privacy checks. The views exclude the
  desktop and user-added images. Morse keeps the original if review fails or
  neither version clearly wins. These judgments are model estimates.
  Failed validation can cause one more generation request before the
  standard drawing fallback. History on disk stores a JPEG preview and text.
  Generated scene source stays in memory during the session. Debug builds of
  Morse Dev also offer a separate **Capture Visuals for Replay…** action. After
  confirmation, it keeps up to 20 visual artifacts in memory for ten minutes,
  including failed 3D attempts. **Discard Visual Capture** clears them early.
  **Save Visual Replay…** writes a separate file that can contain private labels
  and executable scene code. It stays on disk until you remove it. Regular
  diagnostic exports never include those artifacts.
  No desktop screenshot, user-added image or list of Mac controls goes
  with a diagram request. Drawings follow chat
  history controls. Copies on the clipboard and exported files survive Clear Chat.
- Morse classifies new assistant requests on this Mac before choosing a tool.
  Two bundled models use the current words and the kind of conversation.
  For uncertain requests, an installed local text model or available Apple
  Intelligence can also use up to 400 characters of the previous request.
  Routing needs no cloud service or additional model download. Text answers
  send the request and applicable follow-up text to your chosen assistant
  without a screen image or computer controls. If the assistant replies that your
  question needs your screen, Morse looks and sends the same as a Do it task, once per look,
  while it opens and scrolls to find the answer. Requests that ask Morse not to look, and ambiguous
  questions typed in the chat, wait for you to click **Look at my screen**. If the assistant replies that
  you want something done on your Mac, Morse starts a [Do it](#do-it) task with your own words, and that
  task sends what is listed below. Long or multi-line messages wait for you to click **Do it on my Mac**.
- Text answers and computer tasks also send the names of up to 60 apps you have installed, most recently
  used first, so the model can recognize one that was misheard. Apple’s own apps are left out, as is
  anything else about the apps. The list isn’t sent to Claude Code.
- When a chat answer calls for a drawing you didn’t ask for, Morse sends a second request to the same
  model: what to draw, with the conversation described next, including the answer it just gave.
- A text answer, or a new drawing, sends your request with the conversation so far: up to 20
  earlier requests and replies, your corrections, and the labels, values and connections of up to three
  drawings made with the same provider. Older exchanges are shortened. Replies can include what
  Morse read on your screen for an earlier request. Dictations, steps, typed text, screenshots
  and drawing programs are never included. The conversation ends when you clear the chat or
  leave it for 12 hours. Claude Code receives only the current request.
- A text answer also sends today’s date and the list of what Morse [remembers about you](#memory), unless
  you turned that off or are in a private chat. If the assistant asks for an earlier chat, Morse
  searches on this Mac and sends the request again with the matches: up to ten earlier requests and replies,
  shortened, and at most 6,000 characters. Those can come from any chat you’ve kept, including ones held
  with another provider. Do it tasks and drawing requests don’t get the list or older chats.
- While a [Do it](#do-it) computer task runs, the assistant's model gets your request, any
  corrections you send, a picture of the whole display (password managers and Morse's own
  windows left out), the names of the app it works in and the app in front, that app's
  controls (their names, values and places, and the text beside ones that share a name, or lack one like others of their kind; a password
  field's place only, never its name or contents), the title of the window you asked from, and the
  steps taken so far, with the options of a pop-up menu it used and the controls and text that appeared or went in that app's window after
  each and its title when that changed, once per look, only while the request runs.
  If you choose a thinking effort, Morse sends that level with each planning request to
  your selected provider. Changing the level itself sends nothing. A
  follow-up within 10 minutes carries up to three earlier requests, your corrections
  and Morse’s replies as text, without questions about drawings. When a text reply starts the task, those
  can be from any time in the conversation it saw. Claude Code receives only the current task.
  Follow-ups leave out steps and screen images from earlier requests. If you ask Morse to compare
  the current drawing with a design in an app you name, it may send up to 400 characters of the
  drawing’s summary along with the current screen image and app details described above. Morse sends
  the summary only to the provider and model that made the drawing, and only if the planner accepts
  conversation context. For a single spoken request, the first look waits for transcription
  and the choice of a computer task. Typed requests wait for Send. It never looks between requests. It sends nothing
  while a password field is focused, secure typing is on or a password manager is in front.
- When Do it presses a control you named without the planner, it sends the planner no request or
  screenshot. If you gave the safety check a decision model, that check can still ask it about the press.
- When Do it handles an open locally, including with EmbeddingGemma 2, it sends no request
  or screenshot to the planner. App matching uses text only and stays
  on your Mac. The index holds app descriptions and their vectors in memory and
  doesn’t record a history of app use. If a direct open can’t be matched, Morse asks for an app name
  locally. Use a new “Open …” command to specify the app. For websites, your default browser loads the address as if you’d typed it.
  For a direct web search, your browser sends the search words in the address to Google
  or to the site you name (GitHub, YouTube or English Wikipedia). The browser may save the
  address in history and use your existing sign-in. Morse doesn’t read browser history or
  credentials for these shortcuts. For planned searches, the planner chooses the search page
  (its instructions suggest Google).
- For OpenRouter, Morse fetches public model and endpoint lists without a key, request
  or screen when you load models and when preparing to use a model. It reuses public routing
  information for up to a minute. With OpenRouter chosen for cleanup, Morse asks for these lists
  once a dictation has been recording for a second, unless it still has them. That
  happens before it knows whether your words need cleanup, so OpenRouter can see your IP address and
  roughly when you were dictating even if no text follows or you then cancel. Quick taps and dictations
  under a second skip this early request, as do ones where Morse finds a password field or secure input, practice and
  replies to a running task. For a dictation, other cleanup providers are contacted only when there is
  text to clean. Cleanup applies the same routing rules to OpenRouter’s
  global, EU and US addresses under Other, and keeps the chosen address for the transcript.
  If discovery takes more than half a second,
  Cleanup keeps the original transcript and sends no words. OpenRouter forwards each request to an
  inference provider. Morse requests zero data retention, denies data collection,
  restricts routing to endpoints listed without Safety Retention and disables fallback.
  With no eligible route, cleanup leaves the transcript alone, Assistant stops and
  unanswered safety checks count down. OpenRouter can keep usage metadata. Check
  [its privacy settings](https://openrouter.ai/settings/privacy) for optional logging
  and set both groups to **ZDR only** for account-level enforcement.
- Loading other cloud models sends your credential to the chosen provider, with no request or screen.
  Opening Automatic polishing or the Assistant model picker in Settings or reviewing defaults can load the signed-in ChatGPT
  account’s model list, as can the launch that moves a Codex assistant to ChatGPT (and the
  next two, if the list didn’t load). Morse also contacts OpenAI to sign in to ChatGPT, renew that sign-in
  and sign out.
  The browser returns to a temporary address on this Mac. Credentials stay in Keychain. The local iPhone version signs in separately and never receives the Mac’s credentials. What it sends is in `iPhone/README.md`.
- When you set up iPhone control in the local iPhone version, it downloads Apple’s developer image from GitHub (or jsDelivr) and
  keeps it. Then, and after each restart when you next use it, it asks Apple to sign the image, sending the iPhone’s chip
  identifiers. Nothing you said goes with either.
- Pressing the Assistant shortcut doesn’t open a planner connection. Morse waits
  for your words before deciding whether a planner is needed.
- `just do`, the developer command for the same agent, sends the same to the planner you
  pick: OpenAI or Anthropic with your API key, or your ChatGPT plan. A dry run clicks and
  types nothing; `--live` and `--drive` carry the steps out, and with `OPENAI_API_KEY` set the
  OpenAI decision model gets its checks. Both keep only step timings, and whether a request
  finished, failed or was stopped, on your Mac.
- The decision model you chose (Settings → Assistant → Mac access → **Decision model**; None by default):
  while a do-it request runs, when Morse's own rules can't tell whether a step could send,
  delete or pay, that model gets the step, what it acts on (its role and label, the app's
  name and the window's title) and the screen picture if one was taken. A direct named press has no picture. Nothing about a password manager's or
  Morse's own windows goes to it, nothing goes otherwise, and with None nothing goes at all.
  The provider key (saved under Accounts & API keys) and
  what you say never reach logs.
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
