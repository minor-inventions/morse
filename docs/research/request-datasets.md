# What people ask a computer to do: public data

Is there data on what people say to a computer, to test Do it on or train with? Looked 2026-12-23. "Measured" is ours;
the rest is each source's own claim, read from its page or files that day.

**Answer:** yes for testing, and enough to change what we build next. No public set has real people talking to a Mac. The
nearest are a browser's voice logs, phrases written by the public, and a spoken Mac benchmark that came out this month.

## The sets worth using

| Set | What's in it | Terms | Good for |
|---|---|---|---|
| [DuplexCUA-Bench](https://github.com/cybopal/full-duplex-cua-bench) (December 2026) | 274 spoken English items in 14 Mac apps, with hesitations, changes of mind, side talk and "stop". Skydive passes 85.0% of the Mac ones | Evaluation only: no training, no sharing. Accept the terms with a Hugging Face account | Comparing Do it with Skydive |
| [Firefox Voice](https://github.com/mozilla-extensions/firefox-voice) (2020) | About 290 example phrases, and [a paper](https://juliacambre.com/CHI_2021__Firefox_Voice.pdf) with counts from real use | MPL-2.0 (code and phrases). The recordings and logs aren't public | What people really ask, and short commands |
| [MASSIVE](https://huggingface.co/datasets/AmazonScience/massive) | 11,514 English training phrases for a home assistant, written by the public; 51 languages | CC BY 4.0 | How people word calendar, email, list, music and volume requests |
| [AgentNet](https://huggingface.co/datasets/xlangai/AgentNet) | 22,532 tasks people did on a computer, 5,168 on a Mac, with screens and steps | MIT | Training a model. Whole tasks |
| [ShortcutsBench](https://github.com/EachSheep/ShortcutsBench) | 5,220 Apple Shortcuts people shared, and their actions | Apache-2.0; each shortcut has its own author | Which app actions people automate |
| [Talk2Agent](https://huggingface.co/datasets/tterumiimurett1/Talk2AgentBench) | 351 desktop tasks read aloud, five people each | None stated: ask first | Hearing file names and paths right |
| [MacAgentBench](https://github.com/JetAstra/MacAgentBench) | 676 Mac tasks in 25 apps, checked by code | The paper says CC BY 4.0 and Apache-2.0; not checked in the repo | Whole Mac tasks |

[Voice-Command-Sentences](https://huggingface.co/datasets/danielrosehill/Voice-Command-Sentences) (24,281 desktop commands, CC BY 4.0) was mostly written by a
model for one person, so it says little about what people ask. [GUIrilla](https://huggingface.co/datasets/macpaw-research/GUIrilla-Task) is non-commercial.

## What they show

**People ask for short, everyday things.** The ten most used Firefox Voice commands over two months of 2020 (57,424 requests;
14,064 installs): search 53%, go to a page 16%, play music 5%, find on the page 3%, read aloud 3%, find a tab 2%, close a
tab 2%. Search was also where anything it didn't understand went, and it was a browser, so the Mac's own mix will differ.

**What models train on isn't how people talk.** AgentNet's Mac tasks have a median of 33 words and 18 steps, "In Spotify, go to the
playlist…, click on…": 35% say "click", and 3% are eight words or fewer. Training on it as it comes would teach following
click scripts.

**The same areas keep coming up.** In MASSIVE, calendar is 15% of phrases, music and other audio 14%, email 8%, lists 5%, alarms 3%, volume 3%.
Its authors chose the mix, so that's coverage, not use. In shared Shortcuts, common app actions include opening apps, web pages,
photos, files, volume, brightness, messages and email.

## Morse on 150 of these phrases

`evals/phrases.json`: 66 Firefox Voice phrases picked by hand, and 84 MASSIVE phrases drawn at random from calendar, email, lists, alarms,
music and volume. One run through `App/RequestEval.swift` on main (3d1df4e5) with gpt-6-luna, on its made-up Mac: an empty Finder,
nothing opened. Measured.

- **It understands most of them.** 116 were treated as something to do, 22 as something to look at, 11 got a text reply, nearly all asking for
  a missing detail, and 1 failed. Whether each plan would work isn't scored: the made-up Mac has no browser page, calendar or Clock.
- **Almost none are instant.** Morse finished 4 without the online model, and one of those was wrong ("google find and play
  florida georgia line" became a web search). About 38 need only one key press or a volume change: next tab, close window, scroll
  down, pause, mute. Freefall does many of these with no model.
- **The rules read some commands as app names.** "Go to the first tab", "open private window" and "open downloads" first tried to open an
  app with that name.
- **Volume probably doesn't work.** The model pressed F10, F11 and F12. Sent by an app those are plain function keys, and F11 usually
  shows the desktop. `MorseDo` has nothing for volume. Not tried on a real Mac.
- **It may repeat a key.** For "close tab" and "scroll down" the plan pressed the key and never said it was done, so it pressed again each turn. The
  made-up screen never changes, which invites that. Check on a real Mac, since a second ⌘W closes another tab.
- **Email, lists and alarms stop to ask.** "Email Gary" can't look up Gary, and there's no direct route to Reminders or Contacts.

## What follows

1. Try volume and "close tab" on a real Mac, and fix what's wrong.
2. Handle tabs, windows, scrolling, playback and volume with no model.
3. After Mail, give Do it Reminders and Contacts.
4. Run DuplexCUA-Bench. It needs its terms accepted and a spare Mac on macOS 26 with about 80 GB free after a 23 GB download.
5. Keep AgentNet for the day we train a model, with its instructions rewritten as speech.

Phrases: Firefox Voice (Mozilla, MPL-2.0), with "query" made "jazz" in one, and MASSIVE (Amazon, CC BY 4.0), unchanged.
