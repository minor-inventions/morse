# Morse for Omarchy

Dictation on Omarchy, on this machine only: hold the key, talk, and the words land in the window in front.
Not released, and there's no package yet.

`app/` is all of it, in Blood: the pill, the microphone, pasting, and Morse's shared text rules from
`Core/`. `ears.c` passes sound to the speech engine, [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp),
which runs Parakeet Unified English on the graphics chip, or on the processor without one.
`desktop/` is how it joins Omarchy.

## Install

```sh
./build.sh                          # needs clang: `mise use -g conda:clang`. ./build.sh test runs the tests
./install.sh                        # downloads the 730 MB speech model once
omarchy default dictation morse     # or Setup > Defaults > Dictation
```

The last line gives Morse Omarchy's dictation keys (Alt+Space to start and stop, or hold Right Alt) and
starts it at login. `omarchy default dictation superwhisper` goes back, then
`systemctl --user disable --now morse-dictation` stops it starting. `./install.sh --remove` takes it out.

## Use

- Alt+Shift+Escape cancels.
- `morse words` opens your words, `~/.config/morse/words.txt`, in the same format as on the Mac:
  `use effect -> useEffect`. Changes apply to the next dictation. They win over the starter list, which is the Mac's too.
- Phrases like "use effect" that are also English are only spelled as code in terminals and code editors.

## Not here yet

AI cleanup, project names, the Mac's other code rules, history, and transcribing while you talk: a take of
100 seconds took about 3 seconds to write down on a busy laptop. English only. After a paste you get back your clipboard's
plain text or picture, but not its formatting or copied files.

## Choices

- **Speech.** The model is the one [Hex](https://github.com/anomalyco/hex) uses for English, on the same engine
  without Hex's own patches: transcribe.cpp (MIT) and NVIDIA's Parakeet Unified English (NVIDIA Open Model License). Measured on
  2026-12-30 with 130 synthetic clips made from `evals/`, on a Ryzen laptop with other work running. Code
  words misheard, of 74 at normal speed and 74 spoken fast; typical time for a clip:

  | Model | Normal | Fast | Time |
  |---|---|---|---|
  | **Parakeet Unified English** | 15 | 28 | 112 ms |
  | Parakeet Ultra, more languages | 14 | 26 | 117 ms |
  | Cohere Transcribe 2 | 13 | 20 | 236 ms |

  On recorded people (LibriSpeech), transcribe.cpp's own figures put Unified ahead of Ultra, 1.60% of words
  wrong against 1.80%. Unified can also write while you talk; Ultra can't.
- **Your words.** The engine listens for them as you say them ("omar key"), and Morse then writes them your
  way. Given how they're written, it broke words off ("OMARC"). With this engine and model on an M1 Pro
  (2026-12-30, synthetic voices), names not written exactly went from 102 to 57 of 156.
- **Graphics memory.** The released wgpu-native keeps about 200 MB of graphics memory for the pill. One
  line changed in its source brings that to about 30 MB; Blood UI's README says which. A build of your
  own can replace `~/.local/share/morse/lib/libwgpu_native.so`.
