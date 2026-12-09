# Own-voice research

Behind `docs/research/own-voice.md` and ADR 0044, which extends 0040: can Morse tell
its own voice, left over after the echo canceller, from the user talking over it?

Recorded and rendered audio only. No microphone is opened, nothing is sent anywhere, and
nothing of Savi's is used. Models download once from their pinned sources (Hugging Face,
GitHub releases); audio never leaves the Mac.

- `bench.py`: the bench, in stages (`clips scenes aec windows embed asr score`, or `all`).
- `Sources/own-voice-bench`: a small Swift tool `bench.py` calls for what runs in Core ML
  the way Morse would run it: Kokoro and Phonon (Morse's voices, from the models already on
  this Mac), FluidAudio's CAM++ speaker embeddings and LocalVQE echo cancellation, and
  Parakeet.

```bash
python3.12 -m venv ~/morse/.build/own-voice/venv
~/morse/.build/own-voice/venv/bin/pip install numpy scipy soundfile pyarrow onnxruntime sherpa-onnx ai-edge-litert
# Python-side models for comparison (WeSpeaker, TitaNet-small via sherpa-onnx; DTLN-aec 512):
#   ~/morse/.build/own-voice/models/ (MORSE_OWN_VOICE_MODELS to point elsewhere); see bench.py
(cd research/own-voice && swift build -c release)
~/morse/.build/own-voice/venv/bin/python research/own-voice/bench.py all   # about an hour
```

Data it reads from the Hugging Face cache: LibriSpeech test-clean (40 real readers, CC-BY-4.0)
and the MIT environmental impulse response survey (real rooms). Results land in
`results/own-voice.json`; clips in `.data/` (not committed).

Not measured: Apple's voice processing itself (it can't run on files; a linear canceller with
residual suppression stands in, scaled to leave the echo Savi's Mac logged), Voice
Isolation (same reason), Fish Audio's cloud voice (no saved clips, and the bench never reads
the keychain), real rooms with real speakers, and Savi's own voice.

## Test clips

`fixture.py` writes the recorded clips `EchoCancellerTests` runs on, into
`Packages/MorseKit/Tests/MorseKitTests/Resources/Echo`, on this Mac only (audio never goes
in the repo; the test is skipped where they aren't): one Kokoro answer as what Morse
played, and its echo through monitor speakers on their own clock in a made-up room, with a
LibriSpeech test-clean reader (CC BY 4.0, speaker 1089, "1089-134686-0001") cutting in.
Needs `bench.py clips` first.

