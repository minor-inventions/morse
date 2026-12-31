# App compatibility

On 2026-12-30, we retested TextEdit, Safari and Chrome on an M4 Pro Mac mini
running macOS 26.6.2, using a Debug build from `1c01a5cd` (0.4.1-beta.674).
Notes still shows the 2026-12-08 run at `6b1d767`. The other apps have their
original coverage unless noted. Re-run the automated rows before each release
(`.agents/skills/qa`).

**Marks.** ✅ checked live with `just live-test --app`: Morse played a `say` recording in
place of the mic, a script held Left ⌥ and read what landed. 🧪 covered by a unit test
(`CompatTests`), not driven live. 🖐 needs Savi's hands (a real voice, a signed-in
account, or an app agents don't type into). ❌ bug, with its issue. – not installed on the
test Mac.

## What each column checks

- **Sorted as**: the place Morse picks from the app's bundle ID. Terminal, editor and chat
  turn the code rules on ("localhost five thousand" → `localhost:5000`); prose leaves
  them off and cleanup asks for finished sentences. Morse logs it on every key press:
  `front: <bundle ID> as <place>, password field <bool>, secure input <bool>, held by this app <bool>`.
- **Paste**: the text landed in the field, and the dictation is on the clipboard after, so
  ⌘V pastes it again. In a password field, the clipboard from before is back instead.
- **Password field**: Morse saw the field as a password (AX subrole, or secure input held by that app), so
  the dictation stays out of the list and history.

## Matrix

| App | Bundle ID | Sorted as | Paste | Password field | Cleanup suits it? | Quirks |
|---|---|---|---|---|---|---|
| TextEdit | `com.apple.TextEdit` | ✅ prose | ✅ 203–273 ms | n/a | Yes | Baseline for `just live-test` |
| Notes | `com.apple.Notes` | ✅ prose | ✅ 281–458 ms | n/a | Yes | Focus lands in the notes list after a note opens; click into the page first |
| Mail | `com.apple.mail` | 🧪 prose | 🖐 | n/a | Yes | Not driven: the run lost the front to another app and stopped, as it should |
| Messages | `com.apple.MobileSMS` | 🧪 prose | 🖐 | n/a | Mostly. A full stop on a one-line text reads stiff | Not driven: the box is a real conversation. Paste never sends |
| Safari text box | `com.apple.Safari` | ✅ prose | ✅ 188–299 ms | No, as expected | Yes | A page opened from a file leaves focus in the address bar, `autofocus` or not |
| Safari password field | | | ✅ 210–232 ms | ✅ field and secure input both true | See #77 below | Clipboard restored twice |
| Chrome text box | `com.google.Chrome` | ✅ prose | ✅ 229–234 ms | No, as expected | Yes | Builds its accessibility tree a second after first asked |
| Chrome password field | | | ✅ 242–264 ms | ✅ field and secure input both true | See #77 below | Clipboard restored twice |
| Google Docs (Chrome) | browser's | 🧪 prose | 🖐 | n/a | Yes | Needs a signed-in Google account |
| Slack | `com.tinyspeck.slackmacgap` | 🧪 prose | – | 🖐 | Mostly, see Messages | Not installed. Electron |
| Notion | `notion.id` | 🧪 prose | – | – | Yes | Not installed. Electron; web version is Chrome's row |
| Linear | `com.linear` | 🧪 prose | – | – | Yes | Not installed. Electron; web version is Chrome's row |
| VS Code | `com.microsoft.VSCode` | 🧪 editor | – | – | Yes for comments and chat panes | Not installed. Project words from the window's file or workspace, tested on a fake window |
| Cursor | `com.todesktop.230313mzl4w4u92` | 🧪 editor | – | – | As VS Code | Not installed. As VS Code |
| Xcode | `com.apple.dt.Xcode` | 🧪 editor | 🖐 | n/a | Yes | Installed (27.2); agents don't type into IDEs. Project words from the window's file: `MORSE_LIVE_EDITOR=com.apple.dt.Xcode just test --filter EditorLive` |
| Terminal | `com.apple.Terminal` | 🧪 terminal | 🖐 | 🖐 sudo prompt | Rules yes; cleanup on a shell command, careful | Agents don't type into terminals. Paste never presses Return |
| Terminal + Claude Code | | 🧪 terminal, project words from the process tree | 🖐 | n/a | Yes | Finder tested on a fake process table; a real one is a hand test |
| iTerm2 | `com.googlecode.iterm2` | 🧪 terminal | – | – | As Terminal | Not installed. Shells hang off `iTermServer` (tested) |
| Ghostty | `com.mitchellh.ghostty` | 🧪 terminal | – | – | As Terminal | Not installed |
| Claude desktop | `com.anthropic.claudefordesktop` | 🧪 chat | 🖐 | n/a | Yes | Not driven: agents run inside it, so a paste could land in their own box |
| ChatGPT desktop | `com.openai.codex` | 🧪 chat (was prose, #81) | 🖐 | n/a | Yes | ChatGPT.app 26.1016 changed its ID from `com.openai.chat`. Codex.app shares it |
| ChatGPT / claude.ai in a browser | browser's | 🧪 prose | 🖐 | n/a | Code rules off | Limit below |

Speeds measure key release until the target shows text. Each updated row covers
two successful attempts. All six ordinary pastes left the text on the clipboard.
Both browsers reported a password field and secure input on all four private
pastes. The runner checks only the length of masked text.

Chrome accepted a first paste but the runner couldn’t confirm an empty field
before the next one. It stopped before sending the second shortcut. The timings
above use two separate `--runs 1` invocations per field, each with a fresh copy
of the local HTML fixture. Those runs repeat the first voice.

Keeping the ending doesn’t imply an exact transcript. In all three apps the
first synthetic voice’s “localhost” came out as “local hist” in a prose field.

The optimized `just live-test-release --runs 4` build kept all eight endings in
TextEdit. Hold took 110–220 ms and tap took 103–233 ms. These small samples use
synthetic speech without optional cleanup. See [#668](https://github.com/minor-inventions/morse/issues/668)
for the separate code accuracy results.

On 2026-12-30, the #668 candidate on top of `4fe312ec` kept all eight endings
in the same optimized TextEdit test. With four samples per mode, hold median
went from 129 to 204 ms and tap median from 157 to 170 ms. The slowest pastes
were 228 ms for hold and 243 ms for tap, both within 300 ms.

## What #77 changed, per app

The security review (#77, a5484db) changed paste in three ways. They hold in every app
above, since they happen before the paste, not in the app.

| Change | Where it shows | How checked |
|---|---|---|
| Password and secure-input dictations never go to cleanup, and never stay on the clipboard | Password fields in every app; Terminal with Secure Keyboard Entry on | ✅ Safari password field at d123ead: no cleanup step in the trace. 🧪 `SecretTextTests` |
| The clipboard stays on this Mac (current host only), so no Universal Clipboard to your iPhone or iPad; password pastes are also marked concealed, like a password manager's | Every app | 🧪 `SecretTextTests`. 🖐 hand test 11 |
| A cleanup reply that adds a line break or an invisible character is thrown away, and what you said is pasted as heard | Matters most in terminals and Claude Code, where a pasted line break runs the line before it | 🧪 `SecretTextTests`. Not forced live: a real model rarely does it |

## Bugs found

- **#79** (fixed by #77) Password-field dictations went to the cleanup provider.
  Reproduced in Safari at 6b1d767: the log showed `password field true, secure input
  true`, then `cleaned up by openai … sent for filler`. At d123ead: no cleanup step.
- **#80** (fixed by #77) ⌥⇧V pasted a password-field dictation again, anywhere. At d123ead
  Morse logs no re-paste. ⌥⇧V has since been removed: ⌘V pastes the last dictation.
- **#81** (fixed in #84) ChatGPT was sorted as prose; its bundle ID is now `com.openai.codex`.

## Known limits (not bugs, today)

- **Places come from the bundle ID alone.** A web app takes its browser's place, so
  claude.ai and chatgpt.com in Chrome are prose. Telling them apart needs the page's URL
  or title, which Morse doesn't read.
- **Claude Code is only looked for in terminals.** In VS Code's or Cursor's built-in
  terminal the place is still editor (rules on), and the project words come from the
  window's file or workspace. Their processes are never searched for Claude
  Code (`ClaudeCodeFinderTests` "Apps that aren't terminals are never looked inside").
- **Terminal password prompts.** `sudo` asking for a password doesn't turn on secure input
  unless Terminal's Secure Keyboard Entry is on, so Morse can't tell; a dictation there is
  treated like any other.
- **Secure input blocks the key.** In a password field, or with Secure Keyboard Entry on,
  macOS may hide real key presses from Morse; it shows a lock in the pill. The live test's
  synthetic key got through, so a real key in a password field is a hand test.

## Hand tests

Each takes a minute. Run `just logs` in a terminal first; the `front:` line answers the
"sorted as" column.

1. **Terminal, plain shell.** Dictate "list files in the source folder". It pastes, nothing
   runs, and the log says `as terminal`. Press ⌘V: it comes again.
2. **Terminal with Claude Code** running in this repo. Dictate "open the pipeline swift
   file in morse kit". The log says `context words: N ready`.
3. **Terminal, Secure Keyboard Entry on** (Terminal menu). Press the dictation key: the pill
   shows the lock. Turn it off after.
4. **Terminal, `sudo -k; sudo true`.** At the password prompt, hold the key: say whether it
   listens, and whether the log says `secure input true`. Don't say a real password.
5. **Xcode**, in a scratch file: dictate a sentence with "localhost three thousand". It
   lands as `localhost:3000`. Then, with a scratch file in this repo open, dictate "open
   app model dot swift": it lands as `open AppModel.swift`, and the log says `context words: N ready`.
6. **Messages**, a conversation with yourself: dictate, check it isn't sent, then ⌘V in
   Notes pastes the dictation again.
7. **Mail**, a new message body: dictate a sentence.
8. **Claude desktop** and **ChatGPT**: dictate "run it on localhost three thousand". Both
   should give `localhost:3000`, and the log says `as chat`.
9. **Google Docs** in Chrome: dictate a sentence into a doc.
10. **A real password field** (any login page) with the real key: does the key work at all?
11. **Universal Clipboard.** With an iPhone or iPad signed in to the same Apple Account and
    Handoff on, dictate into Notes, then paste on the iPhone: it should paste whatever was
    there before, never the dictation.
12. **Code names near the cursor**. In Terminal, `cat` a Swift file with a name
    like `FluidAudio` in it, then dictate "fluid audio loads the model". It pastes
    `FluidAudio`, and the log's `context words:` count is above zero. In Notes, the same
    sentence stays as said.
13. **Cohere Nano**. Settings → Speech model → Cohere Nano; the pill shows the
    download once (about 570 MB). Then, fast, "open app model dot swift" into the Claude app
    and into Terminal with Claude Code in this repo: both paste `AppModel.swift`. An everyday
    paragraph with numbers into Notes ("back in five minutes, call me at four thirty")
    keeps them as words. Switch to Parakeet Ultra mid-way through a dictation: the
    dictation still lands, and the next one is Parakeet's.

The automated rows above ran with Parakeet Clean, which Morse has since dropped. Pasting and places don't depend on the
speech model; only the text does, which `just scoreboard --model cohere-nano` covers.

## Re-running the automated rows

Use a free Mac with downloaded Morse already closed and Left ⌥ as the dictation key.
Live tests take over the keyboard and refuse to run alongside downloaded Morse.

```bash
just live-test --runs 2 --mode hold
```

```bash
just live-test --runs 2 --mode hold --app Notes
```

```bash
just live-test --runs 2 --mode hold --app Safari --open scripts/qa/field.html
```

```bash
just live-test --runs 2 --mode hold --app Safari --open scripts/qa/password.html
```

```bash
just live-test --runs 2 --mode hold --app "Google Chrome" --open scripts/qa/field.html
```

```bash
just live-test --runs 2 --mode hold --app "Google Chrome" --open scripts/qa/password.html
```

`--app` dictates into whatever field has focus in that app, so for Notes, Slack or Mail
click into a scratch note or draft first. Each run ends with the clipboard check (the dictation left on the clipboard, or for a password field the
clipboard from before put back) and the
`front:` lines Morse logged. `just test --filter CompatTests` runs the
bundle ID table.
