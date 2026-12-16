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

Open **Settings → Updates** and turn on **Get beta updates**.
If you don’t see that option, download `Morse.dmg` from the newest entry marked
**Pre-release** on the [releases page](https://github.com/minor-inventions/morse-releases/releases).
If none is listed, stay on stable until a beta is available.
Quit Morse, open the disk image and drag Morse to Applications. Choose **Replace** if asked.
Open **Settings → Updates** and turn on **Get beta updates**.
Choose **Check for Updates…** in the menu bar to check right away. Turning beta updates off keeps your
current build until a newer stable release is available.

## Switches and shortcuts

The switch beside **Dictation** or **Assistant** controls just that feature.
Turn it off to free its shortcuts for other apps. Morse keeps the keys, model
choices and history. Turning Dictation off also hides the idle recording pill.
Turning Assistant off ends the conversation and stops wake-word listening.

Click the keys below either title and press the shortcut you want. Press Esc
to keep the old shortcut. Use ⌃, ⌥ or ⌘ with a key, or press a modifier on
its own. You can do this while the feature is off. The arrow on the key opens
suggested shortcuts. Choose **Hold and tap settings…** to use the same key
for both gestures or a different one for each. If a saved key is now taken,
Morse leaves that field empty so you can choose a replacement.
**Settings → Shortcuts** has both editors and the Control Mac shortcut.

If you paused an assistant that uses Codex or Claude Code, the Assistant tab
checks that app’s sign-in on this Mac before you resume. If Morse can’t confirm
the account, choose the model again in Settings.

The first time you turn Assistant on, choose a model. If the saved model is
still available, you can turn Assistant back on with the same switch. Morse
asks you to review a required voice download or wake-word listening first.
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
app identifier. Widen the window to see your totals for the last seven days.

Select a row, press ↑ or ↓ to move, then press ⌘C or Return to copy.
In **Assistant**, this copies the answer if available. Right-click for **Copy question**.
When you dictate or ask a question, the dot beside Morse’s face opens into seven
bars that follow your voice. When Morse speaks, three smaller bars inside a
chat bubble follow the reply. The rim lights up blue unless you use
**Reduce transparency** or **Increase contrast**.
In hands-free mode, hover to reveal **Finish**.
Click the pill or tap your shortcut again to finish.
Press Esc to end the conversation.

Click the pencil (**Make Brief…**) to draft a coding brief from the selected dictation.
It separates labels you supplied, like “Goal:” and “Constraints:”.
Edit the draft and press ⌘Return to copy it. Closing discards edits. Drafting leaves
history unchanged. **Review task…** opens a separate review before anything is sent.

## Providers and cleanup

**Choose models.** Open Settings and choose **Speech to text**, **Cleanup**,
**Assistant** or **Voice** to see models for that task. To set several at once,
choose **Use defaults**, pick a provider and uncheck any changes you
don’t want. You can review the old and new models before you apply them.
Connecting a provider or downloading a model leaves your choices alone.

**Local** is always available. You can download speech models, voices and a
text model here, or next to the task that uses them. Apple Intelligence handles
cleanup where macOS makes it available. Qwen3 1.7B (about 926 MB) handles cleanup
and spoken questions without screen access. Neither needs Ollama or LM Studio.
Local cleanup can leave spoken corrections in place. If an edit drops the
replacement or rewrites the sentence, Morse keeps the original dictation.

**Connect providers.** Settings shows saved connections and checks for existing
Codex and Claude Code sign-ins on this Mac. Choose **Add provider…** for another
account, an API key or a server. Ollama and LM Studio are optional server presets.
Keys stay in Keychain. Open a provider to see which tasks would be affected by
replacing or removing a key. Morse never changes the paying account on its own.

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

**Ask Codex by voice.** Install the [Codex CLI](https://developers.openai.com/codex/cli/)
and run `codex login` in Terminal with ChatGPT. In **Settings → Assistant**, click
**Load models** under **Codex** and choose one. If Codex is missing, open
**Settings → Add provider… → Codex** and click **Check sign-in**.
This uses the CLI’s current ChatGPT plan or credits. An API-key login won’t work.
Disconnecting in Morse leaves Codex signed in.

Try “Why does pickup cost extra? Point to the line and compare both totals.”
Morse can start speaking and drawing as the answer arrives. Press Esc to stop.
Codex gets window text and recent conversation, plus a picture if you enable it.
Codex includes its global instructions. End the conversation before switching CLI accounts.
Codex can explain and draw without access to your project or action tools.

**Ask Antigravity by voice.** Install [Google’s Antigravity CLI](https://antigravity.google/docs/cli/getting-started/).
In **Settings → Add provider…**, choose **Antigravity** and click
**Check sign-in**. Morse uses the CLI’s current account. If it needs a
sign-in, click **Continue with Google** and finish in your browser. Pick a model
under **Settings → Assistant** to turn on Ask. You can keep **Voice** set to a local voice.

Press ⌥⇧Space and ask a question. Google receives the text of the question and recent
exchanges in this conversation. Each turn uses the CLI’s current account. End the
conversation before switching accounts outside Morse, or a follow-up
can send earlier exchanges to the new account. Antigravity gets no window contents
or audio and can’t use Morse’s actions. **Disconnect** turns off Ask and keeps the CLI signed in.
Antigravity can keep its own history, even if you turn off or clear Morse history.

**Ask Claude Code by voice.** [Install Claude Code](https://code.claude.com/docs/en/quickstart)
and sign in with `claude auth login` in Terminal. In **Settings → Assistant**, click
**Load models** under **Claude Code** and choose one. If Claude Code is missing,
open **Settings → Add provider… → Claude Code** and click **Check sign-in**.
Press ⌥⇧Space to ask and Esc to stop. **Disconnect** turns off Ask and leaves
Claude Code signed in. You can still choose **Anthropic** to use your API key.

Morse uses the account in Claude Code’s default profile. It starts the CLI
without your shell’s environment variables. [Usage can cost credits even with a
subscription](https://support.claude.com/en/articles/13189465-log-in-to-your-claude-account).
Each question includes recent spoken exchanges, so end the conversation before
switching accounts in Terminal. Morse sends no screen or audio to Claude Code,
disables tools and asks the CLI to skip saving the session. If your organization
requires hooks or tool servers, Morse keeps the question on your Mac.

## Ask about the screen

**Ask about the screen.** With a provider that supports the screen, press ⌥⇧Space and ask, or
say the wake phrase ("Hey Jarvis, what's on my screen?"). The wake phrase only ever asks, and
listens only while Assistant is on. ⌥Space starts dictation. Change either shortcut
in its tab or **Settings → Shortcuts**. Morse reads the text of the window in front, sends it with your
question, and speaks the answer as it streams in. While it talks, it can point at what it's
talking about: a ring, an arrow, a highlight or a short note drawn over the real window, each
appearing as the sentence about it starts. Marks usually fade 3 seconds after Morse stops. The model
names what it's pointing at ("the Export button", "Permission denied") and Morse finds it
itself, in what Accessibility lists and in text it reads off the picture on your Mac; if
it can't be sure, it draws nothing. The marks never take a click or a key, and they're
never drawn near a password field. ⌥⇧Space or the wake word stops
it and listens for your next question. Esc ends the conversation.

**Point while you ask.** Select a line of text or hold ⌥⇧Space and trace a circle with
the mouse while you ask “Why is this total $52?” You can also rest the pointer on a
control. A circle takes priority over selected text, then Morse tries the pointer. For
a chart or a paused video, turn on **Also send a picture of the window**. Morse marks
the copy it sends to your assistant. The mouse trail stays on your Mac.

Morse can mark the original and draw a comparison beside it as it talks. Try “Show
pickup and express side by side.” Use the arrows below a multi-step diagram to go
back or forward without asking the model again. When only the picture changes,
a follow-up gets the new picture.

On macOS 26 and later, the voice pill, walkthrough controls and coding review
use monochrome Liquid Glass controls. Code and test results stay on a solid background. For
solid controls too, turn on **Reduce transparency** or **Increase contrast**
in System Settings → Accessibility → Display.

**Ask for a walkthrough.** Try “Walk me through exporting this as a PDF.” Choose
**Start walkthrough** to keep the step on screen. Make the change and choose
**Check step**, or choose **Check after click** for one check after your next click
in that window. Each check looks at the window once. If Morse sees a change, your
assistant gets the new window and can give the next step or help you get back on track.
Provider charges can apply. Switching windows pauses the guide. Choose **Continue here**
to share the new window. Esc ends the guide. It also ends after five minutes idle or
20 exchanges. Keeping a step open doesn't extend microphone listening.

Questions asked one after another are a conversation: Morse remembers the last six questions
and what you heard of its answers, in memory only, until the conversation ends. With the wake
word on, the mic stays open for 8 seconds after each answer so you can follow up without
repeating the phrase. The speech bubble gives way to seven dimmed listening bars.
Say "thanks", "that's all" or "never mind" to end the conversation without a reply.
Switching to another app or waiting also ends it. With the
wake word off, press ⌥⇧Space within those 8 seconds to follow up. A board or page stays up
while the conversation lasts, and a follow-up can add to it. During a conversation Morse
takes its own voice out of what the mic hears, so the wake phrase is heard over it. With
headphones that's Apple's echo canceller (the same mic, no new permission; it also lowers
other apps' sound while Morse talks). On speakers it's LocalVQE, a 5.3 MB model run on your
Mac, downloaded the first time a conversation runs on speakers (Apple's canceller stands in
until then), and other apps' sound stays as it is.
You can also just talk
over an answer: Morse lowers its voice, and if what you said is more than "mm-hmm" it stops
and takes it as your next question ("stop" or "never mind" stop it and wait). If it was
nothing, its voice comes back up after a moment. On speakers this works only while the echo
canceller runs, and Morse ignores its own words heard back.
The voice is Kokoro, run on your Mac (about 95 MB, downloaded once), with Apple's voice
until it's ready. Under Settings → Voice you can pick Phonon instead (about 170 MB, also on your
Mac), which starts speaking sooner. Or add a Fish Audio key in **Settings → Add provider…** and choose Fish Audio under Voice. Each
sentence of the answer goes to Fish Audio as text to be spoken, in its default voice, one
of yours, or any voice ID from its library. If Fish Audio fails (a bad key, no network, out
of credit), your Mac's voice says so in one line and finishes the answer.
"Also send a picture of the window" adds a screenshot to each question (768 pixels on
its longest side, for a quicker answer; the full-size one is used only on your Mac, to find
things it points at); it's off
by default and asks for Screen Recording only when you turn it on. With a password field or
password manager in front, Morse reads and sends nothing. Choose **Assistant** in the sidebar
to see past questions and answers, even when the assistant is off. Copy uses the answer when available. Right-click for **Copy question**.
The gear opens Assistant settings. What was on screen is never kept.
A woken question doesn't wait out the 2-second pause dictation uses: a small model on your Mac
(Pipecat's Smart Turn, 8.7 MB, in the app) listens to how you finished, and if it heard a
finished question, Morse answers after half a second of quiet. A question that trails off
("and um…") still gets the full 2 seconds. Antigravity, Codex and Claude Code wait for
the finished question. Antigravity and Claude Code skip the screen. Codex receives
the front window’s text and, if enabled, a picture. For other providers, once Morse
hears "ask", it reads the screen and
opens the connection to your cloud brain while you're still talking, and it starts speaking
at the answer's first comma. The question itself goes to the brain in the pause where it was
heard finished, about 0.3 s before the turn ends; if you keep talking, that request is
cancelled and its answer thrown away, which costs a fraction of a cent on your account.

**Actions in Ask (off for now).** A cloud brain can also open an app, set a timer or search the
web when you plainly ask it to. Search uses Exa with your own key (Settings →
Add provider… → Exa) and the brain answers from the results; with no key, your browser opens the
search. It acts only once it passes Morse's evals of
requests where it must not act (`just must-not-act`). No brain has
passed yet, so actions are off unless you turn on the hidden switch
(`defaults write <bundle id> assistantActions -bool YES`). Ask cannot send, buy, delete
or type into another app.

**Decision model.** With actions switched on, Settings → Assistant also has **Decision model**
(None or OpenAI). While Morse acts it asks itself quick checks: was that said to me, which
thing did "this" mean, did the last step work, is the next one risky, has the plan gone stale.
Its own rules answer first, from what Accessibility shows; a label like Send, Delete, Buy or
a password field is always risky, and no model can clear that. A check the rules can't settle
goes to the decision model, if you picked one, using the OpenAI API key saved under
Providers. With None, or when the model refuses, times out or answers badly, Morse asks you.
`just decide-eval` scores both on a labelled set (`evals/decisions/`).

## Control Mac

Hold **⌃⇧Space** to speak a command or tap it to type. You can also choose
**Control Mac…** in the menu bar and click the microphone. Click the coral
square to finish speaking and use your command. Recording ends after
30 seconds. Change the shortcut in **Settings → Shortcuts**. Dictation, Ask and
the wake word can't start Control.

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

Control design and privacy

## Coding review

**Review a coding task.** Ask a screen-aware assistant to plan a change,
then choose **Review coding task…**. You can also select a past answer in **Assistant**
or choose **Make Brief… → Review task…** on a dictation.

1. Edit the brief. You can dictate into it with ⌥Space. Try “Keep express shipping.
   Only fix pickup.” Choose a trusted project, one source file to change and up to
   three read-only files such as tests. Click a filename to inspect what will be sent.
2. Add any preferences or project notes. **Remember on this Mac** saves them for
   future briefs. Personal notes appear in every project, project notes only in that
   folder. Clear a field and save again to remove it, or use **Forget all saved notes…**
   in the notes menu. Clearing history leaves saved notes alone.
3. In **Tests**, run the displayed command once to get a baseline. Choose
   **Claude Code** or **Codex**, click **Check sign-in**, pick a model and check the brief, notes and files for secrets.
   **Send to Codex** or **Send to Claude Code** sends those items through the installed CLI. Its account
   and usage charges apply. This leaves your usual Ask model alone.
4. Review the changes before choosing **Apply to file**. Run the tests again.
   Morse flags new Swift test failures, even if the count stays the same. Click the
   location to see the line in a file you picked. **Read result** uses your Mac’s
   voice. **Add failures to brief** lets you review diagnostics before sharing them.
   **Undo edit** works until you start the next edit or close the window, provided
   the file still matches.

Tests run project code with your permissions. Morse offers `just test` for a project
with a justfile and `just` installed, or Swift tests for a Swift package. It asks
before each run. The brief, code and results stay out of Morse history. Ordinary
dictations and spoken questions follow your history setting.

## Privacy

Morse transcribes audio on your Mac. You choose whether to send text to
cleanup, the assistant, a cloud voice or web search. Morse listens while you hold the key,
tap to record or use the Control microphone, and your
voice is never kept. The dictation key always dictates: what you say with it is pasted, never
sent to the assistant, even when it sounds like a question. Only the assistant's key or the
wake word asks. The wake word is the exception. It's still in testing: its setting
shows only after `defaults write fyi.savi.morse wakeWordTesting -bool YES` and a relaunch,
it's off until you turn it on, and it listens only while a brain is picked. While it's on,
the mic stays open and macOS shows its orange dot the whole time, and until you say the
phrase Morse holds only the last 3 seconds, in memory, overwritten as it goes.
A woken question starts from 1.5
seconds back so the phrase is caught whole; the phrase and anything before it are cut from
the question, unless the phrase was misheard.

Dictation and Assistant share one local history of up to 500 entries from the last 7 days.
Open **History options** (•••, beside the page title) on either page to turn off saving and keep only this
session in memory. **Clear all Morse history…** clears both pages, including entries hidden by
an app filter. These controls only affect Morse’s own history.
While saving is on, the assistant's timings
(how long each step of an answer took, never the words) are kept beside it for `just
turn-times`, and go when you clear it. Nothing typed into a password field is
kept, and what you said never goes into logs.
In terminals, code editors and AI chat apps Morse reads the text around your cursor when you
press the key, for code names; never in a password field, and nothing of it is kept. In a
code editor it also reads which file or workspace the front window shows, to find the project.
What it pastes stays on the clipboard, so ⌘V pastes it again, marked so clipboard managers
like Raycast, Maccy and Paste don't keep it, and never sent to your other devices through
Universal Clipboard. After a private paste Morse restores the previous clipboard
on this Mac only, or clears it if it was marked as a password too. A newer copy wins.

It goes online for these, and nothing else:
- Downloading models: the speech models, Qwen3, the voices (Kokoro, Phonon) and the echo canceller
  for speakers (LocalVQE), each from a fixed version on Hugging Face, checked against hashes
  built into Morse.
- Cleanup sends text only to the provider you picked. Local cleanup stays on your Mac.
- In [Control](#control-mac), **Share & plan** lets the selected assistant see your
  task, app name, offered controls and previous steps. Sharing a window picture
  requires a separate choice.
- Loading cloud models sends your credential to the chosen provider, with no question or screen.
  Opening Cleanup, Assistant or the defaults review can load the signed-in ChatGPT
  account’s model list. Morse also contacts OpenAI to sign in to ChatGPT, renew that sign-in
  and sign out.
  The browser returns to a temporary address on this Mac. Credentials stay in Keychain.
- With OpenAI, ChatGPT or Anthropic, your question or requested walkthrough check
  and the window's text, including the selected target, plus the picture if you
  allowed it, go to that provider. Follow-ups include earlier questions
  and answers as text, never earlier screens. A woken question can go out in a pause before
  you've finished, so the answer starts sooner; if you keep talking, Morse drops it and sends
  the whole question. Installed agents never get these early guesses. To turn it off:
  `defaults write fyi.savi.morse assistantEarlyQuestions -bool NO`.
- With an OpenAI or Anthropic API key, once Morse knows a question is coming (the assistant
  key, or the wake phrase heard), one empty request to that provider's address opens the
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
  typing is on and Morse can't tell which app holds it. It clicks and types nothing, and
  keeps only step timings on your Mac.
- With Codex, the CLI checks your ChatGPT login and lists models. OpenAI gets the
  same question and window context as above. A separate coding request shares
  the brief, notes and selected files when you click Send. The CLI also includes
  its global instructions for both kinds of request.
- With Antigravity, the installed CLI handles Google sign-in, lists models and sends
  the spoken conversation as text. Its account, usage limits and history apply.
- With Claude Code, the installed CLI lists models and sends the spoken conversation
  as text. A separate coding request sends the brief, notes and chosen source files
  when you click Send. Its account, billing and data policies apply.
- The answer's text to Fish Audio, if you picked it as the voice.
- A web search to Exa, only with actions switched on (the hidden switch above) and your Exa
  key: just the query the brain wrote, never the screen, your voice or the conversation.
- With **Decision model** set to OpenAI (Settings → Assistant, only with actions switched on)
  and your OpenAI API key: while a check runs, the step's text, the check's question, any
  structured state the step carries and the window's picture go to OpenAI's Decisions API. Only
  for checks Morse's own rules couldn't settle; nothing is kept on the Mac. None is the default,
  and then nothing goes.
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
