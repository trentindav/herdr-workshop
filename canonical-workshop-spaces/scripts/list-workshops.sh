#!/usr/bin/env bash
#
# list-workshops.sh — List all discovered workshop containers
# Grouped by physical host machine with connection status.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

# ─── Load cache ────────────────────────────────────────────────────────────────

ALL_WORKSHOPS=$(load_workshop_cache)

if [ "$ALL_WORKSHOPS" = "[]" ] || [ -z "$ALL_WORKSHOPS" ]; then
    header "📋 Workshop Machines"
    echo ""
    warn "No workshop data found. Run ${COLOR_BOLD}discover${COLOR_RESET} first."
    echo ""
    info "Run:  canonical-workshop-spaces.discover"
    exit 1
fi

TOTAL=$(echo "$ALL_WORKSHOPS" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)

header "📋 Workshop Machines"
echo "  ${COLOR_DIM}Discovered workshops across herdr machines${COLOR_RESET}"
echo ""

# Group by host machine
HOSTS=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
hosts = sorted(set(w['host_machine'] for w in ws))
print('\n'.join(hosts))
" 2>/dev/null || echo "")

REGISTERED_COUNT=0
UNREGISTERED_COUNT=0

while IFS= read -r host; do
    [ -z "$host" ] && continue

    echo "  ${COLOR_BOLD}$host${COLOR_RESET}"
    echo "  ${COLOR_DIM}$(printf '─%.0s' $(seq 1 40))${COLOR_RESET}"

    # Get workshops for this host
    HOST_WORKSHOPS=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
for w in ws:
    if w['host_machine'] == '$host':
        print(json.dumps(w))
" 2>/dev/null || echo "")

    while IFS= read -r ws_json; do
        [ -z "$ws_json" ] && continue

        WS_NAME=$(echo "$ws_json" | python3 -c "import sys,json; print(json.load(sys.stdin)['name'])" 2>/dev/null || echo "?")
        WS_IP=$(echo "$ws_json" | python3 -c "import sys,json; print(json.load(sys.stdin).get('ip',''))" 2>/dev/null || echo "")
        WS_STATUS=$(echo "$ws_json" | python3 -c "import sys,json; print(json.load(sys.stdin).get('status',''))" 2>/dev/null || echo "")
        WS_PROJECT=$(echo "$ws_json" | python3 -c "import sys,json; print(json.load(sys.stdin).get('project',''))" 2>/dev/null || echo "")

        MACHINE_NAME=$(workshop_machine_name "$host" "$WS_NAME" "$WS_PROJECT")
        WS_LABEL=$(workshop_display_name "$WS_PROJECT" "$WS_NAME")

        if is_workshop_registered "$MACHINE_NAME"; then
            REGISTERED_COUNT=$((REGISTERED_COUNT + 1))
            STATUS_ICON="${COLOR_GREEN}●${COLOR_RESET}"
            CONNECTED="connected as ${COLOR_CYAN}$MACHINE_NAME${COLOR_RESET}"
        else
            UNREGISTERED_COUNT=$((UNREGISTERED_COUNT + 1))
            STATUS_ICON="${COLOR_YELLOW}○${COLOR_RESET}"
            CONNECTED="${COLOR_DIM}not connected${COLOR_RESET}"
        fi

        if [ -n "$WS_IP" ]; then
            printf "    %s ${COLOR_BOLD}%-26s${COLOR_RESET} IP: %-15s  %s\n" \
                "$STATUS_ICON" "$WS_LABEL" "$WS_IP" "$CONNECTED"
        else
            printf "    %s ${COLOR_BOLD}%-26s${COLOR_RESET} %-17s  %s\n" \
                "$STATUS_ICON" "$WS_LABEL" "(no IP)" "$CONNECTED"
        fi
    done <<< "$HOST_WORKSHOPS"

    echo ""
done <<< "$HOSTS"

# ─── Summary ────────────────────────────────────────────────────────────────────

echo "  ${COLOR_DIM}────────────────────────────────────────────${COLOR_RESET}"
echo ""
if [ "$REGISTERED_COUNT" -gt 0 ]; then
    printf "  ${COLOR_GREEN}●${COLOR_RESET} %d workshop(s) connected as herdr machines\n" "$REGISTERED_COUNT"
fi
if [ "$UNREGISTERED_COUNT" -gt 0 ]; then
    printf "  ${COLOR_YELLOW}○${COLOR_RESET} %d workshop(s) not yet connected\n" "$UNREGISTERED_COUNT"
fi
if [ "$UNREGISTERED_COUNT" -gt 0 ]; then
    echo ""
    info "Connect them: ${COLOR_BOLD}connect-all${COLOR_RESET}"
fi
echo ""
echo "  ${COLOR_DIM}Total: $TOTAL workshop(s) across $(echo "$HOSTS" | wc -l | tr -d ' ') machine(s)${COLOR_RESET}"
echo ""