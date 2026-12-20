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

Code sessions running on another computer (through Remote Control) or in the cloud count too: when the Claude app's sidebar shows one running, he works along with it.

If you use Codex, its own little buddy joins him at the right end of the bar while the Codex app is open: a pixel take on the Codex pet that bounces along while Codex works and cheers when it's done. Both of these read only labels in the apps' sidebars and buttons, through the same permission.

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

- **Tap:** jump to Claude. Tap again while Claude is in front to see details.
- **Hold:** details.
- **Tap a button:** answer Claude from the Touch Bar.

He starts with your Claude sessions and quits when they end.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/murdrd00/touchbar-claude/main/setup.sh | bash -s -- --uninstall
```

---

Based on [nokzon/touchbar-claude](https://github.com/nokzon/touchbar-claude).
