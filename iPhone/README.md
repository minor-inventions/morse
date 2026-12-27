# Morse for iPhone

Local development experiment for iOS 26 or later. The iPhone project builds separately from the Mac app.
Both apps use the local Swift package in `Packages/MorseShared`. `MorseDesign` holds brand colors and dimensions,
`MorseCompanion` draws and animates the character, `MorseModelCore` provides Keychain and HTTP access,
`MorseChatGPT` handles sign-in, model lists and replies, and `MorseSafety` decides which controls need asking first.
The Live Activity links only the first two. The app and Mac sidebar share the same wordmark,
face geometry, expressions and greeting. Keep device control, audio capture and ActivityKit in the iPhone project.

On a Mac with Xcode 27, XcodeGen and rustup (`brew install rustup`), run `just phone-gen` from the repo root.
It builds the Rust library in `Device`, then the project. Open
`iPhone/MorsePhone.xcodeproj`, choose a paid development team and a paired iPhone, then run the MorsePhone scheme.
Sign MorsePhone, its MorseLiveActivity widget extension and its MorseRoute VPN extension for the same phone and team.
The team needs the Network Extensions capability for MorsePhone and MorseRoute, so a wildcard profile won’t do.
This app uses private testing interfaces and is for local development only. Keep it out of distribution builds.

## Set up iPhone control

Morse taps and types with Apple’s developer tools, which iOS drops when it restarts. On iOS 27 or later Morse gets
them back by itself, without a Mac. Join Wi-Fi, tap **Set up iPhone control**, then **Set Up**:

1. Allow Local Network. Open Settings → Privacy & Security → Developer Mode, choose **Morse**, approve it and come back.
   This pairs the iPhone with itself, once.
2. Allow the VPN. It’s called **Morse setup** and only connects this iPhone to itself. Morse turns it off once the tools
   are installed, and it turns itself off within four minutes. It also turns off any other VPN, like Tailscale. iOS
   doesn’t let Morse turn that back on, so do it yourself after.

After a restart, the next command that needs the tools does step 2 again without asking, on Wi-Fi. If you’ve turned on
another VPN since, Morse leaves it alone and asks you to tap **Set up iPhone control** again. Leaving Morse while it
gets ready stops the command.

Morse downloads Apple’s developer image once (20 MB) from a public mirror on GitHub, or jsDelivr if that’s blocked.
It only accepts the files in Xcode 27.3 (27C47), by their checksums, and keeps them. Apple signs the image for this
iPhone each time: Morse sends `gs.apple.com` the chip’s identifiers and a one-time number from iOS. The pairing stays in
this iPhone’s Keychain. To revoke it, remove Morse under Developer Mode.
Morse installs only when iOS says there’s no image, and never removes one.

On iOS 26, or if setup can’t finish, connect the iPhone to Xcode to prepare it.

`Device` and `Route` are adapted from [Mobile Dive](https://github.com/PallavAg/mobile-dive); see `Device/licenses`.

## Start a command

Tap the waveform or use **Talk to Morse** in Shortcuts. It opens Morse in the foreground.
The screen shows your last 30 requests and how each went. They stay on this phone. To remove them, tap the account
button, then **Clear recent requests**.
Speak and pause. After hearing words followed by about 1.1 seconds of quiet, Morse stops the mic
and runs the final transcript once. Tap the checkmark to finish sooner or the X to discard the command.
Incomplete transcripts never run automatically. For a typed command, tap the keyboard, then the up arrow.

- For the Home Screen, open Shortcuts → Library → Morse, hold **Talk to Morse**, then choose **Add to Home Screen**.
- For Control Center, save a shortcut containing the **Talk to Morse** action.
  Add the **Shortcut** control in Control Center and choose that shortcut.

Morse asks for microphone and speech recognition access. It requires on-device US English recognition.
If unavailable, typing still works.
Leaving the app cancels voice capture. An unfinished recording times out after 30 seconds.

When enabled in iOS, a Live Activity shows progress on the Lock Screen and Dynamic Island
while Morse works in another app. On Duo the face stands upright above the bars when the Island runs down the side.
When the Island moves to the top, the face lies horizontally beside the three bars, as on other iPhones.
When iOS shows Morse in a small circle alongside another activity, the face stays horizontal. Hold the
Island to see the current step and a Stop button. When Morse finishes, the Island opens
with the result for a few seconds, and the Lock Screen keeps it for a minute.

While listening, three bars replace the logo’s dot in the app. They show recent microphone
levels. The Live Activity receives the current step, Morse’s question or answer, and three rounded loudness values,
never audio or transcripts. iOS may hide the Island activity while Morse
is open or show changes less frequently than the in-app meter.
The microphone never runs in the background.

## Use a ChatGPT plan

Tap **Connect ChatGPT** → **Continue with ChatGPT** and grant access in Safari. Sign in on this phone
separately from the Mac. Morse saves tokens in this iPhone’s Keychain. Choose from the models your
workspace lists, starting with the first one. Tap the model name to change it or sign out.

Built-in commands run locally unless Calculator needs the ChatGPT fallback described below.
While connected, other requests go to OpenAI using your plan or credits. Each includes your request,
the date and time, and up to five requests made in the last hour while signed in to this account.
These can include local commands, answers and results. Older entries and requests made while signed out stay on this phone.
While using an app, Morse also sends the screen text, a picture and the steps so far.
Speech is turned into text on the phone. Requests use `store: false`.
There is no API key fallback.

## Use any app

Ask for something, like “Add milk to my reminders” or “Put Kate’s number from Contacts in a note”. Morse knows
nothing about these apps. It opens one, reads the names of everything on screen and takes a picture, asks ChatGPT for the
next steps, acts, and looks again until the screen shows it’s done. It finds things by name, or by a spot in the picture
when an app doesn’t name its controls. It can tap, hold, swipe, scroll, type, replace text in single-line fields, press Return, and turn
picker wheels and sliders.

- The common apps in `Sources/PhoneApp.swift` open straight away. For the rest Morse tries the Home Screen icon
  or searches Spotlight for an exact match. It waits for keyboard focus and clears any previous query before typing.
  It types only into iOS’s own search box: a focused field in Spotlight, or one named `SpotlightSearchField` in another
  of Apple’s apps, which may be how iOS 27.3’s “Search or Ask” appears. It never types into another app’s field, and
  looks for the box only in Apple’s apps, never Wallet or Passwords. While it waits, it notes in the phone’s system log
  (subsystem `fyi.savi.morse.phone`, category `search`) which apps iOS lists in front and what each of Apple’s apps has
  focused: its type and name, and its placeholder only if it’s a search box. Other apps appear only as “another app”, and
  what’s typed in a field is never noted. None of this goes to ChatGPT. On a rotated Duo it swipes down on the right to open Spotlight because Home Screen taps can miss.
  Wallet and Passwords are left to you.
- If another app opens after a tap, Morse asks before reading its screen and continuing there.
- When it needs something only you know, it comes forward and asks. If you spoke the request it listens for the answer,
  then goes back and continues. It waits two minutes.
- Morse asks before a horizontal swipe because some apps use it to archive or delete a row.
- Morse asks before it taps anything that sends, deletes, buys, shares or signs in, anything that neither
  the app nor ChatGPT can name, and Return outside a search or text area. It comes forward with **Stop** and **Continue**.
- It never types in a password field, and never answers a permission prompt. If iOS asks you something,
  answer it. Morse waits about a minute, then stops.
- Leaving the app stops the task. So does Stop, in Morse or in the Dynamic Island.
- iOS allows about 30 seconds in the background. Morse asks the testing service to keep it running until the task ends. If
  that’s refused it asks for a continued task, which iOS shows with its own stop button.
- Morse asks for quick thinking and sends a picture. If the chosen model refuses, it tries without the first, then without both.
  If the connection drops during a task, it asks once more.

## What works in this prototype

- “What’s 47 times 83?” calculates in Morse. Use two whole numbers from 0 to 9999 written as digits,
  with plus, minus or times.
- “Open Notes” brings an app forward without ChatGPT. It works for every app in `Sources/PhoneApp.swift`.
- “Open Calculator and do 2x2” and “Open Calculator and calculate 47 times 83” work locally
  and enter the expression in Apple’s Calculator. Morse clears a number left on screen first, then checks the answer.
  If it can’t find the keys and ChatGPT is connected, it tries again the way it uses any other app.

Opening an app uses its fixed bundle identifier, with URL fallbacks for Notes, Maps and Calendar.
It does not start a test session. Both launch methods depend on iOS support and the app being installed.

Controlling an app is experimental. It uses the phone’s local developer image and asks iOS for
automation access. It needs Developer Mode. It can try a fresh session when
the shared one times out or is invalidated. Morse checks for a way to turn off automation before
starting. On systems without a direct stop method it can close its own test connection and wait
for iOS to confirm closure. If confirmation is missing, Morse blocks further control
until the connection closes or the app restarts.
For a reopened session it temporarily redirects XCTest’s session lookup in the Morse process
and rebuilds the local test device so it uses the new connection.
Morse also turns on XCTest's UI testing configuration in its own process, and reads and taps
only from the main thread. XCTest refuses both without them. It turns off XCTest’s habit of
tapping through permission prompts, and won’t run if it can’t.
For a tap by name Morse looks again, finds the same control by its kind and name, and checks with iOS that a tap
there would reach it. If it’s gone, covered or scrolled away, nothing is touched.
For a spot in a picture, Morse checks that the screen’s readable contents and layout still match. Home Screen icons are the exception: XCTest
calls them all unreachable, so Morse goes by the exact name and its place on the screen. XCTest normally waits for an app to
go quiet around every touch, which can take a minute or more when a tap opens another app, and gives it five seconds to confirm
each touch. Morse skips the first wait and shortens the second to a fifth of a second. It looks until two looks agree, and for up to
about two seconds if nothing has changed yet.
XCTest calls a folding iPhone's cover its main screen even while the phone is open. The Home Screen can list
both displays' icons and report the cover's dimensions. Morse checks which display most windows fill and
ignores controls on the other display. It logs which screen it chose and why, and right before and after each touch and
picture which screen it went to and how long it took, under the subsystem `fyi.savi.morse.phone`, category `screens`. The log has no app names,
text or places on screen, and stays in the phone’s system log unless you share a sysdiagnose. If an unnamed field moves when the keyboard appears and Morse can’t identify it again, it leaves the text alone. Morse never repeats a tap that may have landed.

## What’s been tested

Setting up without a Mac hasn’t been tried on an iPhone yet. Checks cover the VPN’s packets, the download, Apple’s replies
and finding the pairing service. In a simulator, Morse paired with a stand-in for the phone. With the VPN left out, it also
got a real signature from Apple and sent the whole image to a stand-in for iOS’s installer. A simulator can’t run the VPN,
load Apple’s tools or keep Morse running behind Settings for more than about 30 seconds.

On the iOS 27.1 Duo simulator, a separate test harness opened Spotlight, replaced a previous query
and launched Safari with the phone folded and open. We also checked rotated search and the Dynamic
Island layout with Morse alone and alongside another activity. A spoken command through ChatGPT
and cross-app control on a physical Duo still need verification. So does search on a physical Duo: which app
shows “Search or Ask”, and whether its box is named `SpotlightSearchField`. If a folded Duo goes dark during a task, take a sysdiagnose right away
and check the `screens` log for the screen Morse was aiming at and for a touch or picture that started and never finished.
The `search` log shows where “Search or Ask” was. On the phone, follow a link into
another app and check that Morse asks before reading the new screen. Choose Stop and verify that
the automation indicator disappears.

Local commands need no connection to a Mac or a VPN while running. On a prepared phone, test with
USB unplugged, Wi-Fi off and Tailscale connected. Open Notes, then try the Calculator example
twice, returning to Morse between attempts. Check the result on the
phone each time and confirm the automation indicator goes away.

Run `just phone-test` for the command checks. On a Mac it also tests shutdown and reopening
with simulated sessions, and setup’s VPN, download and signature. `just phone-device-test` checks the Rust library.
For changes to `Packages/MorseShared`, also run `just test` for the Mac
and build the iPhone app and widget in Xcode after `just phone-gen`.
The loop that uses apps (`PhoneRun`) and what it reads (`PhoneScreen`) have no iPhone dependencies, so the checks run them
against a pretend phone. A simulator can check shortcut launch, permission errors and typed commands. It has no
`/System/Developer` image, so this build can't control other apps there. Test actual voice capture and cross-app control on a development phone.
