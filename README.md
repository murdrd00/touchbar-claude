# Touchbar Claude

A little Claude on your MacBook Touch Bar that shows what Claude Code is doing.

![Clawd on the Touch Bar, running a command](docs/images/hero.gif)

## What it shows

![Searching, needs you, done, and the details view](docs/images/status.gif)

- **Working:** he acts out what Claude is doing, with the same text the app shows.
- **Needs you:** Claude's choices appear as buttons. Tap one to answer.
- **Done:** a quick celebration and a flag.
- **Details:** model, plus your 5-hour and weekly limits. Bars turn yellow or red if you're on pace to run out.

![Thinking, reading, searching, editing, commands, web, subagent, planning, other tools](docs/images/working.gif)

He also follows regular chats in the Claude desktop app: he thinks while Claude replies and waves his flag when it's done. This uses the Accessibility permission, and only looks for Claude's stop button, never your messages.

Setup makes him start at login, but he stays off the Touch Bar until you open the Claude app or start a Claude Code session, and steps off again once both are gone.

## When nothing's going on

He hangs out, and every so often does something.

His plant is a new one each day. It starts as a sprout and grows while you're at your Mac with Claude open, blooming after about a usual day's work.

![Idle animations](docs/images/idle.gif)

## When the Touch Bar dims

He switches the lamp off to save the screen. If Claude is working, he keeps going in the dark. Otherwise, he goes to bed. Touch your Mac and he switches the light back on.

![Lamp off while working, bedtime while idle, and waking up](docs/images/night.gif)

## Install

Paste into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/murdrd00/touchbar-claude/main/setup.sh | bash
```

It walks you through each step and tells you when it's safe to close. Run it again to update.

Needs a Mac with a Touch Bar and Claude Code (or the Claude desktop app).

## Using it

- **Tap him:** poke him (see below).
- **Slide a finger back and forth over him:** pet him. He leans into your finger with happy eyes, and hearts float up.
- **Tap the text:** jump to Claude. Tap again while Claude is in front to see details.
- **Hold:** details.
- **Tap a button:** answer Claude from the Touch Bar.

### Poke him

Tap the little guy to play with him. Tap faster for a bigger reaction:

| Taps | What he does |
|---|---|
| 1–2 | Hops, with a little sparkle |
| 3–4 quick taps | Giggles and wiggles, with happy eyes and hearts |
| 5 quick taps | Gets dizzy, with stars circling his head |

It works whatever he's doing. While Claude is asking you something, tapping him jumps to Claude instead.

He starts with your Claude sessions and quits when they end.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/murdrd00/touchbar-claude/main/setup.sh | bash -s -- --uninstall
```

---

Based on [nokzon/touchbar-claude](https://github.com/nokzon/touchbar-claude).
