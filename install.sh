#!/bin/sh
# Builds Touchbar Claude, installs the Claude Code hooks, and (optionally) starts it at login.
#   ./install.sh            build + hooks + launch
#   ./install.sh --login    also start Touchbar Claude when you log in (he stays off the Touch Bar
#                           until you open the Claude app or start a Claude Code session)
#   ./install.sh --uninstall
#   ./install.sh --hooks-only [--login]   just (re)install the hooks (used by setup.sh)
set -e
cd "$(dirname "$0")"
LOGIN=""; case " $* " in *" --login "*) LOGIN=1 ;; esac
HOOK_DIR="$HOME/.claude/claudebar"
SETTINGS="$HOME/.claude/settings.json"
AGENT="$HOME/Library/LaunchAgents/com.touchbarclaude.app.plist"

if [ "$1" = "--uninstall" ]; then
  python3 - "$SETTINGS" remove <<'PY'
import json, sys
p = sys.argv[1]
s = json.load(open(p))
hooks = s.get("hooks", {})
for ev in list(hooks):
    hooks[ev] = [g for g in hooks[ev] if not any("claudebar-hook" in h.get("command", "") for h in g.get("hooks", []))]
    if not hooks[ev]: del hooks[ev]
if not hooks: s.pop("hooks", None)
if "claudebar" in s.get("statusLine", {}).get("command", ""): s.pop("statusLine")
json.dump(s, open(p, "w"), indent=2)
PY
  launchctl unload "$AGENT" 2>/dev/null || true
  rm -f "$AGENT"
  "$(pwd)/build/Touchbar Claude.app/Contents/MacOS/TouchbarClaude" --remove-login-item 2>/dev/null || true
  pkill -x TouchbarClaude || true
  rm -rf "$HOOK_DIR"
  echo "Touchbar Claude removed."
  exit 0
fi

[ "$1" = "--hooks-only" ] || ./build.sh
mkdir -p "$HOOK_DIR"
# Point the hook at this copy of the app, wherever the repo lives.
APP_PATH="$(pwd)/build/Touchbar Claude.app"
sed "s|__TOUCHBAR_CLAUDE_APP__|$APP_PATH|" hooks/claudebar-hook.sh > "$HOOK_DIR/claudebar-hook.sh"
chmod +x "$HOOK_DIR/claudebar-hook.sh"
cp hooks/claudebar-statusline.sh "$HOOK_DIR/claudebar-statusline.sh"
chmod +x "$HOOK_DIR/claudebar-statusline.sh"

[ -f "$SETTINGS" ] && cp "$SETTINGS" "$SETTINGS.claudebar-backup"
python3 - "$SETTINGS" <<'PY'
import json, os, sys
p = sys.argv[1]
s = json.load(open(p)) if os.path.exists(p) else {}
cmd = lambda st: '"$HOME/.claude/claudebar/claudebar-hook.sh" ' + st
wanted = [
    ("SessionStart", None, "idle"),
    ("UserPromptSubmit", None, "working"),
    ("PreToolUse", "*", "working"),
    ("PostToolUse", "*", "working"),
    ("Notification", "permission_prompt", "waiting"),
    ("Stop", None, "done"),
    ("SessionEnd", None, "end"),
]
hooks = s.setdefault("hooks", {})
for ev, matcher, st in wanted:
    groups = [g for g in hooks.get(ev, []) if not any("claudebar-hook" in h.get("command", "") for h in g.get("hooks", []))]
    g = {"hooks": [{"type": "command", "command": cmd(st), "timeout": 5}]}
    if matcher: g = {"matcher": matcher, **g}
    groups.append(g)
    hooks[ev] = groups
# Status line: only claim it if you don't already have one (it prints nothing).
if "statusLine" not in s:
    s["statusLine"] = {"type": "command", "command": '"$HOME/.claude/claudebar/claudebar-statusline.sh"'}
elif "claudebar" not in s["statusLine"].get("command", ""):
    print("You already have a statusLine, so plan usage % won't be shown on the Touch Bar.")
json.dump(s, open(p, "w"), indent=2)
print("Hooks installed in", p)
PY

if [ -n "$LOGIN" ]; then
  # On macOS 13+ he adds himself to Open at Login the next time he starts, so System Settings lists
  # him as "Touchbar Claude". (A LaunchAgent shows up under the name on the signing certificate.)
  if [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 13 ]; then
    launchctl unload "$AGENT" 2>/dev/null || true
    rm -f "$AGENT"
    touch "$HOOK_DIR/login-item"
  else
    mkdir -p "$HOME/Library/LaunchAgents"
    cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.touchbarclaude.app</string>
  <key>ProgramArguments</key><array><string>$(pwd)/build/Touchbar Claude.app/Contents/MacOS/TouchbarClaude</string></array>
  <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
    launchctl unload "$AGENT" 2>/dev/null || true
    launchctl load "$AGENT"
  fi
  echo "Touchbar Claude will start at login (and show up whenever Claude is open)."
fi

[ "$1" = "--hooks-only" ] && exit 0
pkill -x TouchbarClaude 2>/dev/null || true
sleep 0.5
open "build/Touchbar Claude.app"
echo "Touchbar Claude is running. Look at your Touch Bar."
