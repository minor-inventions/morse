# Assistant research

What's left of the assistant's research tools (the rest, and their results, are in the history:
[`e83d904`](https://github.com/minor-inventions/morse/tree/e83d904/research/assistant)). Never
linked into the app.

| Folder | What it does |
|---|---|
| `mock/` | Renders a mock Mac window offscreen with real AppKit controls: `mock.png` (2880 × 1800) and `elements.json`, every control's label and frame. `LiveAssistantTimingTests` sends it as the screen (`just assistant-timing`). |
| `locator/` | The pointing benchmark for `MorseLocator`: mock windows and ScreenSpot-Pro's macOS screens through Morse's locator (`morse-locate`). How to run it and the results: [`docs/research/assistant-locator.md`](../../docs/research/assistant-locator.md). |
