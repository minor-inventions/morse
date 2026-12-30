# Morse for Omarchy

Dictation on Omarchy, on this machine only: hold the key, talk, and the words land in the window in front.
Not released, and there's no package yet.

`app/` is all of it, in Blood: the pill, the microphone, pasting, and Morse's shared text rules from
`Core/`. `ears.c` passes sound to the speech engine, sherpa-onnx, which runs Parakeet v3.
`desktop/` is how it joins Omarchy.

## Install

```sh
./build.sh                          # needs clang: `mise use -g conda:clang`. ./build.sh test runs the tests
./install.sh                        # downloads the 670 MB speech model once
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
100 seconds took about 6 seconds to write down on a busy laptop. After a paste you get back your clipboard's
plain text or picture, but not its formatting or copied files.

## Choices

- **Speech model.** Cohere Nano, which the Mac app offers, was measured against Parakeet v3 on 2026-12-30:
  130 synthetic clips made from `evals/`, on a Ryzen laptop with other work running. It misheard slightly
  fewer code words (16 against 19 of 74, or 24 against 30 when spoken fast), took 2.6 times as long
  (199 ms a clip against 78), got more wrong in everyday sentences, and needs a sherpa-onnx newer than 2.0.4.
- **Graphics memory.** The released wgpu-native keeps about 200 MB of graphics memory for the pill. One
  line changed in its source brings that to about 30 MB; Blood UI's README says which. A build of your
  own can replace `~/.local/share/morse/lib/libwgpu_native.so`.
