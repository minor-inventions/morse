# macOS facts for Morse's UI

Limits that decide designs before anyone draws them. Check a fact against the current
macOS before leaning on it hard; add new ones here with their source when a loop finds them.

## The menu bar

- **Room is short.** The menu bar is 24 pt tall on displays without a notch, taller on
  notched MacBooks. On notched Macs, status items that don't fit beside the notch are
  hidden with no warning. Keep the mark narrow (a few characters or one 16–18 pt image).
- **It isn't always there.** Full-screen apps and "Automatically hide the menu bar" hide it
  until the pointer reaches the top. A mark-only listening signal is invisible exactly when
  someone dictates into a full-screen editor or terminal.
- **Every display can have one.** With separate Spaces per display, the status item shows
  on each menu bar; the popover opens on the display you clicked.
- **What a status item can show** is a short text or a template image. Template images
  tint themselves for light, dark and highlighted. A SwiftUI `MenuBarExtra` label is
  re-rendered on change, not animated frame by frame; a moving mark needs an AppKit
  `NSStatusItem` with its own drawing.
- **macOS shows its own mic dot.** While any app uses the microphone, macOS puts an orange
  indicator in the menu bar and names the app in Control Center. Morse can't hide it and
  shouldn't fight it; Morse's own signal is about *Morse's* state (listening, working).

## Popover and windows

- **`MenuBarExtra(.window)`** opens a borderless panel under the mark and closes on a click
  outside. SwiftUI has no public call to open or close it from code (our snapshot driver
  clicks the status button). Anything that must appear on its own needs a separate panel.
- **No Dock icon (`LSUIElement`).** No app menu, no ⌘Tab entry, and new windows open behind
  the active app unless Morse activates itself (see `MainWindow.open` in `App/Windows.swift`).
- **The focus rule.** Whatever app has key focus receives the paste. A window that becomes
  key, or Morse activating, sends the paste to the wrong place. Anything shown while
  dictating must be an `NSPanel` with `.nonactivatingPanel` that never becomes key.
- **Settings convention** since macOS 13: a sidebar of sections and grouped forms, opened
  with ⌘,. Users expect System Settings' look; anything else reads as a web app.

## Permissions

- **Microphone**: one system alert (`AVCaptureDevice.requestAccess`), worded with our
  `NSMicrophoneUsageDescription`. After "Don't Allow", only System Settings can change it.
- **Accessibility** (needed to paste): there's no in-app grant. Asking shows a system alert
  that points to System Settings → Privacy & Security → Accessibility, where the user flips
  a switch. The app isn't told when it's granted; it has to check again
  (`AXIsProcessTrusted`). Deep link:
  `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`.
- **Grants follow the code signature.** A differently signed build loses them (`AGENTS.md`).
- **Every extra permission is another scary dialog.** Notifications need one too, so
  Morse doesn't use notifications.

## Keys

- **Secure input blocks global keys.** While a password field has focus, or a terminal has
  "Secure Keyboard Entry" on, apps can't see global key presses, so the dictation key
  silently does nothing. Developers live in terminals; the UI has to explain this when it
  happens, not leave the key dead.
- **The Fn/Globe key** may already be taken by macOS (emoji picker, input source,
  Dictation). See the note in `ShortcutsSettings`.

## Where text goes

- **Caret position** comes from Accessibility (`AXSelectedTextRange` and
  `AXBoundsForRange`). Native text views report it; many Electron apps, terminals and
  browsers report nothing or the wrong place. A design that anchors to the caret needs a
  fallback position.

## Accessibility settings to honor

- Reduce Motion (`NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`): no movement,
  at most a cross-fade.
- Reduce Transparency and Increase Contrast: system materials and colors handle these if we
  use them; custom blurs and colors don't.
- VoiceOver: every control needs a label; a state change worth seeing is worth announcing.
