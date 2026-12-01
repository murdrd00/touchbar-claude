#!/bin/bash
# Touchbar Claude setup: paste into Terminal and follow the steps.
#
#   curl -fsSL https://raw.githubusercontent.com/murdrd00/touchbar-claude/main/setup.sh | bash
#
# Downloads the latest version, builds it, connects it to Claude Code, and walks you through
# the two macOS permissions. Re-run any time to update. To remove everything:
#
#   curl -fsSL https://raw.githubusercontent.com/murdrd00/touchbar-claude/main/setup.sh | bash -s -- --uninstall
#
# See what it looks like without changing anything:  ... | bash -s -- --demo
#
# For testing: TBC_SOURCE=/path/to/repo uses a local copy instead of downloading,
# and TBC_NO_LAUNCH=1 skips launching the app (and the permission steps).

set -euo pipefail

REPO="murdrd00/touchbar-claude"
BRANCH="main"
DEST="$HOME/Library/Application Support/Touchbar Claude"
SRC="$DEST/src"
APP="$SRC/build/Touchbar Claude.app"
STATUS="$HOME/.claude/claudebar/setup-status.json"
TOTAL=6

DEMO=""; [ "${1:-}" = "--demo" ] && DEMO=1

# ---------- looks ----------
if [ -t 1 ]; then B=$'\e[1m'; D=$'\e[2m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; C=$'\e[36m'; N=$'\e[0m'
else B=; D=; G=; Y=; R=; C=; N=; fi
step()  { printf '\n%s[%s/%s]%s %s%s%s\n' "$C" "$1" "$TOTAL" "$N" "$B" "$2" "$N"; }
ok()    { printf '   %s✓%s %s\n' "$G" "$N" "$1"; }
info()  { printf '   %s%s%s\n' "$D" "$1" "$N"; }
warn()  { printf '   %s!%s %s\n' "$Y" "$N" "$1"; }
fail()  { printf '\n   %s✗ %s%s\n\n' "$R" "$1" "$N"; exit 1; }
# Piped into bash, stdin is this script, so ask the keyboard directly.
ask()   { printf '\n   %s→%s %s ' "$Y" "$N" "$1"; { read -r REPLY </dev/tty; } 2>/dev/null || { REPLY=""; echo; }; }
pause() { ask "${1:-Press Return to continue.}"; }
fake()  { sleep "${1:-0.8}"; }                      # demo: stand-in for real work

wait_for() {  # wait_for <seconds> <command...>: poll once a second until the command succeeds
  local secs=$1; shift
  for _ in $(seq 1 "$secs"); do "$@" && return 0; sleep 1; done; return 1
}
status_is() { [ -f "$STATUS" ] && /usr/bin/python3 -c "import json,sys;d=json.load(open(sys.argv[1]));sys.exit(0 if d.get(sys.argv[2])==json.loads(sys.argv[3]) else 1)" "$STATUS" "$1" "$2" 2>/dev/null; }
status_get() { /usr/bin/python3 -c "import json,sys;print(json.load(open(sys.argv[1])).get(sys.argv[2],''))" "$STATUS" "$1" 2>/dev/null || true; }

# ---------- uninstall ----------
if [ "${1:-}" = "--uninstall" ]; then
  printf '\n%sRemoving Touchbar Claude%s\n' "$B" "$N"
  if [ -x "$SRC/install.sh" ]; then (cd "$SRC" && ./install.sh --uninstall >/dev/null) && ok "Claude Code hooks removed"
  else warn "No installed copy found at $SRC"; fi
  pkill -x TouchbarClaude 2>/dev/null || true
  rm -rf "$DEST" && ok "App and files removed"
  info "macOS permissions stay listed in System Settings → Privacy & Security; remove them there if you like."
  printf '\n%sAll done — safe to close this window.%s\n\n' "$G" "$N"; exit 0
fi

printf '\n%s  Touchbar Claude setup%s\n' "$B" "$N"
[ -n "$DEMO" ] && printf '  %sDemo: nothing will change.%s\n' "$Y" "$N"

# ---------- 1. checks ----------
step 1 "Checking your Mac"
[ "$(uname)" = "Darwin" ] || fail "This only works on macOS."
if pgrep -x TouchBarServer >/dev/null; then ok "Touch Bar found"
else fail "This Mac doesn't have a Touch Bar (no TouchBarServer running)."; fi
if xcrun --find swiftc >/dev/null 2>&1; then ok "Swift compiler found"
else
  warn "Apple's Command Line Tools are needed to build the app."
  info "A macOS window will open to install them (free, a few minutes)."
  pause "Press Return to open the installer."
  [ -n "$DEMO" ] || xcode-select --install 2>/dev/null || true
  pause "When the Command Line Tools finish installing, press Return."
  xcrun --find swiftc >/dev/null 2>&1 || fail "Still no Swift compiler. Re-run this setup once the install finishes."
  ok "Swift compiler found"
fi
if [ -d "$HOME/.claude" ] || command -v claude >/dev/null 2>&1; then ok "Claude Code found"
else fail "Claude Code isn't set up yet. Install Claude Code (or the Claude desktop app) first, then re-run this."; fi

# ---------- 2. download ----------
step 2 "Downloading"
if [ -n "$DEMO" ]; then
  fake 1.2; ok "Downloaded"
else
mkdir -p "$DEST"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
if [ -n "${TBC_SOURCE:-}" ]; then
  cp -R "$TBC_SOURCE/." "$TMP/src"; rm -rf "$TMP/src/.git" "$TMP/src/build"
  ok "Copied from $TBC_SOURCE"
else
  URL="https://github.com/$REPO/archive/refs/heads/$BRANCH.tar.gz"
  mkdir -p "$TMP/x"
  if curl -fsSL "$URL" 2>/dev/null | tar xz -C "$TMP/x" 2>/dev/null; then :
  elif command -v gh >/dev/null && gh api "repos/$REPO/tarball/$BRANCH" 2>/dev/null | tar xz -C "$TMP/x"; then :
  else fail "Couldn't download $REPO. Check your internet connection and try again."; fi
  mv "$TMP/x"/*/ "$TMP/src"
  ok "Downloaded"
fi
rm -rf "$SRC"; mv "$TMP/src" "$SRC"
fi

# ---------- 3. build ----------
step 3 "Building"
if [ -n "$DEMO" ]; then
  fake 2; ok "Built"
elif (cd "$SRC" && ./build.sh >"$TMP/build.log" 2>&1); then
  ok "Built"
else
  tail -15 "$TMP/build.log"; fail "Build failed (log above)."
fi

# ---------- 4. hooks ----------
step 4 "Connecting to Claude Code"
if [ -n "$DEMO" ]; then fake 0.8
else
  (cd "$SRC" && ./install.sh --hooks-only --login >"$TMP/hooks.log" 2>&1) || { cat "$TMP/hooks.log"; fail "Couldn't install the hooks."; }
fi
ok "Hooks added (your settings are backed up)"
ok "Starts at login, and shows up whenever Claude is open"
[ -z "$DEMO" ] && grep -q "already have a statusLine" "$TMP/hooks.log" && info "You already had a status line, so it was left alone."

if [ -n "${TBC_NO_LAUNCH:-}" ]; then
  step 5 "Plan limits"; info "Skipped (TBC_NO_LAUNCH)"
  step 6 "Tap to answer"; info "Skipped (TBC_NO_LAUNCH)"
  printf '\n%s✓ All set — safe to close this window.%s\n\n' "$G" "$N"; exit 0
fi

# ---------- 5. limits (asks Claude Code: claude -p /cost) ----------
step 5 "Plan limits  ${D}(optional)${N}"
info "Asks Claude Code for your 5-hour and weekly limits (claude -p /cost). No password needed."
pause "Press Return to start."
if [ -n "$DEMO" ]; then
  fake 2.5
  limits_ok=1
else
  pkill -x TouchbarClaude 2>/dev/null || true; rm -f "$STATUS"; sleep 0.5
  open -g "$APP"
  wait_for 10 test -f "$STATUS" || fail "The app didn't start. Try opening \"$APP\" manually."
  wait_for 120 status_is limits '"ok"' && limits_ok=1 || limits_ok=""
fi
if [ -n "$limits_ok" ]; then ok "Limits on"
else
  why=$(status_get limits)
  case "$why" in
    *"no Claude Code login"*|*"not found"*)
      warn "No Claude Code login found. Run claude, type /login, then run setup again." ;;
    *) warn "Limits not on (${why:-no answer}). Everything else works; run setup again to retry." ;;
  esac
fi

# ---------- 6. accessibility ----------
step 6 "Tap to answer  ${D}(optional)${N}"
if [ -z "$DEMO" ] && status_is accessibility true; then ok "Already allowed"
else
  info "macOS will ask for Accessibility: Open System Settings, switch on Touchbar Claude."
  ask "Press Return (or s to skip)."
  if [ "$REPLY" != "s" ]; then
    if [ -n "$DEMO" ]; then fake 2.5; ax_ok=1
    else
      pkill -x TouchbarClaude 2>/dev/null || true; sleep 0.5
      open -g "$APP" --args --request-accessibility
      wait_for 180 status_is accessibility true && ax_ok=1 || ax_ok=""
    fi
    if [ -n "$ax_ok" ]; then ok "Tap to answer on"
    else warn "Not on yet. If it keeps asking: in that list select Touchbar Claude, click –, run setup again."; fi
  else info "Skipped"; fi
fi

printf '\n%s✓ Done — safe to close this window.%s\n' "$G" "$N"
[ -n "$DEMO" ] && printf '  %s(Demo: nothing was changed.)%s\n' "$Y" "$N"
info "Start a Claude Code session and watch your Touch Bar."
printf '\n'
