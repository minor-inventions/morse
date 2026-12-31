# Troubleshooting

When something goes wrong, `!` appears beside Morse’s face in the menu bar.
The pill, or the notch on a screen that has one, says what happened, usually with a button
that fixes it. This page covers what that button can’t.

## Permissions

Return to **Settings → Set up Morse** to check access. macOS lists these permissions
in System Settings → Privacy & Security.

- **Microphone**, to hear you.
- **Accessibility**, to press ⌘V in the app you're in. Without it Morse copies ordinary
  dictation for you to paste yourself. It discards private dictation. A modifier on
  its own as the dictation key (Right ⌥, Fn) also needs this permission for macOS to
  tell Morse the key was pressed.
- **Photos**, only if you search Apple Photos.
- **Screen & System Audio Recording**, only for the other side of a call in meeting notes.

Searching for an app or a file needs none of these. macOS may ask before Morse reads a folder you chose.

**Morse is on in the list but it still doesn't work.** Check that the row matches
the app you opened. Morse and Morse Dev have separate permissions. Choose **Already
listed?** then **Already on?** in the helper and reopen Morse. If access is still missing after a restart,
check that you’re running the copy in Applications. An older copy signed differently
can leave a stale row. Remove that row with −, add the current copy and turn it on.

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
- **Dictation is off.** Open **Dictation** and check the switch beside the title. When it’s
  off, other apps can use the saved shortcut.
- **A shortcut clash.** If another app uses ⌥Space (ChatGPT's companion window does, and
  launchers like Alfred or Raycast often do) or ⌃⇧Space, pick another key in **Settings → Shortcuts**.
  Morse refuses a key macOS itself uses or Morse already has, but it can't see
  other apps' shortcuts: if a key does nothing, another app probably holds it.
- **A modifier worked until you switched apps.** If you change apps before a tap
  or hold starts recording, release the key and try again in the intended app.

## Search opens nothing

- **No files show up.** File search is off until you set it up in **Settings → Search this Mac**. Apps work without it.
- **⌃⇧Space does nothing.** If you had no shortcut for the Assistant in an earlier version, search has none
  either. Set one in **Settings → Shortcuts**.

## The text didn't paste

- **Morse copied the text.** Check Accessibility above. Morse also copies ordinary
  dictation if you switched apps or it couldn't verify the starting app, including when
  no app is active, as just after unlocking the Mac. Click
  where you want the words and press ⌘V. If another dictation replaced the copy,
  open History and copy the earlier one.
- **It landed in the wrong window, or nothing appeared.** Morse can't tell two fields,
  tabs or windows in the same app process apart. For ordinary dictation, select the
  intended field and paste the text from History.
- **Nothing copied or pasted.** Morse discards private dictation if it can't paste
  safely. Check Accessibility, focus the intended field and dictate again.
- **Microphone disconnected.** Check the input device in System Settings → Sound.
  If the pill says “Partial text copied”, paste it somewhere you can review it first.
  Morse never pastes a fragment automatically or saves it in History.
- **A non-QWERTY keyboard.** Morse finds the key that types V on your layout, so Dvorak and
  AZERTY work. If you use a layout where no key types V, it presses the QWERTY one.
- **Morse never presses Return.** In a terminal or a chat box the text waits for you, so
  you can read it before it runs or sends.

## The text came out wrong

- **`localhost 3000` instead of `localhost:3000`.** These fixes only happen in terminals,
  code editors and the Claude and ChatGPT apps. In a browser, Notes or Mail, what you said
  stays as you said it, and that includes claude.ai and chatgpt.com in a browser.
- **It changed a word you said.** Right-click the dictation in the menu bar popover
  and choose **Fix a Word…**, or add your spelling in **Dictionary**.

Still stuck? Open an issue (see [CONTRIBUTING.md](../CONTRIBUTING.md)) with what you did, what happened,
and the lines from `/usr/bin/log show --last 5m --predicate 'subsystem == "fyi.savi.morse"'`.
Those lines never contain what you said.
