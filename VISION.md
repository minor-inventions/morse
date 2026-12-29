# Morse

*Draft by Claude from Savi's notes, 2026-11-23. Savi's to edit.*

Morse is a voice for your Mac. You hold a key and talk, and your computer does what you mean.

Today that means dictation: you say a prompt and it lands in Claude Code, spelled the way
a developer would type it. Over time the same key does more. Ask about what's on your
screen and Morse answers out loud and points at it. Ask it to do something and it does it,
in the apps you already use. Ask for a chart, a diagram, a draft or a small tool, and it
appears next to your cursor. The end state is an assistant that sees what you see,
remembers how you work, and gets things done faster than you could by hand.

## What we believe

**Models will keep getting better, so Morse stays thin.** Every part that thinks is a slot
the user fills: speech-to-text, the language model, text-to-speech, vision. When a better
model ships, Morse gets better the same day, with no rewrite. Our job is the parts models
can't do for us: hearing you fast, knowing what you're looking at, acting on your Mac, and
showing results well.

**It's yours.** Open source. Runs fully on your Mac if you want it to, or with your own API
keys if you'd rather use cloud models. No account. We never send anything you didn't ask us
to send, and Morse shows you exactly what it's sending.

**It only listens and looks when you ask.** Nothing is recorded in the background. The mic
and screen are used only while you've asked: while you hold the key, or from a tap that
turns listening on until the tap that turns it off, or for a meeting you asked for notes on,
one at a time or, if you turn that on, every call you join. Never after.

**It asks before it does anything you can't undo.** Sending, deleting, buying, posting.

**Speed is the product.** Text should appear in under half a second, and a spoken answer
should start in under a second. A slow assistant is one people stop using.

## How we get there

Each stage has to be something people use every day before the next one starts. An
assistant nobody uses daily dies (Humane's pin, OpenAI's Atlas browser).

1. **Talk to your AI tools.** Dictation that knows which app you're in and writes code
   names, file names and jargon correctly. Pick your own models. This is the habit.
2. **Show me.** A second key: ask about what's on screen, get a spoken answer, and Morse
   points at the thing you need. If the answer isn't there it goes and finds it, changing nothing.
3. **Do it.** Commands that act: open, file, reply, run, schedule. Through the apps' own
   connections (MCP, Shortcuts, AppleScript) first and clicking around the screen last.
4. **Make it.** Charts, diagrams, documents and small tools created on the spot, shown
   beside your cursor, saved where you want them.
5. **Know me.** Memory of how you work, skills it learns from doing tasks with you,
   long-running jobs it does in the background and reports back on.

From stage 2 on, Morse also offers itself to other agents: Claude Code and others can use it
as their voice and their eyes on your screen.

## Who it's for first

People who spend their day talking to AI tools, starting with developers using Claude Code
and Cursor. They feel the pain of typing long prompts, they try new tools, and they post
about the ones they like.

## What Morse won't be

A cloud service you have to sign up for. A subscription to use your own computer. Something
that watches your screen when you're not talking to it.
