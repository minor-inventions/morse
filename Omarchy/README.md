# Morse for Omarchy

Dictation on Omarchy, on this machine only: hold the key, talk, and the words land in the window in front.
Not released, and there's no package yet.

`app/` contains the Blood app, including settings, the pill, the microphone, pasting, and Morse's shared text rules from
`Core/`. `ears.c` passes sound to the speech engine, [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp),
which runs Cohere Transcribe 2 Nano on the graphics chip, or on the processor without one.
`desktop/` is how it joins Omarchy.

## Install

```sh
./build.sh                          # needs clang: `mise use -g conda:clang`. ./build.sh test runs the tests
./install.sh                        # downloads 530 MB for speech and 529 MB for cleanup
omarchy default dictation morse     # or Setup > Defaults > Dictation
```

The last line gives Morse Omarchy's dictation keys (Alt+Space to start and stop, or hold Right Alt) and
starts it at login. `omarchy default dictation superwhisper` goes back, then
`systemctl --user disable --now morse-dictation` stops it starting. `./install.sh --remove` takes it out.

## Settings

Open **Morse Settings** from the launcher or run `morse settings`. The window follows the Omarchy theme.
Opening it leaves the microphone closed. Changes apply on the next dictation.

- **General** selects the microphone and controls whether the service starts at login.
  Omarchy owns the recording shortcuts, which are shown for reference.
- **Dictation** switches between pasting and copying, and turns local cleanup on or off.
  Recognition currently uses English.
- **Models** lists the installed models and downloads missing ones with checksum verification.
- **Dictionary** adds and removes rules in the same file as `morse words`. A duplicate leaves the original
  spelling in place. Edit the file to replace it.
- **History** starts off. Enabling it saves the last 20 dictations as plain text in
  `~/.config/morse/history` with owner-only file permissions. No audio is saved.
  Turning it off stops new entries. Use **Clear history** to delete existing entries.
  Uninstalling preserves settings, vocabulary and any saved history.

Morse follows the pointer inside the window. Click for a wink, triple-click for a dizzy spell,
or Alt-click for a Morse code greeting. Disabling Hyprland animations or opening settings with
`MORSE_REDUCE_MOTION=1` keeps him still.

To test the UI after building, run `./build.sh test-settings`. To open the build without installing,
run `LD_LIBRARY_PATH="$PWD/.build/out/lib" .build/out/morse --settings` from this directory.
It shares your settings with the installed app. An older service needs updating to read them.

## Meeting recordings

Run `morse meeting call.wav` to print a timestamped transcript from a local file.
Use `morse meeting call.wav > notes.txt` to save it. WAV and MP3 need FFmpeg.
Files ending in `.pcm` must be 16 kHz mono signed 16-bit little-endian audio.
The installed speech model and your dictionary work offline. Morse cuts at pauses
using the same code as on Mac. It leaves the clipboard and dictation history alone.

This command only reads a recording you already have. Call detection, recording,
the meeting library and summaries are still Mac-only.

## Use

- Alt+Shift+Escape cancels.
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
