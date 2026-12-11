#!/usr/bin/env bash
#
# open.sh — Open a workshop's project as a new space in the Herdr app
#
# Creates a space on the workshop's herdr machine whose terminal starts
# in /project (the base directory mounted from the physical host), named
# after the project's git repo (origin remote), else the folder name.
#
# Usage:
#   open.sh [name]   Open by workshop name (or unique partial match)
#   open.sh          Interactively select a workshop
#
# Does not modify Herdr itself: it calls the documented
# `herdr-app do space.new` command.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

check_prereqs || exit 1

if ! command -v herdr-app &>/dev/null; then
    error "herdr-app not found. It must be installed on this machine."
    info "  Install: curl -fsSL https://releases.herdr.dev/app/install.sh | sh"
    exit 1
fi

header "📂 Open Workshop Project"

# ─── Load workshops ─────────────────────────────────────────────────────────────

ALL_WORKSHOPS=$(load_workshop_cache)

if [ "$ALL_WORKSHOPS" = "[]" ] || [ -z "$ALL_WORKSHOPS" ]; then
    echo ""
    warn "No workshop data found. Run ${COLOR_BOLD}discover${COLOR_RESET} first."
    echo ""
    exit 1
fi

TOTAL=$(echo "$ALL_WORKSHOPS" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)

# Resolve selector -> {name, host_machine, host_target, ip, status}
resolve_workshop() {
    local selector="$1"
    echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
sel = sys.argv[1]
ws = json.load(sys.stdin)
match = next((w for w in ws if w.get('name') == sel), None)
if match is None:
    partial = [w for w in ws if sel in w.get('name', '')]
    if len(partial) == 1:
        match = partial[0]
print(json.dumps(match) if match else '')
" "$selector" 2>/dev/null
}

SELECTOR="${1:-}"
WS_JSON=""

if [ -n "$SELECTOR" ]; then
    WS_JSON=$(resolve_workshop "$SELECTOR")
    if [ -z "$WS_JSON" ]; then
        echo ""
        error "No workshop matches '${SELECTOR}'."
        info "Known workshops (run ${COLOR_CYAN}ws list${COLOR_RESET} for details):"
        echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
for w in json.load(sys.stdin):
    print(f'  • {w.get(\"name\")} on {w.get(\"host_machine\")}')
" 2>/dev/null
        echo ""
        exit 1
    fi
else
    echo ""
    echo "  ${COLOR_DIM}Discovered workshops:${COLOR_RESET}"
    echo ""
    echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
for i, w in enumerate(json.load(sys.stdin), 1):
    print(f'  {i}. {w.get(\"project\", \"\").rstrip(\"/\").split(\"/\")[-1] + \".\" if w.get(\"project\") else \"\"}{w.get(\"name\")} on {w.get(\"host_machine\")}  (IP: {w.get(\"ip\", \"?\")})')
" 2>/dev/null
    echo ""
    CHOICE=$(prompt_input "Open which workshop (number or name)" "")
    if [ -z "$CHOICE" ] || [ "$CHOICE" = "q" ] || [ "$CHOICE" = "Q" ]; then
        info "Cancelled."
        exit 0
    fi
    if echo "$CHOICE" | grep -qE '^[0-9]+$'; then
        WS_JSON=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
idx = int(sys.argv[1]) - 1
print(json.dumps(ws[idx]) if 0 <= idx < len(ws) else '')
" "$CHOICE" 2>/dev/null)
    else
        WS_JSON=$(resolve_workshop "$CHOICE")
    fi
    if [ -z "$WS_JSON" ]; then
        echo ""
        error "Invalid selection: '$CHOICE'"
        echo ""
        exit 1
    fi
fi

WS_NAME=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('name',''))" 2>/dev/null)
HOST_MACHINE=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('host_machine',''))" 2>/dev/null)
SSH_TARGET=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('host_target',''))" 2>/dev/null)
WS_IP=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('ip',''))" 2>/dev/null)
WS_PROJECT=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('project',''))" 2>/dev/null)

MACHINE_NAME=$(workshop_machine_name "$HOST_MACHINE" "$WS_NAME" "$WS_PROJECT")

# ─── Must be connected first ────────────────────────────────────────────────────

if ! is_workshop_registered "$MACHINE_NAME"; then
    echo ""
    warn "'$MACHINE_NAME' is not registered as a herdr machine."
    info "Connect it first: ${COLOR_CYAN}ws connect${COLOR_RESET}"
    echo ""
    exit 1
fi

echo ""
info "Workshop:     ${COLOR_BOLD}$(workshop_display_name "$WS_PROJECT" "$WS_NAME")${COLOR_RESET} on $HOST_MACHINE"
info "herdr machine: ${COLOR_CYAN}$MACHINE_NAME${COLOR_RESET}"

# ─── Detect the project's repo name (on the physical host, via lxc exec) ────────

REPO_NAME=""
if read -r CONTAINER_NAME CONTAINER_PROJECT < <(find_workshop_container "$SSH_TARGET" "$WS_NAME" "$WS_PROJECT"); then
    info "Detecting project repo name (${COLOR_DIM}$CONTAINER_NAME${COLOR_RESET}, project $CONTAINER_PROJECT)..."
    REPO_NAME=$(ssh -o ConnectTimeout=10 -o BatchMode=yes "$SSH_TARGET" \
        "lxc exec '$CONTAINER_NAME' --project '$CONTAINER_PROJECT' -- bash -s" <<'REMOTE' 2>/dev/null || echo ""
u=$(git -c safe.directory='*' -C /project remote get-url origin 2>/dev/null)
if [ -n "$u" ]; then basename "$u" .git; else basename /project; fi
REMOTE
    )
    REPO_NAME=$(printf '%s' "$REPO_NAME" | head -1 | tr -d '\r')
fi

if [ -z "$REPO_NAME" ]; then
    warn "  Could not detect repo name — using workshop name '$WS_NAME'"
    REPO_NAME="$WS_NAME"
else
    success "  Project repo: ${COLOR_BOLD}$REPO_NAME${COLOR_RESET}"
fi

# ─── Open the space ──────────────────────────────────────────────────────────────

echo ""
info "Opening space on ${COLOR_CYAN}$MACHINE_NAME${COLOR_RESET} in ${COLOR_CYAN}/project${COLOR_RESET}..."

err_file=$(mktemp)
out_file=$(mktemp)
if herdr-app do space.new --machine "$MACHINE_NAME" --folder /project --name "$REPO_NAME" >"$out_file" 2>"$err_file"; then
    echo ""
    success "Space '${COLOR_BOLD}$REPO_NAME${COLOR_RESET}' opened on $MACHINE_NAME."
    info "It's in the Herdr sidebar under ${COLOR_CYAN}$MACHINE_NAME${COLOR_RESET}."
else
    echo ""
    error "herdr-app could not open the space."
    [ -s "$err_file" ] && head -5 "$err_file" >&2
fi
rm -f "$err_file" "$out_file"

echo ""