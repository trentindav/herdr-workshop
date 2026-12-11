#!/usr/bin/env bash
#
# disconnect.sh — Remove a single workshop machine from herdr
#
# Usage:
#   disconnect.sh [name]   Remove by machine name (or unique partial match)
#   disconnect.sh          Interactively select a workshop machine
#
# Accepts a full machine name (ws-work-dev), a workshop name (dev),
# or any unique substring. The workshop LXD container on its physical
# host is NOT affected.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

check_prereqs || exit 1

header "🔌 Disconnect Workshop Machine"

# ─── Find workshop machines ─────────────────────────────────────────────────────

WORKSHOP_MACHINES="[]"

if command -v "$HC_BIN" &>/dev/null; then
    WORKSHOP_MACHINES=$("$HC_BIN" machine ls --json 2>/dev/null | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    ws = sorted(m['name'] for m in data.get('machines', []) if m.get('name','').startswith('ws-'))
    print(json.dumps(ws))
except Exception:
    print('[]')
" 2>/dev/null || echo "[]")
fi

COUNT=$(echo "$WORKSHOP_MACHINES" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)

if [ "$COUNT" -eq 0 ]; then
    echo ""
    info "No workshop machines found."
    info "Discover and connect workshops first: ${COLOR_CYAN}ws discover${COLOR_RESET} + ${COLOR_CYAN}ws connect${COLOR_RESET}"
    echo ""
    exit 0
fi

# ─── Select target ─────────────────────────────────────────────────────────────

SELECTOR="${1:-}"

if [ -n "$SELECTOR" ]; then
    # Resolve selector: exact name, else "-<name>" suffix, else substring
    MATCHES=$(echo "$WORKSHOP_MACHINES" | python3 -c "
import sys, json
sel = sys.argv[1]
machines = json.load(sys.stdin)
exact = [m for m in machines if m == sel]
if exact:
    print('\n'.join(exact))
else:
    suffix = [m for m in machines if m.endswith('-' + sel)]
    if len(suffix) == 1:
        print(suffix[0])
    else:
        sub = [m for m in machines if sel in m]
        print('\n'.join(sub))
" "$SELECTOR" 2>/dev/null || echo "")

    # grep -c prints the count even when it exits non-zero (no match)
    MATCH_COUNT=$(printf '%s\n' "$MATCHES" | grep -c '^.' || true)

    if [ "$MATCH_COUNT" -eq 0 ]; then
        echo ""
        error "No workshop machine matches '${SELECTOR}'."
        info "Registered workshop machines:"
        echo "$WORKSHOP_MACHINES" | python3 -c "
import sys, json
for m in json.load(sys.stdin):
    print(f'  • {m}')
" 2>/dev/null
        echo ""
        exit 1
    fi

    if [ "$MATCH_COUNT" -gt 1 ]; then
        echo ""
        error "'${SELECTOR}' is ambiguous (${MATCH_COUNT} matches)."
        echo "$MATCHES" | python3 -c "
import sys, json
for i, m in enumerate(sys.stdin.read().strip().split('\n')):
    print(f'  • {m}')
" 2>/dev/null
        echo ""
        info "Be more specific, e.g.: ${COLOR_CYAN}ws disconnect $(echo "$MATCHES" | head -1)${COLOR_RESET}"
        echo ""
        exit 1
    fi

    MACHINE_NAME="$MATCHES"
else
    # Interactive selection
    echo ""
    echo "  ${COLOR_DIM}Registered workshop machines:${COLOR_RESET}"
    echo ""
    echo "$WORKSHOP_MACHINES" | python3 -c "
import sys, json
for i, m in enumerate(json.load(sys.stdin), 1):
    print(f'  {i}. {m}')
" 2>/dev/null
    echo ""
    CHOICE=$(prompt_input "Disconnect which machine (number or name)" "")

    if [ -z "$CHOICE" ] || [ "$CHOICE" = "q" ] || [ "$CHOICE" = "Q" ]; then
        info "Cancelled."
        exit 0
    fi

    MACHINE_NAME=$(echo "$WORKSHOP_MACHINES" | python3 -c "
import sys, json
choice = sys.argv[1]
machines = json.load(sys.stdin)
if choice.isdigit():
    idx = int(choice) - 1
    print(machines[idx] if 0 <= idx < len(machines) else '')
else:
    print(choice if choice in machines else '')
" "$CHOICE" 2>/dev/null || echo "")

    if [ -z "$MACHINE_NAME" ]; then
        echo ""
        error "Invalid selection: '$CHOICE'"
        echo ""
        exit 1
    fi
fi

# ─── Confirm and remove ─────────────────────────────────────────────────────────

echo ""
warn "This will remove ${COLOR_BOLD}$MACHINE_NAME${COLOR_RESET} from herdr."
info "The workshop LXD container on its host machine will NOT be affected."
echo ""

if ! prompt_yes_no "Disconnect '$MACHINE_NAME'?" "n"; then
    info "Cancelled."
    exit 0
fi

echo ""
printf "  ${COLOR_BOLD}%s${COLOR_RESET} " "$MACHINE_NAME"

err_file=$(mktemp)
if "$HC_BIN" machine rm "$MACHINE_NAME" >/dev/null 2>"$err_file"; then
    printf "${COLOR_GREEN}✔ disconnected${COLOR_RESET}\n"
else
    printf "${COLOR_RED}✖ failed${COLOR_RESET}\n"
    hc_err=$(python3 -c "
import json
try:
    d = json.load(open('$err_file'))
    print(d.get('error', {}).get('message', ''))
except Exception:
    pass
" 2>/dev/null)
    if [ -n "$hc_err" ]; then
        echo "  ${COLOR_DIM}hc: $hc_err${COLOR_RESET}"
    fi
fi
rm -f "$err_file"

echo ""
info "Reconnect anytime with: ${COLOR_CYAN}ws connect${COLOR_RESET}"
info "Re-scan machines:      ${COLOR_CYAN}ws discover${COLOR_RESET}"
echo ""