<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/wordmark-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/brand/wordmark-light.png">
    <img src="docs/brand/wordmark-light.png" width="240" alt="Morse">
  </picture>
</h1>

<p align="center">
  <strong>On-device dictation and an optional voice assistant for Mac.</strong><br>
  Hold <kbd>⌥ Space</kbd> to write in the app you’re using. Hold <kbd>⌃ ⇧ Space</kbd> to ask Morse for help.
</p>

<p align="center">
  <strong><a href="https://github.com/minor-inventions/morse-releases/releases/latest/download/Morse.dmg">Download for Mac</a></strong> ·
  <a href="#install">Homebrew</a> ·
  <a href="docs/guide.md">User guide</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <img src="docs/images/pill.gif" width="360" alt="The Morse menu bar app shows moving sound bars while listening and dots while processing speech.">
</p>

Morse lives in the menu bar. Speak a message, a note or a prompt and Morse pastes
it where you started. In a code editor, “use effect” becomes `useEffect`. In an
email, “use state funds” stays plain English.

**Dictation is free and works offline after setup.** You don’t need an account,
API key or subscription.

## Install

You’ll need **macOS 15 or later on Apple Silicon**. Open [Morse.dmg](https://github.com/minor-inventions/morse-releases/releases/latest/download/Morse.dmg),
drag Morse to **Applications** and launch it from there. You can also install with Homebrew.

```sh
brew install --cask minor-inventions/tap/morse
```

1. In [Morse 0.4.0](https://github.com/minor-inventions/morse/blob/v0.4.0/docs/guide.md), click **Set up dictation**.
   In [0.4.1-beta.666](https://github.com/minor-inventions/morse-releases/releases/tag/v0.4.1-beta.666), choose **Dictate text** and **Continue**.
   Allow **Microphone** for recording
   and **Accessibility** for automatic paste.
   Without Accessibility, use <kbd>⌘ V</kbd> to paste ordinary dictation yourself.
2. Let Morse download and prepare its first speech model (about 730 MB, or 440 MB in 0.4.0).
   You can skip polishing and Assistant setup.
3. Click in a note, hold <kbd>Option</kbd> + <kbd>Space</kbd>, speak and release.
   For hands-free dictation, tap once to start and again to finish. Press <kbd>Esc</kbd> to cancel.

[Fix a permission or paste problem](docs/troubleshooting.md) ·
[See what shipped](https://github.com/minor-inventions/morse-releases/releases/latest) ·
[Try the beta](docs/guide.md#beta-updates)

## Dictate in your own words

| Where | Try saying | What Morse writes |
| --- | --- | --- |
| In Xcode, with this file in the project | “app model dot swift” | `AppModel.swift` |
| In Notes | “Thank you new paragraph see you tomorrow period” | Thank you.<br><br>See you tomorrow. |
| In Notes, in one recording | “Let’s meet on Friday. Morse, replace Friday with Monday.” | Let’s meet on Monday. |

Morse can pick up file and function names from your open project and nearby code.
Add names in **Dictionary**, or choose **Fix a Word…** on a past dictation.
If you switch apps mid-sentence, Morse copies ordinary dictation instead of
pasting it into the new app.

[Voice edits](docs/guide.md#dictating) · [Custom vocabulary](docs/guide.md#your-words) ·
[Shortcut settings](docs/guide.md#switches-and-shortcuts) · [Speech and cleanup models](docs/guide.md#providers-and-cleanup)

## Ask Morse

**Computer tasks can click, type and send messages.** Watch each step. In
[0.4.0](https://github.com/minor-inventions/morse/blob/v0.4.0/docs/guide.md#do-it),
Morse can send a message when the countdown ends. Click **×** to cancel.
In 0.4.1-beta.666, Morse asks you to approve the specific message first.
If it can’t verify the draft, you send it yourself.
For a deletion or payment, click **×** during the three-second countdown
to cancel. [How computer tasks work](docs/guide.md#do-it)

### Mac commands in 0.4.1-beta.666

In **Settings → Assistant**, choose **Use Mac commands**. Hold
<kbd>Control</kbd> + <kbd>Shift</kbd> + <kbd>Space</kbd> and say “Open Calculator,”
or type it in **Assistant → Open Chat**. Opening an app needs no account or
screen recording. Typing works without microphone access.
With Accessibility enabled, try “Next tab”, “Previous tab” or “Open the find bar”
in a [supported browser](docs/guide.md#do-it). In Google Chrome, try “First tab” too.

### Questions and drawings

For questions, drawings and more complex tasks, choose an assistant model and
review what it can see.

> Draw a load balancer splitting 900 requests per second evenly across servers A, B and C.
>
> What if server B goes offline?

<p align="center">
  <img src="docs/images/traffic.png" width="430" alt="Morse draws a load balancer sending 300 requests per second to each of three servers.">
  <img src="docs/images/traffic-offline.png" width="348" alt="After the follow-up, B is offline and A and C each receive 450 requests per second.">
</p>

Expand a drawing in chat, float it beside your work or save it as a PNG.
You can also ask “Where’s the export button?” for a pointer on screen,
or “Find my invoice from last month” to search folders you’ve chosen.

## Meeting notes

**Available in 0.4.1-beta.666.** Choose **Settings → Meetings → Ask when a call starts**.
When you join a Zoom, Google Meet or Microsoft Teams call, Morse offers to record
your microphone and what your Mac plays. No bot joins the call. In other apps,
choose **Take notes now**.

Morse writes the transcript, summary and to-dos on your Mac. It deletes the audio
after saving the transcript. If transcription fails, the recording stays on your Mac
so you can retry or delete the meeting. [How meeting notes work](docs/guide.md#meetings)

## Privacy

- **Dictation** runs locally. Morse doesn’t save dictation audio. You can clear
  local text history or turn off saving. Speech models download over the internet,
  and release builds check for updates.
- **Polishing** is off by default. Try it on a practice draft with a local model,
  your ChatGPT plan or an API key. Cloud polishing sends text to your chosen
  provider. Provider charges and usage limits may apply.
- **Assistant** can send requests and conversation context to your chosen provider.
  Screen tasks can share screenshots and app controls. Calendar requests can
  share event details with the same provider. Screen Recording
  permission isn’t needed for dictation. Direct web searches open in your browser,
  which sends the query to Google or the site you name (GitHub, YouTube or Wikipedia).

Read [what leaves your Mac](docs/guide.md#privacy) and the [threat model](docs/security/threat-model.md)
before using Morse with sensitive information.

## Build from source

Install Xcode 27.1 or later. From the root of your clone, install the build tools and run the tests.

```sh
brew install xcodegen just
xcodebuild -downloadComponent MetalToolchain
just test
```

To launch **Morse Dev**, follow the [signing instructions](docs/development.md#build-it)
for your Apple Development team, then run `just run`. Morse Dev keeps its own
history and dictionary. [Importing data from Morse](CONTRIBUTING.md#working-on-the-code)
is optional.
The SwiftUI app lives in
[App](App/). [MorseKit](Packages/MorseKit/Sources/) handles speech, text insertion
and assistant tasks.

[Architecture](docs/development.md#where-things-live) · [Performance measurements](docs/quality/scoreboard.md) ·
[Documentation index](docs/README.md)

## Contributing

For a dictation bug, [open an issue](https://github.com/minor-inventions/morse/issues/new/choose)
with a made-up example of what you said, what appeared and which app you used.
For a security issue, [report it privately](SECURITY.md).

Before proposing a feature or sending a patch, read the [project scope](SCOPE.md)
and [contribution guide](CONTRIBUTING.md).

## License

Morse’s code uses the [MIT license](LICENSE). Provider marks belong to their
respective owners and are excluded from the MIT license. Morse bundles the icons
locally for identification. The Mac app includes
[license notices for its Swift packages](App/SwiftPackageNotices.txt).

Morse includes [Allo 1.2.5](https://github.com/joshpuckett/allo/releases/tag/v1.2.5)
by Josh Puckett under the [SIL Open Font License 1.1](App/Fonts/OFL.txt).
You don’t need to install the font. Code and diffs keep their fixed-width type.

<details>
<summary>Models, libraries and acknowledgements</summary>

- [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) (Apache-2.0) is an optional
  34 MB download for English dictation with [Silero VAD](https://github.com/snakers4/silero-vad)
  (MIT). See [the native runtime](Packages/TinyASR) for build instructions.
- [Parakeet Unified](https://huggingface.co/nvidia/parakeet-unified-en-0.6b), the default speech model, by
  NVIDIA. Licensed by NVIDIA Corporation under the
  [NVIDIA Open Model License](https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/).
  Morse downloads [Handy Computer's build](https://huggingface.co/handy-computer/parakeet-unified-en-0.6b-gguf)
  and runs it through [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) (MIT),
  [shipped with its licences](Packages/MorseKit/Sources/MorseShell/Resources/TRANSCRIBE-NOTICES.txt).
- Other [Parakeet](https://huggingface.co/FluidInference/bark-3.0-coreml) speech models in
  FluidInference's Core ML builds (CC-BY-4.0), among them Underdog Bark 3.0 Clean by Conway Research, which Morse calls
  Parakeet Clean, run through
  [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache-2.0).
- [Google BERT uncased L-4 H-256 A-4](https://huggingface.co/google/bert_uncased_L-4_H-256_A-4)
  (Apache-2.0), [fine-tuned for local intent routing](Tools/intent/README.md).
- [Gemma 4 E2B](https://huggingface.co/google/gemma-4-E2B-it) (Apache-2.0), in
  [mlx-community's 4-bit build](https://huggingface.co/mlx-community/gemma-4-e2b-it-4bit), run locally
  through [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm) for optional cleanup.
- [EmbeddingGemma 2](https://huggingface.co/google/embeddinggemma-2) (Apache-2.0), in
  [Minor Inventions’ 8-bit build](https://huggingface.co/minor-inventions/embeddinggemma-2-mlx-8bit)
  based on [MLX Community’s conversion](https://huggingface.co/mlx-community/embeddinggemma-2-8bit),
  for local app, document, image, video and audio search.
- [Cohere Transcribe Nano](https://huggingface.co/mlx-community/cohere-transcribe-2.0-nano-8bit)
  (Apache-2.0), run through [MLX Swift](https://github.com/ml-explore/mlx-swift) and
  [mlx-audio-swift](https://github.com/Neywa-Labs/mlx-audio-swift) (MIT).
- [Three.js](https://github.com/mrdoob/three.js) (MIT) for interactive 3D drawings.
- [Cua Driver](https://cua.ai/docs/cua-driver) for Do it, shipped with its licence.
- [Blood](https://github.com/anomalyco/blood) (MIT), the language of the core shared across platforms.
- [Sparkle](https://github.com/sparkle-project/Sparkle) for updates,
  and [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) for the key picker.

</details>

<details>
<summary>Provider icon sources</summary>

- [OpenAI API](https://platform.openai.com/favicon-platform.png)
- [Anthropic](https://anthropic.com/images/icons/favicon-32x32.png)
- [Gemini](https://www.gstatic.com/lamda/images/gemini_sparkle_4g_512_lt_f94943af3be039176192d.png)
- [Ollama](https://ollama.com/public/icon-64x64.png)
- [OpenRouter](https://openrouter.ai/favicon/glyph.png)
- [LM Studio](https://lmstudio.ai/assets/marketing/logo-192x192.png)
- [Groq](https://groq.com/apple-touch-icon.png)
- [ChatGPT](https://chatgpt.com/cdn/assets/startup-v2/optimized/assets/favicon-48x48.7d42b2e65f.png)

</details>
