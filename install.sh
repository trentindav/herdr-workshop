#!/usr/bin/env bash
#
# install.sh — Add the Workshops mod to the Herdr app
#
#   ./install.sh               copy workshops/mods/workshops into the app, merge its key
#   ./install.sh --dev         symlink it instead: edits in this repo apply live
#   ./install.sh --uninstall   remove the mod and its key
#
# What a Herdr agent does when told to "add the mod from workshops/" (see
# workshops/RECIPE.md), as a script. Nothing shipped by Herdr is modified:
# mods/workshops/ is the person's own folder, and the key goes into their
# keys.json (a backup is kept beside it).
#
# HERDR_APP_HOME picks another app home (default ~/.config/herdr-app).

set -euo pipefail

REPO="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
NAME="workshops"
SRC="$REPO/workshops/mods/$NAME"
KEYS_SRC="$REPO/workshops/keys.json"
APP_HOME="${HERDR_APP_HOME:-$HOME/.config/herdr-app}"
DST="$APP_HOME/mods/$NAME"
KEYS="$APP_HOME/keys.json"

MODE=copy
case "${1:-}" in
    "") ;;
    --dev) MODE=dev ;;
    --uninstall) MODE=uninstall ;;
    -h|--help) sed -n '3,14p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (try --help)" >&2; exit 2 ;;
esac

case "$(uname -s)" in
    Linux) OS=linux ;;
    Darwin) OS=macos ;;
    MINGW*|MSYS*|CYGWIN*) OS=windows ;;
    *) OS=linux ;;
esac

# Ours: a symlink (any: a stale dev link too), or a folder with our files.
is_ours() {
    [ -L "$DST" ] || { [ -f "$DST/workshops.js" ] && [ -f "$DST/bin/ws" ]; }
}

# ─── The mod folder ────────────────────────────────────────────────────────────

mkdir -p "$APP_HOME/mods"

if [ -e "$DST" ] || [ -L "$DST" ]; then
    if ! is_ours; then
        echo "Refusing: $DST exists and is not this mod. Move it away first." >&2
        exit 1
    fi
    rm -rf "$DST"
    [ "$MODE" = uninstall ] && echo "Removed $DST"
elif [ "$MODE" = uninstall ]; then
    echo "No mod at $DST"
fi

case "$MODE" in
    dev)
        ln -s "$SRC" "$DST"
        echo "Linked $DST -> $SRC"
        ;;
    copy)
        # Files the app or an editor writes into a mod folder stay behind.
        mkdir -p "$DST"
        tar -C "$SRC" --exclude=gpui-kit.d.ts --exclude=herdr.d.ts --exclude=jsconfig.json \
            --exclude=node_modules -cf - . | tar -C "$DST" -xf -
        echo "Copied the mod to $DST"
        ;;
esac

# ─── The key (keys.json is the person's file, not Herdr's code) ────────────────
#
# Never written when absent: a keys.json the app hasn't written yet would
# replace every default shortcut. Never replaces a key already in use.

if ! command -v python3 &>/dev/null; then
    echo "python3 not found: merge $KEYS_SRC ($OS section) into $KEYS by hand" >&2
elif [ ! -f "$KEYS" ]; then
    [ "$MODE" = uninstall ] || echo "No $KEYS yet: start the Herdr app once, then run this again for the key." >&2
else
    KEYS_MODE=install; [ "$MODE" = uninstall ] && KEYS_MODE=uninstall
    python3 - "$KEYS" "$KEYS_SRC" "$OS" "$KEYS_MODE" <<'PY'
import json, shutil, sys, time

path, src, os_name, mode = sys.argv[1:5]
try:
    data = json.load(open(path))
except Exception as e:
    print(f"keys.json unreadable ({e}): left alone", file=sys.stderr)
    sys.exit(0)
ours = json.load(open(src)).get(os_name, {})

changes, notes = [], []
for section, binds in ours.items():
    have = data.setdefault(section, {})
    for key, action in binds.items():
        if mode == "uninstall":
            if have.get(key) == action:
                del have[key]
                changes.append(f"removed {key}")
        elif action in have.values():
            notes.append(f"already bound: {next(k for k, v in have.items() if v == action)} -> {action}")
        elif key in have:
            notes.append(f"{key} is taken by {have[key]!r}: bind {action!r} to another key yourself")
        else:
            have[key] = action
            changes.append(f"bound {key} -> {action}")

if changes:
    shutil.copy(path, f"{path}.backup-{int(time.time())}")
    with open(path, "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
for line in changes + notes:
    print(line)
PY
fi

[ "$MODE" = uninstall ] && { echo "Uninstalled."; exit 0; }

# ─── Check and open ────────────────────────────────────────────────────────────

if command -v herdr-app &>/dev/null; then
    herdr-app check "$DST" && echo "herdr-app check passed" || { echo "herdr-app check FAILED" >&2; exit 1; }
    herdr-app do mod.open --name "$NAME" >/dev/null 2>&1 \
        || echo "(Open it from the palette: Workshops — or start the app first.)"
else
    echo "herdr-app not on PATH: skipped the check" >&2
fi

echo ""
echo "Workshops: palette → Workshops, or the key above."
