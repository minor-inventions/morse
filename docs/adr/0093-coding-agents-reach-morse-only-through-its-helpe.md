---
code: [Packages/MorseKit/Sources/MorseAgentWaiting, Packages/MorseKit/Sources/morse-notify, App/AppModel/AppModel+AgentsWaiting.swift, project.yml, scripts/release.sh]
---

# 93. Coding agents reach Morse only through its helper and a private local socket

Morse shows when a Claude Code, Codex or T3 Code session is done or needs you, so those tools'
hooks have to reach the running app. Users' own config files will call
`Morse.app/Contents/Helpers/morse-notify --tool <name>`, so that path, its flags and its
silence are a promise we can't take back without breaking setups we don't control. The helper
reads the hook's JSON and keeps only the tool, the session id, the state (`done`, `needsYou`,
`clear` when the session works again, `ended` when it closes) and where the session is: an app from a fixed
list of bundle ids, a T3 Code thread id that matches T3's own pattern, or an absolute folder.
It never copies the last reply, a notification's text, a tool's input or the transcript path,
and never opens the transcript. It prints nothing and always exits 0, because a Stop hook's
output is read as an instruction to keep going. It skips runs that carry `MORSE_AGENT_RUN`,
which Morse sets on the agents it starts itself.

It sends one line of versioned JSON (at most 2 KiB) over a Unix domain socket at
`<DARWIN_USER_DIR>/<Morse or Morse Dev>/waiting.sock`, Darwin's per-user folder
(`/var/folders/xx/<hash>/0/`). A socket's path must fit in 104 bytes, and one under the home
folder doesn't for long or non-Latin user names; this folder is the same 49 bytes for everyone,
owned by the user, and a hook's environment can't move it. The app and the helper get it from
one function (`SignalSocket.url(appName:)`), which gives no path rather than one that can't fit,
and the app logs that. The path isn't a promise; only the helper's is. The folder is 0700,
the socket 0600, and the app also checks each caller's user id. The app refuses a whole message
if any field is unknown, the wrong type or fails its check. It never opens a URL or runs a command
it was sent: it looks the destination up in what it already knows. A spoofed message can at most
turn the dot orange. The list stays in memory, and only counts are logged. Turned down: a
`morse://` URL scheme, which any web page or app can fire, launches Morse when it's quit, and
took 48 ms against the socket's 4.4 ms (design spike, median of 20 runs); distributed
notifications, which every app can listen to, so folder names would leak; XPC, which needs a
registered launch agent and protects no more than the socket's owner and uid checks. The
message's `v` field lets a later Morse change the format without misreading an old helper.
