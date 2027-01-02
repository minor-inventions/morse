# Morse for Omarchy

Local dictation and meeting notes on Omarchy. Hold the key to dictate into the front window. Choose Meetings in the sidebar to record a conversation.
Signed beta packages install and update through pacman. There is no stable release yet.

`app/` contains the Blood app, including settings, the pill, the microphone, pasting, the Meetings page and Morse's shared rules from
`Core/`. `ears.c` passes sound to the speech engine, [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp),
which runs Cohere Transcribe 2 Nano on the graphics chip, or on the processor without one.
`desktop/` is how it joins Omarchy.

## Install

You need an x86_64 computer. These commands trust Morse's package key, add its repository, update Omarchy and install the
beta. Omarchy updates first because Arch doesn't support installing a new package onto an older
system. If that update fails, finish it before you install Morse. The last one downloads 530 MB for speech and 529 MB for cleanup, and gives Morse Omarchy's dictation
keys: Alt+Space to start and stop, or hold Right Alt.

```sh
curl -fsSL https://raw.githubusercontent.com/minor-inventions/morse/main/Omarchy/packaging/signing-key.asc | sudo pacman-key --add -
sudo pacman-key --lsign-key 36ED39798A7943FB14C81CE0342BBF095D7F5BAD

grep -qsx '\[morse\]' /etc/pacman.d/custom-repos.conf ||
  sudo tee -a /etc/pacman.d/custom-repos.conf >/dev/null <<'EOF'

[morse]
SigLevel = Required DatabaseOptional
CacheServer = https://github.com/minor-inventions/morse-releases/releases/download/omarchy-packages
Server = https://raw.githubusercontent.com/minor-inventions/morse-releases/main/omarchy/beta
EOF
grep -qx 'Include = /etc/pacman.d/custom-repos.conf' /etc/pacman.conf ||
  echo 'Include = /etc/pacman.d/custom-repos.conf' | sudo tee -a /etc/pacman.conf

omarchy update &&
  sudo pacman -S morse &&
  omarchy default dictation morse
```

If Morse came from a source build, [move that aside](#test-an-arch-package) first.

From then on `omarchy update` brings new betas. The running Morse keeps the old version until
you log in again or run `systemctl --user restart morse-dictation` (and `morse-calls`, if it asks about calls), so do that between recordings.
`omarchy refresh pacman` writes a new `pacman.conf`. To keep the repository through that, turn
on Omarchy's own hook for it by renaming
`~/.config/omarchy/hooks/pre-refresh-pacman.d/add-custom-repo.sample` to drop `.sample`.

`omarchy default dictation superwhisper` goes back. To remove Morse, run that, then
`systemctl --user disable --now morse-dictation morse-calls` and `sudo pacman -R morse`. Your settings,
models and meetings stay.

## Build from source

Blood UI needs Clang 19 or newer for C23 `#embed`. Install it with `mise use -g conda:clang`
or set `BLOOD_CC` to an existing compiler. CI uses `/usr/bin/clang-20`.

```sh
./build.sh                          # ./build.sh test runs the portable tests
./install.sh                        # downloads 530 MB for speech and 529 MB for cleanup
omarchy default dictation morse     # or Setup > Defaults > Dictation
```

The last line gives Morse Omarchy's dictation keys (Alt+Space to start and stop, or hold Right Alt) and
starts it at login. `omarchy default dictation superwhisper` goes back, then
`systemctl --user disable --now morse-dictation` stops it starting. `./install.sh --remove` takes it out.

## Test an Arch package

After `./build.sh`, run the following from this directory. This uses a temporary home and
test signing key. It does not install anything or change the running service.

```sh
beta=$(cd .. && python3 scripts/omarchy_release.py preview)
./packaging/build.sh "${beta#beta=}"
(cd .. && python3 Omarchy/packaging/rehearse.py "${beta#beta=}")
```

The package puts binaries in `/usr/lib/morse` and commands in `/usr/bin`.
Models stay in `~/.local/share/morse`. A source installation can shadow the packaged commands
and service. Before switching, run
`systemctl --user disable --now morse-dictation morse-calls` while idle and move the user-installed
`morse`, `omarchy-dictation-morse` and `omarchy-install-dictation-morse` commands and
both user services (`morse-dictation.service` and `morse-calls.service` in `~/.config/systemd/user`) aside. Keep the models, configuration and meetings. After installation
choose `omarchy default dictation morse` to set up downloads and shortcuts.
Restart the service after an upgrade when you are done recording.

## Settings

Open **Morse Settings** from the launcher or run `morse settings`. The window follows the Omarchy theme.
The main sidebar opens Dictation, Meetings, Dictionary and Settings. Opening it leaves the microphone closed. Changes apply on the next dictation.

- **Settings → General** selects the microphone and controls whether the service starts at login.
  Omarchy owns the recording shortcuts, which are shown for reference.
- **Settings → Dictation** switches between pasting and copying, and turns local cleanup on or off.
  Recognition currently uses English.
- **Settings → Models** lists the installed models and downloads missing ones with checksum verification.
- **Dictionary** adds and removes rules in the same file as `morse words`. A duplicate leaves the original
  spelling in place. Edit the file to replace it.
- **Dictation** shows recent texts. History starts off. Enabling it saves the last 20 dictations as plain text in
  `~/.config/morse/history` with owner-only file permissions. No audio is saved.
  Turning it off stops new entries. Use **Clear history** to delete existing entries.
  Uninstalling preserves settings, vocabulary and any saved history.

Morse follows the pointer inside the window. Click for a wink, triple-click for a dizzy spell,
or Alt-click for a Morse code greeting. Disabling Hyprland animations or opening settings with
`MORSE_REDUCE_MOTION=1` keeps him still.

To test the UI after building, run `./build.sh test-settings`. To open the build without installing,
run `MORSE_HOME="$PWD/.build/out" desktop/morse settings` from this directory.
For screenshots, set `MORSE_MEETINGS_PREVIEW` to an existing output directory and run
`MORSE_HOME="$PWD/.build/out" desktop/morse meetings`. This renders sample data only.
It shares your settings with the installed app. An older service needs updating to read them.

## Meetings

Choose **Meetings** in the sidebar. The **Morse Meetings** launcher and `morse meetings` open the same
page directly. It needs Python 3, PipeWire’s `pw-dump` and
`pw-record`, and the installed speech model. The window works without the dictation service.

To be asked when a call starts, turn on **Ask to take notes when a Zoom, Meet or Teams call starts**. It's off
at first. A notification then asks once per call, about five seconds in. **Take notes** opens this page already
recording the call and the microphone you dictate with, and stops and transcribes by itself when the call
ends. Get permission first. Morse finds calls by which apps use a microphone and, while one does, by the
titles of your windows. It doesn't keep either. In a browser, the call's tab has to be in front when it
starts. It starts
by itself only if the call app has used exactly one sound and one microphone stream all along, and your usual
microphone is connected. Otherwise you pick.
During a call Chromium mixes all its tabs into one stream, so music in another tab gets into the notes. Notes you start yourself don't stop when a call ends.
If the call app reopens its sound, for example for other headphones, the recording ends there and is saved.

Or start by hand:

1. Start audio in the call app. The Meetings page checks PipeWire every four seconds.
   A communication stream, or an app that plays sound while it uses a microphone, appears as a **Possible call**.
   Check the app before recording. Select its playback stream, a microphone,
   or both. Neither is selected by default. A number distinguishes streams with the same name.
   A stream can include more than one tab. Use headphones to keep the call out of the mic.
2. Get permission and choose **Start recording**. For a matching pair, Morse follows the call
   microphone’s PipeWire mute state and silences the mic if that stream disappears. Other sources
   record independently. **Use Mute in Morse for private conversations.** Some apps keep mute
   internal. Closing the window during recording discards the take.
   During recording, click the filled bookmark (**Mark**) on the pill or press **Ctrl Shift B**. Tap again quickly to give
   that moment more weight. Click the pencil or press **Ctrl Shift N** to type a private note. Within five
   seconds it attaches to the mark. Otherwise it marks when you opened the note. Press the shortcut
   again for a floating notepad. Enter saves, Shift+Enter adds a line and Esc hides your draft. Stopping
   and saving the meeting also saves the draft.

   Click the red dot or timer and confirm **Stop** to finish. **Cancel** returns to your draft.

   For a voice note, open Quick note. The waveform becomes available when a selected mic
   is muted in Morse or the call stream reports mute. Hover over the waveform for help.
   Click it to start.
   Open Quick note while speaking to type in the floating notepad.
   Click the checkmark to finish. **Mute in the call app too** so people can't hear you.
   Morse transcribes the clip separately after the meeting.

   Morse requests the shortcuts from Hyprland only during recording. If a shortcut is taken, use the
   buttons or set `MORSE_HIGHLIGHT_KEY` or `MORSE_QUICK_NOTE_KEY` to a different letter before launching
   Morse. Set either to `off` to disable that shortcut.
3. Choose **Stop and transcribe**. After ten silent minutes Morse does that by itself, as on the Mac. If a selected stream ends, Morse stops both tracks and waits
   for you to choose whether to transcribe or discard the recording.
   Transcription runs locally. **You** means microphone, **Them** means app audio.
   Track times are approximate. Morse estimates the start of each track from its first audio buffer.
   What the microphone hears of the call through your speakers is left out, unless it's only a word or two.
   Unlike the Mac, Omarchy cannot identify speakers from call windows.
4. Open a saved meeting by date. Choose a mark to jump to the transcript. You can also mark a line,
   edit the private note, correct its placement or remove the mark and its typed note. Voice notes stay private in the meeting. **All marks**
   searches marked speech and dates across meetings. Private notes stay out of search, agent results,
   summaries and **Copy transcript**. The separate **My notes** field is searchable by connected agents.
   **Delete** asks for confirmation.
5. For offline summaries, download Gemma 4 E2B (2.84 GB) in **Morse Settings → Models** or run
   `morse meetings-model`. Choose **Summarize locally** on a saved transcript. Review the result
   against the transcript. Gemma weighs marked speech in context. Regenerate after changing marks.

Morse uses private temporary audio files until transcription finishes. A failure can lose the take.
Morse saves timestamped transcripts, notes and summaries as plain text in owner-only JSON files under
`$XDG_STATE_HOME/morse/meetings` (normally `~/.local/state/morse/meetings`). They survive uninstall.
Detection runs only while choosing sources, or in the background if you asked to be asked. There is no speaker recognition or automatic recording.

To try a fresh build from the Omarchy directory with the installed speech model, run
`MORSE_HOME="$PWD/.build/out" MORSE_MODEL="$HOME/.local/share/morse/cohere-nano.gguf" desktop/morse meetings`.
This uses the same meeting library as the installed app.

## Search your meetings

Press Ctrl+Shift+Space and ask, such as “What did we decide about Stripe pricing?”. Choose a line with ↑ and ↓, and
Return opens that meeting at that moment. Esc or the shortcut closes the panel. The shortcut is there while Morse is
Omarchy's dictation app, and apps that use the same one, such as VS Code for parameter hints, don't get it then.
`morse find` opens the panel too, for a shortcut of your own.

For questions like “When do we run out of money?” when someone said “Eleven months at the current burn”,
download **EmbeddingGemma 2** (310 MB) in **Settings → Models**. While the panel is open, Morse prepares
saved meetings on this computer, newest first. Leave the panel open while it says **Indexing meetings**.
If you close it, Morse starts the unfinished meeting over next time and skips the ones it finished.

Word matches appear first. For two or more words, a match by meaning can move up the list until you
choose a line. If the search found nothing and a match appears later as indexing continues, press
Return to open it. Search can miss things or suggest the wrong meeting.

The optional model reads transcripts, notes and summaries locally. The numbers it saves next to each meeting
(`.json.meaning`) can reveal some of what was said. Only your account can read them. Editing or deleting
a meeting in Morse removes its numbers. If you remove a JSON file outside Morse, clear the index to
remove the numbers left behind. **Settings → Models → Turn off and clear index** removes them
all and keeps your meetings and the model. You can turn it back on there. Without the model, the panel
searches by words alone.

From a terminal:

```sh
morse search "What did we decide about Stripe pricing?"
morse show ab12cd34 --at 18:42          # the minutes around a moment
morse search "Stripe pricing" --json    # for scripts
```

The command and MCP search transcripts, notes and summaries by word. Each result has the meeting's ID and up to three
lines that matched, with their times. Notes and summaries have no time. `morse show` with the ID alone prints the whole meeting. To let an
agent search, and read the minutes around a moment, add it once over MCP:

```sh
claude mcp add --scope user morse -- morse mcp
codex mcp add morse -- morse mcp
```

The command only reads, and sends nothing itself. What a connected agent reads, including your notes, goes to the company that
runs its model. An agent that can already run commands as you can read your meetings without this.

## Existing recordings

Run `morse meeting call.wav` to print a timestamped transcript from a local file.
Use `morse meeting call.wav > notes.txt` to save it. WAV and MP3 need FFmpeg.
Files ending in `.pcm` must be 16 kHz mono signed 16-bit little-endian audio.
The installed speech model and your dictionary work offline. Morse cuts at pauses
using the same code as on Mac. It leaves the clipboard and dictation history alone.

This command prints the transcript without adding a meeting to the library.

## Use

- Hold the key and let go when you're done, or tap it, talk hands-free and tap again. Hands-free stops by itself after
  two minutes of quiet, as on the Mac. Omarchy also ends any dictation after ten minutes.
- With `python-gobject` and `at-spi2-core`, Morse asks the active app for accessible text once at the start of dictation.
  It uses labels and text before the cursor to spell up to 24 distinctive names such as `OpenWhispr`,
  `auth_token_cache`, `Qwen3` or `Node.js` (“node dot js”). Repeated names get priority.
  It skips password controls, takes no screenshots and saves no window text. A missing, slow or unsupported reader
  leaves your usual dictionary in place. Your entries win. The dictated result follows your history setting.
- Alt+Shift+Escape cancels, also while Morse is still writing.
- If the microphone breaks off while you talk, Morse copies what it heard and never pastes it, as on the Mac. That part isn't
  cleaned up or kept in history.
- `morse words` opens your words, `~/.config/morse/words.txt`, in the same format as on the Mac:
  `use effect -> useEffect`. Changes apply to the next dictation. They win over the starter list, which is the Mac's too.
- Phrases like "use effect" that are also English are only spelled as code in terminals and code editors.
- For unfinished prose, repetitions and some spoken corrections, Morse asks
  [OpenWhispr Text Edit 0.8B](https://huggingface.co/OpenWhispr/openwhispr-text-edit-0.8b-GGUF)
  (AGPL-3.0) for a local edit. The [worker](../Cleaner/) runs separately using llama.cpp.
  Code windows skip it. If the worker fails, takes over four seconds or changes other words,
  Morse keeps the rule-based result. If the active window changes during recognition,
  Morse copies the result without sending a paste shortcut. Review corrections before sending.
- Set `MORSE_CLEANUP=off` when running `./install.sh` to skip the cleanup download.
  A service override of `MORSE_CLEANUP=off` takes precedence over the switch in Settings.

## Logs

Dictation writes one line per take to the system journal, and nowhere else. A cancelled take leaves none.

```sh
journalctl --user -u morse-dictation --since -7d
```

- **Kept:** how the take ended (pasted, copied, couldn't copy, no microphone, too quiet, speech engine failed and
  so on), why it was copied instead of pasted (pasting is off, the window changed, it couldn't tell which
  window, the paste key failed), its length and how long each step took. Also starts, stops, crashes and a speech model that's
  missing or won't load.
- **Never kept:** sound, what you said, your words, the clipboard, window names or the microphone's name.
- **How long:** as long as the rest of your journal, which the system limits by size. A service can't set its
  own limit there. To keep a month at most, for every app, set `MaxRetentionSec=1month` in
  `/etc/systemd/journald.conf`, then run `sudo systemctl restart systemd-journald`.
- **Crashes:** the journal records them, but Morse turns off memory dumps, which could hold what you said.
  To debug a crash with made-up speech, run `systemctl --user edit morse-dictation`, add `LimitCORE=infinity`
  under `[Service]`, then run `systemctl --user restart morse-dictation`. Afterwards, edit it again to remove
  that line and restart again. Until you restart, a crash still saves what you said.

Nothing is sent anywhere. Read the lines before you share them: they show when you dictated.

## Not here yet

Project names, the Mac's other code rules and transcribing while you talk: a take of
100 seconds took about 3 seconds to write down on a busy laptop. English only. After a paste you get back your clipboard's
plain text or picture, but not its formatting or copied files.

## Choices

- **Speech.** Cohere Transcribe 2 Nano (Apache 2.0), on transcribe.cpp (MIT), the engine
  [Hex](https://github.com/anomalyco/hex) uses. It made the fewest mistakes on real people's dictation
  (`just dictation-eval`, 2026-12-30). Times are the engine alone on a Ryzen laptop, the three taking turns:

  | Model | Everyday dictation, words wrong | Exact values misheard, of 225 | Clip under 6 s |
  |---|---|---|---|
  | **Cohere Nano** | 2.1% | 31 | 79 ms |
  | Parakeet Unified English | 2.7% | 45 | 71 ms |
  | Parakeet Ultra | 2.7% | 36 | 72 ms |

  The Mac app has it too. It knows 14 languages, but Morse only asks it for English here.
- **Your words.** Cohere Nano can't listen for them, so Morse corrects how they're written afterwards. With
  the names in 47 of those recordings as the word list, 13 of 76 were still wrong, against 9 with Parakeet
  Unified, which can listen. `MORSE_MODEL` takes the path of another transcribe.cpp model, and one that can
  listen for your words does. Keep it outside `~/.local/share/morse`, which `install.sh` tidies.
- **Graphics memory.** The released wgpu-native keeps about 200 MB of graphics memory for the pill. One
  line changed in its source brings that to about 30 MB; Blood UI's README says which. A build of your
  own can replace `~/.local/share/morse/lib/libwgpu_native.so`.
