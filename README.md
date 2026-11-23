# Morse

Dictation for talking to AI tools. Hold ⌥Space, say what you want, let go, and the text is
pasted into whatever app you're in: Claude Code, Cursor, ChatGPT, a terminal.

It runs on your Mac. Your voice never leaves it, and there's no account or subscription.

Early and rough. Right now it does one thing: speech to text with
[whisper.cpp](https://github.com/ggml-org/whisper.cpp), about a third of a second for a
one-sentence prompt on an M-series Mac. What's next is the part other dictation apps skip:
writing "use effect" as `useEffect`, getting your file names right, and turning a ramble
into a prompt.

## Run it

You need macOS 13 or later on Apple Silicon, [Rust](https://rustup.rs), Node 20+ and cmake
(`brew install cmake`).

```bash
npm install
npm run tauri dev
```

The first launch downloads the speech model (about 150 MB) to
`~/Library/Application Support/fyi.savi.morse/models`. Morse lives in the menu bar as `·–`.

macOS will ask for two permissions. Microphone, so it can hear you. Accessibility, so it can
press ⌘V in the app you're using. Without Accessibility it still works, but copies the text
instead of pasting it. When you run it with `npm run tauri dev`, macOS asks on behalf of
your terminal app, so that's the one to allow.

## Your own words

Put a `vocabulary.txt` in `~/Library/Application Support/fyi.savi.morse/` with the names
and terms you use, separated by commas. Whisper leans toward those spellings.

## License

MIT
