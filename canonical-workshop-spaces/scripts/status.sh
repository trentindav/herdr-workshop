#!/usr/bin/env bash
#
# status.sh — Check connection status of workshop machines
#
# Shows which workshop containers are connected as herdr machines,
# and their current connection health.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

header "📊 Workshop Machine Status"
echo ""

# ─── Check via hc machine ls ──────────────────────────────────────────────────

info "hc machine status (${COLOR_CYAN}hc machine ls${COLOR_RESET}):"
echo ""

HC_OUTPUT=$("$HC_BIN" machine ls --json 2>/dev/null || echo '{"machines":[]}')

echo "$HC_OUTPUT" | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    machines = data.get('machines', [])
    if not machines:
        print('  (no machines configured)')
    for m in machines:
        name = m.get('name') or m.get('host', '?')
        addr = m.get('target') or m.get('host', '')
        status = m.get('state', '')
        ws_marker = ' 🏗️' if name.startswith('ws-') else ''
        if status:
            print(f'  {name}{ws_marker}: {addr} ({status})')
        else:
            print(f'  {name}{ws_marker}: {addr}')
except Exception as e:
    print(f'  (error: {e})')
" 2>/dev/null

echo ""

# ─── Load cache and compare ────────────────────────────────────────────────────

ALL_WORKSHOPS=$(load_workshop_cache)

if [ "$ALL_WORKSHOPS" != "[]" ] && [ -n "$ALL_WORKSHOPS" ]; then
    TOTAL=$(echo "$ALL_WORKSHOPS" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)

    header "Workshop Coverage"
    echo ""
    echo "  ${COLOR_DIM}Discovered workshops vs. registered herdr machines:${COLOR_RESET}"
    echo ""

    REGISTERED=0
    UNREGISTERED=0

    for i in $(seq 0 $((TOTAL - 1))); do
        WS_NAME=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('name', ''))
" 2>/dev/null || echo "")
        HOST=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('host_machine', ''))
" 2>/dev/null || echo "")
        WS_IP=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('ip', ''))
" 2>/dev/null || echo "")
        WS_PROJECT=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('project', ''))
" 2>/dev/null || echo "")

        MACHINE_NAME=$(workshop_machine_name "$HOST" "$WS_NAME" "$WS_PROJECT")
        WS_LABEL=$(workshop_display_name "$WS_PROJECT" "$WS_NAME")

        if is_workshop_registered "$MACHINE_NAME"; then
            REGISTERED=$((REGISTERED + 1))
            printf "  ${COLOR_GREEN}●${COLOR_RESET} ${COLOR_BOLD}%-28s${COLOR_RESET} ➔ %s (connected)\n" \
                "$WS_LABEL" "$MACHINE_NAME"
        else
            UNREGISTERED=$((UNREGISTERED + 1))
            printf "  ${COLOR_YELLOW}○${COLOR_RESET} ${COLOR_BOLD}%-28s${COLOR_RESET} ➔ %s (not connected)\n" \
                "$WS_LABEL" "$MACHINE_NAME"
        fi
    done

    echo ""
    if [ "$REGISTERED" -gt 0 ]; then
        printf "  ${COLOR_GREEN}●${COLOR_RESET} %d workshop(s) connected\n" "$REGISTERED"
    fi
    if [ "$UNREGISTERED" -gt 0 ]; then
        printf "  ${COLOR_YELLOW}○${COLOR_RESET} %d workshop(s) not connected\n" "$UNREGISTERED"
        echo ""
        info "Connect with: ${COLOR_BOLD}connect-all${COLOR_RESET}"
    fi
fi

echo ""