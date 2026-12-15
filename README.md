# Morse

Dictation for talking to AI tools on a Mac. Hold ⌥Space, say what you want, let go, and the
text lands in the app where you started if it’s still in front. Speech is
turned into text on your Mac. To ask Morse to operate the app, use
[Control Mac](#control-mac). Open source, MIT.

It's early. Where it's headed: [VISION.md](VISION.md).

## Use it

[Download Morse.dmg](https://github.com/minor-inventions/morse-releases/releases/latest/download/Morse.dmg),
open it and drag Morse to Applications. You need macOS 15 or later on Apple Silicon.

With Homebrew, run `brew install --cask minor-inventions/tap/morse`.

**Want to try the beta?** Open Morse’s menu bar icon and turn on **Get beta updates**.
If you don’t see that option, download `Morse.dmg` from the newest entry marked
**Pre-release** on the [releases page](https://github.com/minor-inventions/morse-releases/releases).
If none is listed, stay on stable until a beta is available.
Quit Morse, open the disk image and drag Morse to Applications. Choose **Replace** if asked.
Open Morse and turn on **Get beta updates**.
Choose **Check for Updates…** to check right away. Turning beta updates off keeps your
current build until a newer stable release is available.

Look for Morse’s two eyes on a warm paper square in Finder. The same face appears in
the menu bar. The dot beside it changes to sound bars while Morse listens, three dots
while it works, and `!` when something goes wrong. A pill at the bottom of the screen
shows what Morse is doing even in full-screen apps. On first launch Morse
downloads its speech model (Parakeet Clean, about 440 MB) and walks you through setup.
Choose **Open Morse** from the menu bar for Home (your keys, your history and your last 7 days in numbers), Assistant and Dictionary.
Can’t see Morse in the menu bar? If the notch hides the icon, open Morse
again from Applications or Spotlight and the same window comes up.
**Settings…** (⌘,, in the menu bar or the window's sidebar) opens its own window with Shortcuts, Speech recognition,
Cleanup, Assistant and Providers.

Settings → Speech recognition also offers Cohere Nano, which keeps up better when you talk fast
and mishears fewer code words. It downloads (about 570 MB) only if you pick it, and runs on
this Mac like Parakeet. Parakeet Ultra is there too, on trial: English with the same files as
Parakeet Multilingual (about 630 MB), and Morse's rules for how it writes numbers.

**The key.** Hold ⌥Space and talk, then let go. Or tap it, talk hands-free, and tap again
to finish. Settings → Shortcuts lets you use separate keys for hold and tap, or a modifier
on its own like Right ⌥ or 🌐 Fn. After a second of holding that modifier, a mouse click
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
[How Morse uses nearby names](docs/adr/0017-code-words-get-written-the-way-they-re-spelled-b.md).

**Browse dictations.** Open **Home** to see dictations grouped by day. Choose
**Filter by app** beside Home to see one app’s dictations. The menu shows the
selected app. Choose **All apps** to see everything again, including dictations
with no app identifier.

Select a row, press ↑ or ↓ to move, then press ⌘C or Return to copy.
In **Assistant**, this copies the answer if available. Right-click for **Copy question**.
The same seven bars follow your voice as you talk and Morse’s voice as it answers.
One dot sits on the left whether you dictate, use the Ask shortcut or say “Hey Jarvis.”
When Morse answers, the dot moves to the right.
Only Morse’s voice lights the rim. In hands-free mode, hover to reveal **Finish**.
Click the pill or tap your shortcut again to finish.
Press Esc to end the conversation.

Click the pencil (**Make Brief…**) to draft a coding brief from the selected dictation.
It separates labels you supplied, like “Goal:” and “Constraints:”.
Edit the draft and press ⌘Return to copy it. Closing discards edits. Drafting leaves
history unchanged. **Review task…** opens a separate review before anything is sent.

**Connect providers.** In **Settings → Providers**, use **Add connection…** to save
an API key or check an installed agent’s login. You can keep several connections at
once. Opening the page doesn’t contact a provider. “Key saved” means the key is in
Keychain. Click **Check sign-in** to ask an installed agent about its current login.

Under **Defaults**, choose Assistant, Cleanup and Voice independently. Adding a
connection leaves those choices alone. Open a connection to see which tasks share
its key before replacing or removing it. Morse never switches to a different paying
account on its own. Speech recognition runs on your Mac.

With Assistant on and at least two assistants configured, click the Morse menu bar
icon and use **Assistant** below recent dictations to switch. The row is disabled
while Morse listens, processes a recording or speaks. Changing the assistant ends
the current conversation. Morse asks before changing accounts or sharing more context.

**Cleanup (optional, off by default).** In Settings → Cleanup, “Clean up what I say”
lets a model fix grammar and cut repeats. In **Providers → Cleanup**, pick Anthropic,
OpenAI, OpenRouter, Google Gemini, Groq, Ollama or LM Studio on your Mac, or a server that speaks OpenAI’s API.
Morse sends only the current text when it needs cleanup. It skips private dictations.
If the reply is slow or changes a number or a negation like “without”, Morse falls
back to the text from before cleanup. In code apps it also checks the spelling and
order of flags, paths and identifiers such as `--dry-run`, `AppModel.swift` and `API_KEY`.
A direct correction like “Old.swift, no, New.swift” can keep just the replacement
([proposed extension to ADR 0005](docs/adr/0049-starter-phrases-and-cleanup.md)).

**Choose an assistant model (optional, off by default).** In **Providers → Assistant**,
choose OpenAI API or Anthropic API with the same key cleanup uses, or a server on your Mac
that speaks OpenAI's API, such as `mlx_vlm.server` running Qwen3-VL-4B. Enter a model ID
or click **Load models** to ask the provider for its list. Changing the model or account
in Morse ends the conversation. Voice and dictation cleanup keep their own settings.

**Ask Codex by voice.** Install the [Codex CLI](https://developers.openai.com/codex/cli/)
and run `codex login` in Terminal with ChatGPT. In **Providers → Add connection…**
choose **Codex**, click **Check sign-in**, then pick a model in **Defaults → Assistant**.
This uses the CLI’s current ChatGPT plan or credits. An API-key login won’t work.
Disconnecting in Morse leaves Codex signed in.

Try “Why does pickup cost extra? Point to the line and compare both totals.”
Morse can start speaking and drawing as the answer arrives. Press Esc to stop.
Codex gets window text and recent conversation, plus a picture if you enable it.
Codex includes its global instructions. End the conversation before switching CLI accounts.
Codex can explain and draw without access to your project or action tools.
[How Morse runs Codex](docs/adr/0058-stream-codex-answers-and-review-edits-on-the-mac.md).

**Ask Antigravity by voice.** Install [Google’s Antigravity CLI](https://antigravity.google/docs/cli/getting-started/).
In **Providers → Add connection…**, choose **Antigravity** and click
**Check sign-in**. Morse uses the CLI’s current account. If it needs a
sign-in, click **Continue with Google** and finish in your browser. Pick a model
under **Defaults → Assistant** to turn on Ask. You can keep **Voice** set to **On this Mac**.

Press ⌥⇧Space and ask a question. Google receives the text of the question and recent
exchanges in this conversation. Each turn uses the CLI’s current account. End the
conversation before switching accounts outside Morse, or a follow-up
can send earlier exchanges to the new account. Antigravity gets no window contents
or audio and can’t use Morse’s actions. **Disconnect** turns off Ask and keeps the CLI signed in.
Antigravity can keep its own history, even if you turn off or clear Morse history.
[How the CLI works with Morse](docs/adr/0053-ask-an-installed-antigravity-agent-by-voice.md).

**Ask Claude Code by voice.** [Install Claude Code](https://code.claude.com/docs/en/quickstart)
and sign in with `claude auth login` in Terminal. In **Providers → Add connection…**, choose
**Claude Code**, click **Check sign-in** and pick a model under **Defaults → Assistant**.
Press ⌥⇧Space to ask and Esc to stop. **Disconnect** turns off Ask and leaves
Claude Code signed in. You can still choose **Anthropic** to use your API key.

Morse uses the account in Claude Code’s default profile. It starts the CLI
without your shell’s environment variables. [Usage can cost credits even with a
subscription](https://support.claude.com/en/articles/13189465-log-in-to-your-claude-account).
Each question includes recent spoken exchanges, so end the conversation before
switching accounts in Terminal. Morse sends no screen or audio to Claude Code,
disables tools and asks the CLI to skip saving the session. If your organization
requires hooks or tool servers, Morse keeps the question on your Mac.
[How Morse runs Claude Code](docs/adr/0054-ask-the-installed-claude-code-agent-by-voice.md).

**ChatGPT plans in development builds.** Choose ChatGPT in **Providers → Add connection…**,
click **Continue with ChatGPT** and approve plan access in your browser. Click **Load models**
and pick a model under **Defaults → Assistant**. Use **Add connection…** to add
another workspace and **Assistant** to switch accounts. Requests use the chosen plan or credits and never fall back to a paid API
key. If Morse pauses at a limit, check **Manage usage** and click **Resume** when
you have usage available again. If your workspace denies plan access, choose a
different account or sign in again after access changes. Sign out to clear that account’s
tokens from the Mac. The account stays in the menu for signing in again.
[How Morse handles credentials](docs/adr/0052-choose-an-assistant-model-by-connection-and-mode.md).

**Ask about the screen.** With a provider that supports the screen, press ⌥⇧Space and ask, or
say the wake phrase ("Hey Jarvis, what's on my screen?"). The wake phrase only ever asks, and
listens only while a brain is picked; ⌥Space only ever dictates. Both keys can be changed in
Settings → Shortcuts ([ADR 0037](docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md)). Morse reads the text of the window in front, sends it with your
question, and speaks the answer as it streams in. While it talks, it can point at what it's
talking about: a ring, an arrow, a highlight or a short note drawn over the real window, each
appearing as the sentence about it starts. Marks usually fade 3 seconds after Morse stops. The model
names what it's pointing at ("the Export button", "Permission denied") and Morse finds it
itself, in what Accessibility lists and in text it reads off the picture on your Mac; if
it can't be sure, it draws nothing. The marks never take a click or a key, and they're
never drawn near a password field
([ADR 0028](docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md),
[0032](docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md)). ⌥⇧Space or the wake word stops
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
word on, the mic stays open for 8 seconds after each answer (the pill keeps its shape, with
the voice bars dimmed), so you can follow up without the phrase; "thanks", "that's all" or
"never mind" ends it with no reply, and so does switching to another app or waiting. With the
wake word off, press ⌥⇧Space within those 8 seconds to follow up. A board or page stays up
while the conversation lasts, and a follow-up can add to it. During a conversation Morse
takes its own voice out of what the mic hears, so the wake phrase is heard over it. With
headphones that's Apple's echo canceller (the same mic, no new permission; it also lowers
other apps' sound while Morse talks). On speakers it's LocalVQE, a 5.3 MB model run on your
Mac, downloaded the first time a conversation runs on speakers (Apple's canceller stands in
until then), and other apps' sound stays as it is
([ADR 0044](docs/adr/0044-morse-cancels-its-own-echo-with-an-on-mac-model.md)). You can also just talk
over an answer: Morse lowers its voice, and if what you said is more than "mm-hmm" it stops
and takes it as your next question ("stop" or "never mind" stop it and wait). If it was
nothing, its voice comes back up after a moment. On speakers this works only while the echo
canceller runs, and Morse ignores its own words heard back
([ADR 0040](docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md)). The voice is Kokoro, run on your Mac (about 95 MB, downloaded once), with Apple's voice
until it's ready. Under Providers → Voice you can pick Phonon instead (about 170 MB, also on your
Mac), which starts speaking sooner. Or add a Fish Audio key in Providers and pick Fish Audio under Voice. Each
sentence of the answer goes to Fish Audio as text to be spoken, in its default voice, one
of yours, or any voice ID from its library. If Fish Audio fails (a bad key, no network, out
of credit), your Mac's voice says so in one line and finishes the answer
([ADR 0033](docs/adr/0033-cloud-voices-the-user-opts-into-with-their-own-k.md)). "Also send a picture of the window" adds a screenshot to each question (768 pixels on
its longest side, for a quicker answer; the full-size one is used only on your Mac, to find
things it points at); it's off
by default and asks for Screen Recording only when you turn it on. With a password field or
password manager in front, Morse reads and sends nothing. Choose **Assistant** in the sidebar
to see past questions and answers, even when the assistant is off. Copy uses the answer when available. Right-click for **Copy question**.
The gear opens Assistant settings. What was on screen is never kept
([ADR 0023](docs/adr/0023-the-assistant-is-a-chain-of-replaceable-stages-i.md)–[0027](docs/adr/0027-morse-speaks-answers-through-a-replaceable-voice.md)).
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
cancelled and its answer thrown away, which costs a fraction of a cent on your account
([ADR 0035](docs/adr/0035-a-woken-turn-ends-when-an-on-mac-model-hears-the.md)).

**Actions in Ask (off for now).** A cloud brain can also open an app, set a timer or search the
web when you plainly ask it to. Search uses Exa with your own key (Settings → Providers →
Add connection… → Exa) and the brain answers from the results; with no key, your browser opens the
search. It acts only once it passes Morse's evals of
requests where it must not act (`just must-not-act`,
[ADR 0043](docs/adr/0043-the-assistant-s-first-actions-open-an-app-set-a.md)). No brain has
passed yet, so actions are off unless you turn on the hidden switch
(`defaults write <bundle id> assistantActions -bool YES`). Ask cannot send, buy, delete
or type into another app.

### Control Mac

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

[Control design and privacy](docs/adr/0069-morse-control-acts-in-a-visible-session.md)

### Coding review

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

### Privacy

Morse transcribes audio on your Mac. You choose whether to send text to
cleanup, the assistant, a cloud voice or web search. Morse listens while you hold the key,
tap to record or use the Control microphone, and your
voice is never kept. The wake word is the exception. It's still in testing: its setting
shows only after `defaults write fyi.savi.morse wakeWordTesting -bool YES` and a relaunch,
it's off until you turn it on, and it listens only while a brain is picked. While it's on,
the mic stays open and macOS shows its orange dot the whole time, and until you say the
phrase Morse holds only the last 3 seconds, in memory, overwritten as it goes
([ADR 0020](docs/adr/0020-wake-word-in-the-app.md)). A woken question starts from 1.5
seconds back so the phrase is caught whole; the phrase and anything before it are cut from
the question, unless the phrase was misheard
([ADR 0037](docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md)).

Home and Assistant share one local history of up to 500 entries from the last 7 days.
Open **History options** (•••, beside the page title) on either page to turn off saving and keep only this
session in memory. **Clear all Morse history…** clears both pages, including entries hidden by
an app filter. These controls only affect Morse’s own history.
While saving is on, the assistant's timings
(how long each step of an answer took, never the words) are kept beside it for `just
turn-times`, and go when you clear it ([ADR 0046](docs/adr/0046-the-assistant-s-turn-timings-are-kept-on-the-mac.md)). Nothing typed into a password field is
kept, and what you said never goes into logs ([ADR 0013](docs/adr/0013-local-history.md)).
In terminals, code editors and AI chat apps Morse reads the text around your cursor when you
press the key, for code names; never in a password field, and nothing of it is kept. In a
code editor it also reads which file or workspace the front window shows, to find the project
([ADR 0045](docs/adr/0045-code-editors-give-the-project-of-the-file-their.md)).
What it pastes stays on the clipboard, so ⌘V pastes it again, marked so clipboard managers
like Raycast, Maccy and Paste don't keep it, and never sent to your other devices through
Universal Clipboard. After a private paste Morse restores the previous clipboard
on this Mac only, or clears it if it was marked as a password too. A newer copy wins.

It goes online for these, and nothing else:
- Downloading models: the speech models, the voices (Kokoro, Phonon) and the echo canceller
  for speakers (LocalVQE), each from a fixed version on Hugging Face, checked against hashes
  built into Morse ([ADR 0014](docs/adr/0014-pinned-model-downloads.md)).
- Cleanup, if you turn it on: text only, to the provider you picked.
- In [Control](#control-mac), **Share & plan** lets the selected assistant see your
  task, app name, offered controls and previous steps. Sharing a window picture
  requires a separate choice.
- Loading cloud models sends your credential to the chosen provider, with no question or screen.
  Development builds also contact OpenAI to sign in, renew access and sign out of ChatGPT.
  The browser returns to a temporary address on this Mac. Credentials stay in Keychain.
- With OpenAI, ChatGPT or Anthropic, your question or requested walkthrough check
  and the window's text, including the selected target, plus the picture if you
  allowed it, go to that provider. Follow-ups include earlier questions
  and answers as text, never earlier screens.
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
- A daily update check.

You can use Morse locally without an account or subscription. The decisions behind each network call are in
[docs/adr](docs/adr/).

**Something not working?** [docs/troubleshooting.md](docs/troubleshooting.md) covers permissions,
the microphone, and text that didn't paste.

**Updates.** Morse checks for a new version about once a day and asks before installing it.
Beta checks go to `raw.githubusercontent.com` with the same request data.
See [what an update check sends](docs/adr/0010-update-checks.md).

## Build it

You need macOS 15 or later on Apple Silicon, Xcode 27.1 or later, and:

```bash
brew install xcodegen just
```

```bash
xcodebuild -downloadComponent MetalToolchain
```

The second is Apple's Metal compiler (about 840 MB), which builds the GPU code Cohere Nano
runs on (MLX).

```bash
just setup
just run
```

`just setup` turns on a git hook that runs the signed `just check` before every push.
The check takes the whole Mac for a while, so it runs at background priority, or on
another Mac of yours if you have one ([docs/check-host.md](docs/check-host.md)).
For a local check without an Apple Development identity, run `just check --unsigned`.
It runs the full checks, including unit tests and a Debug app build, with signing off for
that build. Use its output for compilation checks only.

`just run` generates `Morse.xcodeproj` from `project.yml`, builds a signed Debug app and
launches it. The project defaults to Savi's Apple Development team (`7V37E9XS66`). To run
your own build, set `DEVELOPMENT_TEAM` in `project.yml` to your team and use a matching
Apple Development identity. Use the same identity across builds to keep macOS Microphone
and Accessibility grants. Debug builds transcribe 2–4× slower, so for daily use run
`just install`, which puts a Release build in /Applications.

| Command | What it does |
|---|---|
| `just` | Lists every recipe |
| `just setup` | Once per clone: every `git push` runs `just check` first and stops if it fails |
| `just check-host-setup <user@host>` | Once per Mac: run `just check` on another Mac of yours over SSH, so this one stays usable. Checks that Mac has what a check needs and says what to fix ([docs/check-host.md](docs/check-host.md)) |
| `just beta` | Maintainers: build and publish a beta of `main` now on GitHub's free Xcode 27 runner, and print the run's URL ([docs/RELEASING.md](docs/RELEASING.md)) |
| `just check` | Format check, no audio files in git, no new network call without an ADR, the architecture rules (`just guards`), unit tests, signed app build, no compiler warnings. Add `--unsigned` for a local compile-only app build. Runs on your check host if you set one up, else on this Mac at background priority so it stays usable; `--local` skips the check host |
| `just test` | Unit tests for `Packages/MorseKit` |
| `just prepare-cua` | Fetch and verify Cua Driver 0.76.1 and its notices for builds in this worktree |
| `just test-control-package` | Check the helper and its notices in temporary Debug and Release bundles |
| `just test-control-visual` | Click and drag on a synthetic canvas with no accessible buttons. Requires a prepared driver and existing Accessibility and Screen Recording access for the test host. |
| `just test-control` | Try real controls in isolated native and WebKit windows. Requires `just prepare-cua` and Accessibility for the test host. |
| `just test-control-voice` / `just test-control-planner` | Test local Parakeet with synthetic speech or the on-device model with Apple Intelligence available |
| `just test-control-interface` | Exercise the Debug bar and both fixture windows after `just prepare-cua`. Prefix with `MORSE_CONTROL_SPEECH=1` to include a synthetic recording. |
| `just control-snapshots <folder>` | Render the Control bar in both appearances without starting Morse or recording your screen |
| `just checkout-demo` | Run the offline checkout example with two scripted proposals and a real temporary Swift package. Catch a new express failure, undo, then check both totals |
| `just marks-film <folder> checkout` | Film the failing test, spoken captions and side-by-side totals offscreen. Requires ffmpeg for MP4 and GIF |
| `just run` / `just install` | Debug build and launch / Release build into /Applications. One at a time per Mac: a second one waits. With a check host, `run` happens there and `install` builds there once and installs on both Macs; `--here` keeps them on this Mac |
| `just eval` | Spoken test prompts through the real pipeline: code words right, word accuracy, speed. `--model cohere-nano` for the other engine |
| `just scoreboard` | Speed and accuracy for the next release, checked against budgets. History in `docs/quality/scoreboard.md` |
| `just must-not-act` | The assistant's evals for acting: requests where it must not open, time or search anything. A brain may act only with none (ADR 0043) |
| `just speech-bench` | Compares Parakeet, other local engines and Deepgram on the eval clips. Synthetic clips use the same voice and speaking rate as `just eval`. `--cloud` measures the cloud speech providers and voices with your own keys, after showing the cost. Research only |
| `just test-e2e` | `say` speaks a prompt and Parakeet and Cohere Nano transcribe it; also checks Cohere Nano's memory and speed |
| `just live-test` | Drives the real app with recordings in place of the mic, into TextEdit or `--app <name>`. Takes over the keyboard. App results: [docs/qa/compat-matrix.md](docs/qa/compat-matrix.md) |
| `just logs` | Streams the app's logs |
| `just turn-times` | Where your last 20 assistant waits went, step by step: waiting to be sure you'd finished, the brain's first words, the voice. Timings only, kept on your Mac |
| `just format` | Fixes formatting |
| `just release <version>` | Signed, notarized DMG and update feed. Needs the maintainer's keys |

The full list, with flags, is in [AGENTS.md](AGENTS.md).

### How a dictation works

```
key down  → record (16 kHz mono, MorseAudio)
key up    → too quiet? stop here: silence never reaches a model
          → Parakeet on the Neural Engine, listening for your words (MorseSpeech, FluidAudio),
            or Cohere Nano on the GPU if you picked it (MorseSpeech, MLX), its numbers
            written back the way you said them ("2 minutes" → "two minutes")
          → spelling: starter words, project names, learned fixes, your words
          → text rules like localhost:3000 (terminals, editors, AI chats only)
          → optional cleanup and reply checks
          → check the starting process before sending ⌘V (MorseInsert)
```

`MorsePipeline` runs everything from the audio to the text, and both the app and `just eval`
use it. Earlier builds measured about 230–265 ms from release to paste without cleanup
([ADR 0009](docs/adr/0009-fast-cleanup.md)). The text stages are explained in
[ADR 0005](docs/adr/0005-text-stages.md), and how speed is measured in
[ADR 0006](docs/adr/0006-latency-trace.md).

### Local dictation trials

These launch variables default to off. Set one to `1` in the app’s launch environment
to try it. They add no saved preferences.

- `MORSE_LONG_PROMPTS` tries local transcription during pauses. An uncertain join
  falls back to the full recording. Cleanup still waits until recording ends.
- `MORSE_STOP_PHRASE` listens for “stop dictation” as a separate final sentence after
  a tap of the dictation key. It needs a pause and a second local confirmation.
- `MORSE_OVERLAP` allows one more recording while a complete dictation finishes.
  Results stay in order. Switching the second recording to Ask waits for the
  first result. A start while the microphone is draining or Morse is recovering
  partial text can be ignored.

Joining consecutive takes with a space is a test-only example. Morse cannot verify
that the cursor stayed in the same field.

### Where things live

- `App/`: the thin Mac app (menu bar, pill, Settings, hotkey). `App/AppModel/` is the
  app's state, one file per concern: keys, dictation, paste, history, setup, problems,
  the pill. `App/Control/` owns the glass bar, pointer companion and microphone.
- `Packages/MorseKit/Sources/MorseControl/` resolves commands, checks each step and
  uses Cua for input and macOS Accessibility to verify the target and result.
  `Tools/control-fixtures/` supplies isolated test windows.
- `Packages/MorseKit/`: all the logic, split into targets that test without the app.
  [AGENTS.md](AGENTS.md) says what each one does.
- `evals/`: test sets for `just eval`.
- `scripts/`: the release script, the live test, the drawing of the mark, and the
  checks (network guard, file-size limits).
- `docs/`: the plan, decisions and research. Start at [docs/README.md](docs/README.md).

### Tests and evals

`just test` runs the unit tests in a few seconds and needs no permissions. While working on
one area, run one suite: `just test --filter <Name>`.

`just eval` scores dictation on 30 synthetic prompts (spoken by `say`) and downloads the
speech model once. `--set evals/holdout.json` uses prompts no word list was written against,
and `--set evals/prose.json` checks that everyday sentences come through unchanged.
`--no-code-words` skips the code-words stage, and `--nearby <file>` uses a file's code names
as if they were on screen.
`just record-evals` records your own voice in one sitting of about 15 minutes: the 30
dictation prompts (`just eval --mine`), 40 questions for the assistant (for tuning when it
decides you've finished, `research/turn-taking`) and 10 messy dictations
(`just eval --mine messy`). The clips stay in Application Support and never go in the repo.

### Releases

`just release <version>` builds a signed, notarized DMG and an update feed and uploads
nothing. Downloads and the feed are published to
[minor-inventions/morse-releases](https://github.com/minor-inventions/morse-releases). Local signing requires
the dedicated release keychain (ADR 0015). Betas build only when a maintainer asks:
`just beta` starts the Morse beta workflow on GitHub's hosted `xcode-27` runner, free for
public repositories. It builds `main` with the newest Xcode 27.x on that image, then signs,
notarizes and publishes it with the keys in the `beta-release` environment, which only
`main` can use (ADR 0073). For setup and the rest, see
[docs/RELEASING.md](docs/RELEASING.md).

### Contributing

Morse is open source and takes pull requests. Read [CONTRIBUTING.md](CONTRIBUTING.md),
then [AGENTS.md](AGENTS.md) for the rules and [SCOPE.md](SCOPE.md) for what's being built
now. Every pull request runs `just check --unsigned` on GitHub's Xcode 27 runner; a
run from an outside contributor starts once a maintainer approves it.

## License

MIT. See [LICENSE](LICENSE). Provider marks belong to their respective owners and
are excluded from the MIT license. Morse bundles the icons locally for identification.

<details>
<summary>Provider icon sources</summary>

- [Claude Code](https://claude.com/icon.png)
- [OpenAI API](https://platform.openai.com/favicon-platform.png)
- [Anthropic](https://anthropic.com/images/icons/favicon-32x32.png)
- [Gemini](https://www.gstatic.com/lamda/images/gemini_sparkle_4g_512_lt_f94943af3be039176192d.png)
- [Antigravity](https://antigravity.google/assets/image/antigravity-logo.png)
- [Fish Audio](https://fish.audio/favicon-96x96.png)
- [Exa](https://exa.ai/apple-touch-icon.png?v=2026-12-01)
- [Ollama](https://ollama.com/public/icon-64x64.png)
- [OpenRouter](https://openrouter.ai/favicon/glyph.png)
- [LM Studio](https://lmstudio.ai/assets/marketing/logo-192x192.png)
- [Groq](https://groq.com/apple-touch-icon.png)
- [ChatGPT](https://chatgpt.com/cdn/assets/startup-v2/optimized/assets/favicon-48x48.7d42b2e65f.png)

</details>
