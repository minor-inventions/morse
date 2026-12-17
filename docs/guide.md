# Using Morse

The full guide to what Morse does and how to use it: the key, where text goes, your words,
history, providers, the assistant, Control and privacy. For install and a short overview,
see the [README](../README.md). If something isn't working, see
[troubleshooting.md](troubleshooting.md).

This describes `main`. Some of it hasn't reached a release yet; each release's notes on
[morse-releases](https://github.com/minor-inventions/morse-releases/releases) say what it has.

## Getting around

Look for Morse’s two eyes on a warm paper square in Finder. The same face appears in
the menu bar. The dot beside it changes to sound bars while Morse listens, three dots
while it works, and `!` when something goes wrong. A pill at the bottom of the screen
shows what Morse is doing even in full-screen apps. On first launch Morse
downloads its speech model (Parakeet Clean, about 440 MB) and walks you through setup.
Choose **Open Morse** from the menu bar. The sidebar has four tabs for
Dictation, Assistant, Dictionary and Settings.
Can’t see Morse in the menu bar? If the notch hides the icon, open Morse
again from Applications or Spotlight and the same window comes up.
Press **⌘,** or choose **Settings…** in the menu bar to open Settings in the same
window. Use the sidebar to return to your place. Inside Settings, click the back
arrow or press **⌘[** to return to the previous page.
Morse glances at your pointer while it’s in the window. Copy a dictation,
question or answer and you’ll see a smile beside the name. Turn on Reduce
Motion in macOS to keep the eyes still as you move the pointer.
The window picks up a soft tint from the desktop. Reduce Transparency or Increase
Contrast in macOS gives you a solid background.

**Settings → Speech to text** also offers Cohere Nano, which keeps up better when you talk fast
and mishears fewer code words. It downloads (about 570 MB) only if you pick it, and runs on
this Mac like Parakeet. Parakeet Ultra is there too, on trial: English with the same files as
Parakeet Multilingual (about 630 MB), and Morse's rules for how it writes numbers.

## Beta updates

Open **Settings → Updates** and pick **Beta**. Morse checks right away and offers the newest
beta. The page shows the build you're on, like **0.4.0 (286)**, and the Updates row in
Settings says which channel you follow: **0.4.0 (286) · Beta**.

If you don't see the choice, your copy was built on your Mac, or it's older than this page.
Download `Morse.dmg` from the newest entry marked **Pre-release** on the
[releases page](https://github.com/minor-inventions/morse-releases/releases), quit Morse,
open the disk image and drag Morse to Applications (choose **Replace** if asked). Then pick
**Beta** in **Settings → Updates**.

**Going back to Stable.** Pick **Stable**. Morse can't install an older version over a newer
one, so you stay on the beta you have until a newer stable release comes out, and the page
says so. To go back now, use **Download Stable** there and install it over the beta. A stable
build older than your beta keeps your words, keys and permissions, but:

- Cleanup set to on-device or ChatGPT stops cleaning until you update again (your text still
  pastes).
- Cohere Nano or Parakeet Ultra is replaced by Parakeet Clean.
- Assistant answers in your history are dropped the next time the older build saves history.

## Switches and shortcuts

The switch beside **Dictation** or **Assistant** controls just that feature.
Turn it off to free its shortcuts for other apps. Morse keeps the keys, model
choices and history. Turning Dictation off also hides the idle recording pill.
Turning Assistant off ends the conversation.

Click the keys below either title and press the shortcut you want. Press Esc
to keep the old shortcut. Use ⌃, ⌥ or ⌘ with a key, or press a modifier on
its own. You can do this while the feature is off. The arrow on the key opens
suggested shortcuts. Choose **Hold and tap settings…** to use the same key
for both gestures or a different one for each. If a saved key is now taken,
Morse leaves that field empty so you can choose a replacement.
**Settings → Shortcuts** has both editors and the Control Mac shortcut.

The first time you turn Assistant on, choose a model. If the saved model is
still available, you can turn Assistant back on with the same switch. Morse
asks you to review a required voice download first.
Click the model name beside the Assistant title to change models. In a narrow
window, use the gear button.

## Dictating

**The key.** Hold ⌥Space and talk, then let go. Or tap it, talk hands-free, and tap again
to finish. You can also use a modifier on its own like Right ⌥ or 🌐 Fn.
After a second of holding that modifier, a mouse click
keeps the recording going. Esc still cancels.

**Where the text goes.** For a modifier alone, Morse checks that the same app is
still in front before recording. If you switch apps during ordinary dictation or
Morse can’t verify the original app at paste time, it copies the text and tells
you why. Press ⌘V where you want it. The check can’t tell
two windows, tabs or fields in the same app process apart. If the microphone stops
delivering audio, Morse tries to recover what it heard locally. It tells you whether
it copied partial text. It never pastes the fragment, sends it to cleanup or adds it to History.

**Permissions.** Setup asks for Microphone to hear you and Accessibility to press ⌘V,
detect a modifier used alone and work with controls you request. Without Accessibility, paste ordinary dictation
yourself. Morse treats a password field or secure input detected in the starting
or current app as private for the rest of the take. If the target changes or
becomes unknown while the take is private, Morse discards the text even if
you switch back.

When Morse opens Accessibility or Screen Recording in System Settings, a small panel sits
under the window with Morse as a row like the list's own: drag it up into the list, then
switch it on. The panel follows the window and goes away by itself once the permission is on
(✕ closes it). Screen Recording takes effect only in a new Morse, so Morse reopens itself
once nothing is in progress; your settings stay as they were. The microphone has no list to
drag into: macOS asks the first time, and if you turned it off, the panel just says to
switch Morse on.

If a switch is on but Morse still says it needs the permission, the switch was given to a
different copy of Morse (one built on this Mac before those became a separate app, Morse
Dev): macOS remembers which copy each switch is for. Morse clears its own old entry before opening the page, so dragging
it in again fixes it. If it couldn't, the panel says to remove Morse with − first. Run Morse
from Applications, not from the downloaded disk image: there it can't keep a permission, and
Allow… says so.

## Your words

**Your words.** Morse knows about 200 common developer words. In terminals, code editors
and the Claude and ChatGPT apps, “use effect” becomes `useEffect`. In prose, including
browsers, “use state funds” and “our local host” keep their ordinary spelling.
When the terminal in front is in a project (Claude Code is working there,
or the prompt sits in a git repository), a code editor's window shows a file or workspace in
a git repository (Cursor, VS Code and Xcode; other editors when their window names the file), or the Claude app is in front with Code
sessions open, it also learns that project's file and function names (in the Claude app, the two
projects whose sessions worked most recently), and in code apps the code names on screen
near the cursor. When the speech model nearly hears one of those names ("app modal dot
switch", or "app model docs work" said fast), Morse writes the real name
(`AppModel.swift`). If Parakeet hears a listed filename like “core tests dot swift”,
its word checker keeps it even if another file sounds similar. The list of names stays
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
Use **Dictionary → Add a word** to save a spelling. **Undo** restores the last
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

**Browse dictations.** Open **Dictation** to see dictations grouped by day.
Choose an app from **All apps** beside the title. In a narrow window, click
the filter icon. Choose **All apps** again to include dictations with no
app identifier. Widen the window to see how you're doing beside the list: your words a
minute (after 2 minutes of talking in the last 7 days), this week's words against the 7 days
before, code names Morse spelled right, and the apps you dictated into most this week.

Select a row, press ↑ or ↓ to move, then press ⌘C or Return to copy.
In **Assistant**, this copies the answer if available. Right-click for **Copy question**.
When you dictate or ask a question, the dot beside Morse’s face opens into seven
bars that follow your voice. When Morse speaks, three smaller bars inside a
chat bubble follow the reply. The rim lights up blue unless you use
**Reduce transparency** or **Increase contrast**.
In hands-free mode, hover to reveal **Finish**.
Click the pill or tap your shortcut again to finish.
While Morse is answering, Esc stops the answer and ends its conversation.

## Providers and cleanup

**Choose models.** Open Settings and choose **Speech to text**, **Cleanup** or
**Assistant** to see models for that task (**Voice** shows once there's more than one voice). To set several at once,
choose **Use defaults**, pick a provider and uncheck any changes you
don’t want. You can review the old and new models before you apply them.
Connecting a provider or downloading a model leaves your choices alone.

**Local** is always available. You can download speech models, voices and a
text model here, or next to the task that uses them. Apple Intelligence handles
cleanup where macOS makes it available. Gemma 4 E2B (about 3.6 GB) handles cleanup
and spoken questions without screen access. Neither needs Ollama or LM Studio. If cleanup
or the assistant still uses Qwen3 1.7B from an earlier Morse, Morse downloads Gemma 4 E2B in
the background when it starts, keeps using Qwen3 until E2B opens, then deletes Qwen3. A
failed download tries again at the next two launches; cancel it in Local models and it
won't start by itself again. Either way, Local models can still download it. If neither
uses Qwen3, Morse deletes it once.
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
**Settings → Assistant** says that it is no longer supported, so you choose what's next.

With Assistant on and at least two assistants configured, click the Morse menu bar
icon and use **Assistant** below recent dictations to switch. The row is disabled
while Morse listens, processes a recording or speaks. Changing the assistant ends
the current conversation. Morse asks before changing accounts or sharing more context.

**Cleanup (optional, off by default).** In **Settings → Cleanup**, choose a
local model, ChatGPT, or a connected provider. You can use an
API key for OpenAI, Anthropic, OpenRouter, Google Gemini or Groq, or connect a
server that speaks OpenAI’s API. Morse sends only the current text when it needs
cleanup. It skips private dictations.
If the reply is slow or changes a number or a negation like “without”, Morse falls
back to the text from before cleanup. In code apps it also checks the spelling and
order of flags, paths and identifiers such as `--dry-run`, `AppModel.swift` and `API_KEY`.
A direct correction like “Old.swift, no, New.swift” can keep just the replacement.

**Choose an assistant model (optional, off by default).** From **Assistant** or **Settings → Assistant**,
pick a model under Local or a connected provider. OpenAI API and Anthropic API can
use the same keys as cleanup. You can also connect a server running on your Mac.
Changing the assistant model or account ends the conversation. Voice and dictation
cleanup keep their own settings.

**Use your ChatGPT plan without an API key.** Open **Settings → Cleanup**, click
**Continue with ChatGPT** and approve plan access in your browser. Choose one of
your account’s models. To use the plan for answers too, choose
**Use defaults → ChatGPT**. Speech recognition and voice stay as they are.

Morse keeps a separate sign-in. Cleanup sends one transcript at a time with
storage off, outside your ChatGPT and Codex conversations. It uses the selected
plan or credits and never falls back to a paid API key. If Morse pauses at a
limit, Settings says **Usage limit reached**: check **Manage usage** and choose
**Resume** once you have usage available.
You can add another workspace with **Add provider…**. Signing out clears that
account’s tokens from Morse and leaves the ChatGPT app and Codex signed in.

## Ask about the screen

**Ask about the screen.** With a provider that supports the screen, press ⌥⇧Space and ask.
⌥Space starts dictation. Change either shortcut
in its tab or **Settings → Shortcuts**. Morse reads the text of the window in front, sends it with your
question, and speaks the answer as it streams in. While it talks, it can point at what it's
talking about: a ring, an arrow, a highlight or a short note drawn over the real window, each
appearing as the sentence about it starts. Marks usually fade 3 seconds after Morse stops. The model
names what it's pointing at ("the Export button", "Permission denied") and Morse finds it
itself, in what Accessibility lists and in text it reads off the picture on your Mac; if
it can't be sure, it draws nothing. The marks never take a click or a key, and they're
never drawn near a password field. ⌥⇧Space stops
it and listens for your next question. Esc stops an answer and ends its conversation.

**Point while you ask.** Select a line of text or hold ⌥⇧Space and trace a circle with
the mouse while you ask “Why is this total $52?” You can also rest the pointer on a
control. A circle takes priority over selected text, then Morse tries the pointer. For
a chart or a paused video, turn on **Also send a picture of the window**. Morse marks
the copy it sends to your assistant. The mouse trail stays on your Mac.

When only the picture changes, a follow-up gets the new picture.

On macOS 26 and later, the voice pill uses monochrome Liquid Glass. For a solid pill,
turn on **Reduce transparency** or **Increase contrast** in System Settings →
Accessibility → Display.

Questions asked one after another are a conversation: Morse remembers the last six questions
and what you heard of its answers, in memory only, until the conversation ends. Press
⌥⇧Space within 8 seconds of an answer to follow up. Switching to another app or waiting
ends it.
The voice is Kokoro, run on your Mac (about 95 MB, downloaded once), with Apple's voice
until it's ready.
"Also send a picture of the window" adds a screenshot to each question (768 pixels on
its longest side, for a quicker answer; the full-size one is used only on your Mac, to find
things it points at); it's off
by default and asks for Screen Recording only when you turn it on. With a password field or
password manager in front, Morse reads and sends nothing. Choose **Assistant** in the sidebar
to see past questions and answers, even when the assistant is off. Copy uses the answer when available. Right-click for **Copy question**.
The gear opens Assistant settings. What was on screen is never kept.
A question asked hands-free (⌥⇧Space tapped) ends after a 2-second pause, or when you tap
⌥⇧Space again. Once you press ⌥⇧Space, Morse reads the screen and opens the connection to
your cloud brain while you're still talking, and it starts speaking at the answer's first
comma. Ask answers and points; it doesn't open apps, search the web or type into another app.

**Decision model.** Morse has a decision model (None, OpenAI or On this Mac; its setting is
hidden until something uses it). It's for the computer-use agent being rebuilt, which will ask
itself quick checks as it acts: was that said to me, which thing did "this" mean, did the last
step work, is the next one risky, has the plan gone stale. So far only `just do` asks it one, of
OpenAI: is the next step risky. Morse's own rules answer
first, from what Accessibility shows; a label like Send, Delete or Buy, or a password field, is
always risky, and no model can clear that. A check the rules can't settle goes to the decision
model, if you picked one: OpenAI uses the OpenAI API key saved under Providers; On this Mac
runs Perplexity's open Decider Flash on your Mac, with no key, after a one-time download
(9.1 GB, also under Settings → Local models). With None, or when the model refuses, takes over
3 seconds or answers badly, Morse asks you. `just decide-eval`
scores the rules and the model on a labelled set (`evals/decisions/`).

## Control Mac

Hold **⌃⇧Space** to speak a command or tap it to type. You can also choose
**Control Mac…** in the menu bar and click the microphone. Click the coral
square to finish speaking and use your command. Recording ends after
30 seconds. Change the shortcut in **Settings → Shortcuts**. Dictation and Ask
can't start Control.

Try **“Turn on Line Numbers then turn on Wrap Lines”** in an editor with
those settings. Morse starts routine steps immediately. He checks each
switch before moving on. If several controls match, pick a number. If the
app can't confirm the result, check it yourself before choosing **Continue**.

While Morse works, **■ Stop** cancels the task and leaves the bar ready for
another command. The **×** on the left and **Esc** always close
Control. They discard a recording or cancel any work still pending. Taking
over in another app also closes Control. Neither button can undo an action
already sent.

If you see a preview, check the target and click **Run** or
press **⌘Return** to approve that step. Use the pencil to change the request.

| Try saying | What happens |
|---|---|
| “Open Notes” | Switch to the installed app. |
| “Show me where to turn on Wrap Lines” | Point to the switch. Say “Do it” or click **Review** for a preview. |
| “Show controls” | Choose a numbered control by voice, key or click. Use the arrows for more. |
| “Focus Search then type winter coats” | Focus the named field and insert a single line. Morse asks before replacing selected text. |
| “Choose Large from Size” | Select Large in a named pop-up menu with Cua. A text field called Size stays untouched. |
| “Scroll down” or “New tab” | Send a scroll or shortcut. The app decides how to handle it. |
| “Right click Inbox” or “Move this window to the left half” | Use Cua Driver for the context menu or window layout. |
| “Drag Apricot to Basket” | Find both labels in the same window and use Cua to drag between them. This needs a window picture. |

Morse checks the app, window and target again before acting. Moving the
insertion point invalidates a typing approval. For recognizable sensitive
actions like sending, buying, deleting or changing an account, Morse leaves
the final click to you. Apps don't always expose clear names or report the
result of an action. Check what you're approving.

**While Control is open**, Morse rests by the pointer and moves beside the
current target. His dot stretches into three coral strokes while listening.
A glint means he found a control. The smile and heart signal a known result.
The command bar shrinks while he works. With VoiceOver, the full bar stays
in one place. Reduce Motion keeps the shapes still. On macOS 26 and later
the bar uses Liquid Glass, with a solid background for Reduce Transparency
or Increase Contrast.

**On this Mac.** Control uses local speech and the bundled
[Cua Driver](https://cua.ai/docs/cua-driver) to operate the front window.
Allow Accessibility so Morse can check the window, the focused field and
any selected text before typing. Cua runs locally and can read the target
window’s Accessibility tree, including text. It needs no separate installation,
account or CUDA.

Building from source? Run `just prepare-cua` before you build to enable Control.
Morse checks the helper before reading a window for a command and again
before starting the helper. You can still dictate and use Ask if that check
fails. The install and release recipes prepare the helper automatically.

**Window pictures.** If a control is drawn without an accessible label,
choose **Look** or enable window pictures from the bar's menu. If a planner
is available, **Use labels instead** shows the options without taking a picture.
Morse needs Screen Recording permission to read the active window. It checks the
picture on this Mac, including matching text with Vision. A visual step can
take a fresh picture before acting. Closing Control clears the session choice.
Morse skips recognized private apps and password fields. It doesn't keep
a Control history. Resting by the pointer doesn't use the microphone or camera
or take pictures.

**Optional help.** Morse previews every step a model suggests. Apple Intelligence
can suggest a step on supported Macs from the bar's app menu.
If a command doesn't match and a compatible assistant
is selected, **Share & plan** shares your task, the app name, available control
labels, roles and states, and prior steps for this task. Names may be private.
The assistant gets no audio, field values or picture by default. If pictures
are enabled in Assistant settings, **Include a picture
of this window** also shares the window, including any visible text. The
checkbox starts off for each request. **Run & plan** approves a step and
requests another observation after it succeeds. **Next & plan** confirms a
result the app couldn't verify. A new picture for a follow-up requires one
of these choices. Your provider's charges and retention rules can apply.

## Privacy

Morse transcribes audio on your Mac. You choose whether to send text to
cleanup or the assistant. Morse listens while you hold the key,
tap to record or use the Control microphone, and your
voice is never kept. The dictation key always dictates: what you say with it is pasted, never
sent to the assistant, even when it sounds like a question. Only the assistant's key asks.

Dictation and Assistant share one local history of up to 500 entries from the last 7 days.
Open **History options** (•••, beside the page title) on either page to turn off saving and keep only this
session in memory. **Clear all Morse history…** clears both pages, including entries hidden by
an app filter. These controls only affect Morse’s own history.
For the numbers beside Dictation, Morse also keeps a small file of daily counts
(`totals.json`): dates and numbers only, never what you said. It follows the same switch:
clearing history deletes it, and with saving off the numbers last only until Morse quits.
Nothing typed into a password field is
kept, and what you said never goes into logs.
In terminals, code editors and AI chat apps Morse reads the text around your cursor when you
press the key, for code names; never in a password field, and nothing of it is kept. In a
code editor it also reads which file or workspace the front window shows, to find the project.
What it pastes stays on the clipboard, so ⌘V pastes it again, marked so clipboard managers
like Raycast, Maccy and Paste don't keep it, and never sent to your other devices through
Universal Clipboard. After a private paste Morse restores the previous clipboard
on this Mac only, or clears it if it was marked as a password too. A newer copy wins.

It goes online for these, and nothing else:
- Downloading models: the speech models, Gemma 4 E2B (by itself if cleanup or the assistant
  still uses Qwen3, which it replaces), the Kokoro voice and the decision model
  (Perplexity's Decider Flash), each from a fixed version on Hugging Face, checked against
  hashes built into Morse.
- Cleanup sends text only to the provider you picked. Local cleanup stays on your Mac.
- In [Control](#control-mac), **Share & plan** lets the selected assistant see your
  task, app name, offered controls and previous steps. Sharing a window picture
  requires a separate choice.
- Loading cloud models sends your credential to the chosen provider, with no question or screen.
  Opening Cleanup, Assistant or the defaults review can load the signed-in ChatGPT
  account’s model list, as can the launch that moves a Codex assistant to ChatGPT (and the
  next two, if the list didn’t load). Morse also contacts OpenAI to sign in to ChatGPT, renew that sign-in
  and sign out.
  The browser returns to a temporary address on this Mac. Credentials stay in Keychain.
- With OpenAI, ChatGPT or Anthropic, your question
  and the window's text, including the selected target, plus the picture if you
  allowed it, go to that provider. Follow-ups include earlier questions
  and answers as text, never earlier screens.
- With an OpenAI or Anthropic API key, once Morse knows a question is coming (the assistant
  key), one empty request to that provider's address opens the
  connection early. It carries no key, question, screen or cookie, and goes even if you
  then don't ask.
- `just do`, a developer command for the computer-use agent that's not in the app yet, sends
  the task, a picture of the whole display (password managers and Morse's own windows left
  out), the names of the app it works in and the app in front, the controls of the app it
  works in (their names, values and places; a password field's place only, never its name or
  contents) and the steps it planned so far to the planner you pick: OpenAI or Anthropic
  with your API key, or your ChatGPT plan, once per planning turn, only while it runs. It
  sends nothing when, before or after the picture, the app in front or the one it works in
  has a password field focused, holds secure typing or is a password manager, or when secure
  typing is on and Morse can't tell which app holds it. A dry run clicks and types nothing;
  `--live` and `--drive` carry the steps out. With `OPENAI_API_KEY` set, a step that could
  commit something (a click, drag or press, keys or typing outside a text field, a typed
  return) that Morse's own rules can't judge first sends OpenAI Decisions the step, the name,
  role and window title of what it acts on, and the same picture; a step the rules already
  flag counts down without asking. Without the key, such a step counts down unless it clicks,
  presses or drops onto a control whose name the rules can read. Nothing
  about a password manager's or Morse's own windows is sent. It keeps only step timings on
  your Mac.
- The decision model, once its setting is back (it's hidden until the agent uses it; None by default):
  when Morse's own rules can't decide a check, that model gets the question (with its choices,
  which can be labels on screen), the window's picture, the step and any structured state the
  step carries, while the check runs. Nothing goes to it otherwise, and with None or On this
  Mac nothing goes at all. Its key (your OpenAI API key, saved under Providers) and what you
  say never reach logs. Nothing in the app calls it yet (`just do` above does): the agent that
  will use it is still being rebuilt.
- A daily update check: one request for the feed on GitHub, carrying Sparkle's User-Agent
  (Morse's and Sparkle's versions) and, like any request, your IP address. No system profile,
  nothing you said, no settings. Beta checks go to `raw.githubusercontent.com` with the same
  request. Builds you make yourself never check.

You can use Morse locally without an account or subscription. Morse has no server of its own:
each of these goes straight from your Mac to that service (ADR 0085).

**Something not working?** [docs/troubleshooting.md](troubleshooting.md) covers permissions,
the microphone, and text that didn't paste.

**Updates.** Morse checks for a new version about once a day and asks before installing it.
What a check sends is in the list above.
