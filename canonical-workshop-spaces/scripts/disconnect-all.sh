#!/usr/bin/env bash
#
# disconnect-all.sh — Remove all workshop-machines from herdr
#
# This removes the workshop entries from herdr's machine list.
# The workshop LXD containers on their physical hosts are NOT affected.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

check_prereqs || exit 1

header "🔌 Disconnect Workshop Machines"

# ─── Find workshop machines ────────────────────────────────────────────────────

WORKSHOP_MACHINES="[]"

if command -v "$HC_BIN" &>/dev/null; then
    WORKSHOP_MACHINES=$("$HC_BIN" machine ls --json 2>/dev/null | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    ws = [m['name'] for m in data.get('machines', []) if m.get('name','').startswith('ws-')]
    print(json.dumps(ws))
except: print('[]')
" 2>/dev/null || echo "[]")
fi

COUNT=$(echo "$WORKSHOP_MACHINES" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)

if [ "$COUNT" -eq 0 ]; then
    echo ""
    info "No workshop machines found."
    echo ""
    exit 0
fi

echo ""
echo "  Found ${COLOR_YELLOW}$COUNT workshop machine(s)${COLOR_RESET} registered in herdr."
echo ""

# List them
for i in $(seq 0 $((COUNT - 1))); do
    NAME=$(echo "$WORKSHOP_MACHINES" | python3 -c "
import sys, json
machines = json.load(sys.stdin)
print(machines[$i])
" 2>/dev/null || echo "")
    echo "  ${COLOR_CYAN}$((i+1))${COLOR_RESET}. $NAME"
done

echo ""
warn "This will remove ${COLOR_BOLD}$COUNT workshop machine(s)${COLOR_RESET} from herdr."
info "The workshop LXD containers on their host machines will NOT be affected."
echo ""

if ! prompt_yes_no "Remove $COUNT workshop machine(s)?" "n"; then
    info "Cancelled."
    exit 0
fi

# ─── Remove each ────────────────────────────────────────────────────────────────

echo ""

for i in $(seq 0 $((COUNT - 1))); do
    NAME=$(echo "$WORKSHOP_MACHINES" | python3 -c "
import sys, json
machines = json.load(sys.stdin)
print(machines[$i])
" 2>/dev/null || echo "")

    printf "  Removing ${COLOR_BOLD}%s${COLOR_RESET} ... " "$NAME"

    if "$HC_BIN" machine rm "$NAME" 2>/dev/null; then
        printf "${COLOR_GREEN}done${COLOR_RESET}\n"
    else
        printf "${COLOR_RED}failed${COLOR_RESET}\n"
    fi
done

echo ""
success "Disconnected $COUNT workshop machine(s)."
echo ""
info "Re-discover and connect: ${COLOR_CYAN}discover${COLOR_RESET} then ${COLOR_CYAN}connect-all${COLOR_RESET}"
echo ""