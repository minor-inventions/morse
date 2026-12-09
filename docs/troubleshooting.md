# Troubleshooting

When Morse goes wrong, the menu bar mark turns into `!` and the pill at the bottom of the
screen says what happened, usually with a button that fixes it. This page covers what
that button can't.

## Permissions

Morse needs two, both in System Settings → Privacy & Security:

- **Microphone**, to hear you.
- **Accessibility**, to press ⌘V in the app you're in. Without it Morse copies the text
  instead, and the pill says "Copied, not pasted." Press ⌘V yourself, then turn Morse on
  under Accessibility. A modifier on its own as the dictation key (Right ⌥, Fn) also needs
  it: without it macOS never tells Morse the key was pressed, and the pill says "Allow
  Accessibility so … reaches Morse."

**Morse is on in the list but it still doesn't work.** This happens after updating or
reinstalling. Select Morse in the Accessibility list, remove it with −, then turn it on
again (or quit and reopen Morse). macOS ties the grant to the exact copy of the app it
was given to.

## The microphone

- **"No sound from the microphone."** Morse heard nothing at all. Check the input in System
  Settings → Sound → Input: the level should move when you talk. A muted headset, or a
  Bluetooth headset that just switched to another device, is the usual cause.
- **"Morse isn't allowed to use the microphone."** Turn Morse on in Privacy & Security →
  Microphone, then try again.
- **"Didn't hear anything."** The mic worked, but it was quiet. Morse doesn't send silence
  to the speech model, since it invents words from silence. Talk a bit closer, or hold the
  key a moment longer before speaking.
- **"Couldn't start the microphone."** Another app may have the input device locked (some
  video call apps do). Quit it or pick another input, then try again.

## The key does nothing

- **The pill shows a lock.** macOS's secure input is on, which hides key presses from
  every app but the one in front. Password fields turn it on while they have focus.
  Terminal's Secure Keyboard Entry (Terminal menu) and some password managers turn it on
  for as long as they run. Click out of the password field, or turn the setting off.
- **A shortcut clash.** If another app uses ⌥Space (ChatGPT's companion window does, and
  launchers like Alfred or Raycast often do) or ⌥⇧Space, pick another key in Settings → Keys.
  Morse refuses a key macOS itself uses or the other action already has, but it can't see
  other apps' shortcuts: if a key does nothing, another app probably holds it.
- **⌥⇧Space does nothing.** The assistant's keys and its wake word work only while a brain
  is picked in Settings → Assistant.

## The text didn't paste

- **It landed in the wrong window.** Click where it should go and press ⌘V: the last
  dictation pastes again. It stays on the clipboard after every paste (but not after
  one into a password field, which puts your clipboard back), so copy what you need again
  after dictating.
- **Nothing appeared, no `!`.** The app in front may not have had a text field selected.
  Click into the field and press ⌘V.
- **"Copied, not pasted."** Accessibility is off. See Permissions above.
- **A non-QWERTY keyboard.** Morse finds the key that types V on your layout, so Dvorak and
  AZERTY work. If you use a layout where no key types V, it presses the QWERTY one.
- **Morse never presses Return.** In a terminal or a chat box the text waits for you, so
  you can read it before it runs or sends.

## The text came out wrong

- **`localhost 3000` instead of `localhost:3000`.** These fixes only happen in terminals,
  code editors and the Claude and ChatGPT apps. In a browser, Notes or Mail, what you said
  stays as you said it, and that includes claude.ai and chatgpt.com in a browser.
- **It changed a word you said.** Click it in the menu bar popover to fix it for next
  time, or add it in Settings → Words.

Still stuck? Open an issue (see [CONTRIBUTING.md](../CONTRIBUTING.md)) with what you did, what happened,
and the lines from `/usr/bin/log show --last 5m --predicate 'subsystem == "fyi.savi.morse"'`.
Those lines never contain what you said.
