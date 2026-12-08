# Morse

Dictation for talking to AI tools. Hold ⌥Space, say what you want, let go, and the text is
pasted into whatever app you're in: Claude Code, Cursor, ChatGPT, a terminal. Or tap it, talk
hands-free, and tap again. Pick any key in Settings, even right ⌥ or 🌐 Fn on its own.

It runs on your Mac. Your voice never leaves it, and there's no account or subscription. If
you turn on cleanup in Settings, the text of what you said goes to the model you pick
(Anthropic, OpenAI, OpenRouter, Gemini, Groq, or Ollama or LM Studio on your Mac) with your own key, and comes back with
the grammar fixed and the repeats cut.

Early. Right now it turns speech into text with Parakeet running on the Mac's Neural Engine
(through [FluidAudio](https://github.com/FluidInference/FluidAudio)), using a model trained
for dictation that drops the "um"s and false starts. It writes "use effect" as `useEffect`
from a word list you can add to. Next: getting your file and project names right without
you listing them. Where it's headed: [VISION.md](VISION.md).

## Run it

You need macOS 15 or later on Apple Silicon, Xcode, and `brew install xcodegen just`.

```bash
just run
```

Morse lives in the menu bar as a dot and a dash. The dash waves while it's listening, breaks
into three dots while it's working, and stands up into `!` when something's wrong. The first
launch downloads the speech models (about 500 MB).

macOS asks for two permissions. Microphone, so it can hear you, and Accessibility, so it can
press ⌘V in the app you're using. Without Accessibility it still works but copies the text
instead of pasting it.

## Your words

Morse ships with a list of common developer words. Add your own to
`~/Library/Application Support/Morse/words.txt`, one per line, how you say it and how it's
written:

```
app model dot swift -> AppModel.swift
fluid audio -> FluidAudio
```

Spell letters out with spaces (`g h -> gh`). Changes apply to your next dictation.

Building it yourself? The project signs with the maintainer's Apple team. Change
`DEVELOPMENT_TEAM` in `project.yml` to yours.

## License

MIT
