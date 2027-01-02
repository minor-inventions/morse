<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/wordmark-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/brand/wordmark-light.png">
    <img src="docs/brand/wordmark-light.png" width="240" alt="Morse">
  </picture>
</h1>

<p align="center">
  <strong>On-device dictation, meeting notes and search for Mac.</strong><br>
  Hold <kbd>⌥ Space</kbd> to write in the app you’re using. Press <kbd>⌃ ⇧ Space</kbd> to find an app or a file.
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
it where you started. Morse uses names like `OpenWhispr` in the focused window
as temporary spelling hints, using Accessibility without taking screenshots.
In a code editor, “use effect” becomes `useEffect`. In an
email, “use state funds” stays plain English.

**Dictation is free and works offline after setup.** You don’t need an account,
API key or subscription.

## Install

You’ll need **macOS 15 or later on Apple Silicon**. Open [Morse.dmg](https://github.com/minor-inventions/morse-releases/releases/latest/download/Morse.dmg),
drag Morse to **Applications** and launch it from there. You can also install with Homebrew.

```sh
brew install --cask minor-inventions/tap/morse
```

On Omarchy, local dictation and meeting notes are in beta. [Install them with pacman](Omarchy/README.md#install).

1. In [Morse 0.4.0](https://github.com/minor-inventions/morse/blob/v0.4.0/docs/guide.md), click **Set up dictation**.
   In [0.4.1-beta.666](https://github.com/minor-inventions/morse-releases/releases/tag/v0.4.1-beta.666), choose **Dictate text** and **Continue**.
   Allow **Microphone** for recording
   and **Accessibility** for automatic paste.
   Without Accessibility, use <kbd>⌘ V</kbd> to paste ordinary dictation yourself.
2. Let Morse download and prepare its first speech model (about 570 MB, or 440 MB in 0.4.0).
   You can skip polishing.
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

## Search this Mac

**In builds from source, and in the next beta.** Press <kbd>Control</kbd> +
<kbd>Shift</kbd> + <kbd>Space</kbd>, type part of an app’s name and press
<kbd>Return</kbd> to open it. Or ask what was said in a meeting, and open it where
it was said. Neither needs setup.

To find files, photos and recordings too, choose **Set up search…** and pick
the folders Morse may look in. After a one-time model download, you can also
describe what you want, like “invoice from last month” or “photo of a red bicycle”,
and find meetings by what was meant, not only the words.
The search runs on your Mac. [How search works](docs/guide.md#search)

Morse 0.4.1-beta.666 and earlier used this shortcut for the Assistant, which
clicked through apps and answered questions. [Why it’s gone](.out-of-scope/assistant.md)

## Meeting notes

**Available in 0.4.1-beta.666.** Choose **Settings → Meetings → Ask when a call starts**.
When you join a Zoom, Google Meet or Microsoft Teams call, Morse offers to record
your microphone and what your Mac plays. No bot joins the call. In other apps,
choose **Take notes now**.

In the Mac and [Omarchy](Omarchy/README.md#meetings) source builds, press <kbd>Ctrl Shift B</kbd>
to mark what someone just said. Press <kbd>Ctrl Shift N</kbd> for a private note and again to open the floating notepad.
After the call, find those moments in **Meetings → All marks**.

Morse writes the transcript, summary and to-dos on your Mac. You can choose a model from
ChatGPT or another provider for summaries instead, which sends it the transcript with emphasis on marked lines. Private notes stay on your Mac. Morse deletes the audio
after saving the transcript. If transcription fails, the recording stays on your Mac
so you can retry or delete the meeting. In the next beta, you or your agent can search every meeting
with the `morse` command. [How meeting notes work](docs/guide.md#meetings)

## Privacy

- **Dictation** runs locally. Morse doesn’t save dictation audio. You can clear
  local text history or turn off saving. Speech models download over the internet,
  and release builds check for updates.
- **Polishing** is off by default. Try it on a practice draft with a local model,
  your ChatGPT plan or an API key. Cloud polishing sends text to your chosen
  provider. Provider charges and usage limits may apply.
- **Search** runs locally. Morse reads only the folders and photo library you choose. An agent you connect
  to your meetings sends what it reads to its model’s provider.

Read [what leaves your Mac](docs/guide.md#privacy) and the [threat model](docs/security/threat-model.md)
before using Morse with sensitive information.

## Build from source

For Omarchy, see its [build guide](Omarchy/README.md#build-from-source).

### Mac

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
[App](App/). [MorseKit](Packages/MorseKit/Sources/) handles speech, text insertion,
meeting notes and search.

[Architecture](docs/development.md#where-things-live) · [Performance measurements](docs/quality/scoreboard.md) ·
[Public evaluations](docs/development.md#public-evaluations) ·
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
- [Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra) by Moondream, in
  [FluidInference's Core ML build](https://huggingface.co/FluidInference/parakeet-ultra-coreml) (CC-BY-4.0), run through
  [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache-2.0).
- [OpenWhispr Text Edit 0.8B](https://huggingface.co/OpenWhispr/openwhispr-text-edit-0.8b-GGUF)
  (AGPL-3.0), a separate 529 MB Q4_K_M download for local dictation cleanup on Mac and Omarchy.
  The [cleanup worker](Cleaner/) runs it with [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT).
- [Gemma 4 E2B](https://huggingface.co/google/gemma-4-E2B-it) (Apache-2.0), in
  [mlx-community's 4-bit build](https://huggingface.co/mlx-community/gemma-4-e2b-it-4bit), run locally
  through [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm) for meeting notes and revisions on Mac.
  Omarchy uses the optional [Q4_0 build](https://huggingface.co/ggml-org/gemma-4-E2B-it-GGUF)
  with llama.cpp for offline meeting summaries.
- [EmbeddingGemma 2](https://huggingface.co/google/embeddinggemma-2) (Apache-2.0), in
  [Minor Inventions’ 8-bit build](https://huggingface.co/minor-inventions/embeddinggemma-2-mlx-8bit)
  based on [MLX Community’s conversion](https://huggingface.co/mlx-community/embeddinggemma-2-8bit),
  for local app, document, image, video, audio and meeting search on Mac.
  Omarchy uses [Unsloth’s Q8_0 build](https://huggingface.co/unsloth/embeddinggemma-2-GGUF)
  with llama.cpp for [local meeting search](Omarchy/README.md#search-your-meetings).
- [Cohere Transcribe Nano](https://huggingface.co/mlx-community/cohere-transcribe-2.0-nano-8bit)
  (Apache-2.0), the default speech model, run through [MLX Swift](https://github.com/ml-explore/mlx-swift) and
  [mlx-audio-swift](https://github.com/Neywa-Labs/mlx-audio-swift) (MIT).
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
