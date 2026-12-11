#!/usr/bin/env bash
#
# install-mod.sh — Link this repo's Workshops mod into the Herdr app
#
#   ./scripts/install-mod.sh              install (symlink + keybinding)
#   ./scripts/install-mod.sh --uninstall  remove the link and the keybinding
#
# The mod's files stay in this repo; ~/.config/herdr-app/mods/workshops is a
# symlink, so pulling/rebuilding the repo updates the mod. Nothing shipped
# by Herdr is modified: mods/<name>/ is a person's own folder, and the
# keybinding goes into the person's keys.json.
#
# Open it with ctrl-alt-w, the palette, or:  herdr-app do mod.open --name workshops

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOD_SRC="$(cd "$SCRIPT_DIR/../mod/workshops" && pwd)"
APP_HOME="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"
MOD_DST="$APP_HOME/mods/workshops"
KEYS="$APP_HOME/keys.json"
KEY="ctrl-alt-w"
ACTION="mod.open:workshops"

UNINSTALL=false
[ "${1:-}" = "--uninstall" ] && UNINSTALL=true

mkdir -p "$APP_HOME/mods"

if $UNINSTALL; then
    if [ -L "$MOD_DST" ]; then
        rm "$MOD_DST"
        echo "Removed symlink $MOD_DST"
    elif [ -e "$MOD_DST" ]; then
        echo "Refusing: $MOD_DST exists and is not our symlink" >&2
        exit 1
    else
        echo "No symlink at $MOD_DST"
    fi
else
    if [ -L "$MOD_DST" ]; then
        rm "$MOD_DST"   # our own or a stale link: replace it
    elif [ -e "$MOD_DST" ]; then
        echo "Refusing: $MOD_DST exists and is not a symlink (move it away first)" >&2
        exit 1
    fi
    ln -s "$MOD_SRC" "$MOD_DST"
    echo "Linked $MOD_DST -> $MOD_SRC"
fi

# ─── Keybinding (keys.json: the person's file, not Herdr's code) ───────────────

if command -v python3 &>/dev/null; then
    if [ ! -f "$KEYS" ]; then
        [ "$UNINSTALL" = false ] && echo "No $KEYS yet — the app writes it on first start; add \"$KEY\": \"$ACTION\" to global later" >&2
    else
        MODE=install; $UNINSTALL && MODE=uninstall
        KEY="$KEY" ACTION="$ACTION" MODE="$MODE" python3 - "$KEYS" <<'PY'
import json, os, shutil, sys, time

path = sys.argv[1]
key, action, mode = os.environ["KEY"], os.environ["ACTION"], os.environ["MODE"]

try:
    data = json.load(open(path))
except Exception as e:
    print(f"keys.json unreadable ({e}) — left alone", file=sys.stderr)
    sys.exit(0)

g = data.setdefault("global", {})
if mode == "uninstall":
    if g.get(key) == action:
        shutil.copy(path, f"{path}.backup-{int(time.time())}")
        del g[key]
        json.dump(data, open(path, "w"), indent=2)
        print("removed keybinding", key)
    else:
        print(f"{key} not bound to {action} — nothing to do")
else:
    used = [k for k, v in g.items() if v == action]
    if used:
        print(f"already bound: {used[0]} -> {action}")
    elif key in g:
        print(f"{key} is taken by {g[key]!r} — add \"{action}\" on another key yourself", file=sys.stderr)
    else:
        shutil.copy(path, f"{path}.backup-{int(time.time())}")
        g[key] = action
        json.dump(data, open(path, "w"), indent=2)
        print(f"bound {key} -> {action} (backup kept beside keys.json)")
PY
    fi
fi

# ─── Check ─────────────────────────────────────────────────────────────────────

if ! $UNINSTALL && command -v herdr-app &>/dev/null; then
    echo ""
    herdr-app check "$MOD_DST" && echo "herdr-app check passed" || echo "herdr-app check FAILED" >&2
fi

echo ""
if $UNINSTALL; then
    echo "Uninstalled. (Restart the Herdr app to fully drop the mod.)"
else
    echo "Open it: ctrl-alt-w  ·  or:  herdr-app do mod.open --name workshops"
    echo "Reload is live — edits to mod/workshops/main.js apply as you save."
fi