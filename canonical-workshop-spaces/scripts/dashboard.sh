#!/usr/bin/env bash
#
# dashboard.sh — Workshop Machines Dashboard overlay pane
#
# Shows discovered workshops across herdr machines and their
# connection status with quick-action keybindings.
#
# Refresh: press 'r' or wait 10 seconds.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

# ─── Dashboard render ──────────────────────────────────────────────────────────

render_dashboard() {
    clear

    printf "${COLOR_BOLD}%-${COLUMNS}s${COLOR_RESET}\n" \
        "╔══════════════════════════════════════════════════════════════╗"
    printf "${COLOR_BOLD}%-${COLUMNS}s${COLOR_RESET}\n" \
        "║           🏗️  Workshop Machines Dashboard                   ║"
    printf "${COLOR_BOLD}%-${COLUMNS}s${COLOR_RESET}\n" \
        "╚══════════════════════════════════════════════════════════════╝"
    echo ""

    # ── hc machines ──
    echo "  ${COLOR_BOLD}Physical Machines:${COLOR_RESET}"
    MACHINES=$(get_hc_machines 2>/dev/null || echo "[]")
    MACHINE_COUNT=$(echo "$MACHINES" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)
    if [ "$MACHINE_COUNT" -gt 0 ]; then
        echo "$MACHINES" | python3 -c "
import sys, json
machines = json.load(sys.stdin)
for m in machines:
    name = m.get('name', '?')
    addr = m.get('addr', '')
    if addr:
        print(f'  🟢 {name}  ({addr})')
    else:
        print(f'  🟢 {name}')
" 2>/dev/null
    else
        echo "  ${COLOR_DIM}(no hc machines configured)${COLOR_RESET}"
    fi
    echo ""

    # ── Workshops ──
    echo "  ${COLOR_BOLD}Workshop Containers:${COLOR_RESET}"
    ALL_WORKSHOPS=$(load_workshop_cache 2>/dev/null || echo "[]")
    TOTAL=$(echo "$ALL_WORKSHOPS" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)

    if [ "$TOTAL" -gt 0 ]; then
        REG=0
        UNREG=0
        for i in $(seq 0 $((TOTAL - 1))); do
            WS=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
e = ws[$i]
print(f\"{e['name']}|{e['host_machine']}|{e.get('ip','')}|{e.get('project','')}\")
" 2>/dev/null || echo "?|?|?|?")

            WS_NAME=$(echo "$WS" | cut -d'|' -f1)
            HOST=$(echo "$WS" | cut -d'|' -f2)
            IP=$(echo "$WS" | cut -d'|' -f3)
            PROJECT=$(echo "$WS" | cut -d'|' -f4)

            MACHINE_NAME=$(workshop_machine_name "$HOST" "$WS_NAME" "$PROJECT")

            if is_workshop_registered "$MACHINE_NAME" 2>/dev/null; then
                REG=$((REG + 1))
                echo "  ${COLOR_GREEN}●${COLOR_RESET} $WS_NAME @ $HOST (${COLOR_GREEN}connected${COLOR_RESET})"
            else
                UNREG=$((UNREG + 1))
                echo "  ${COLOR_YELLOW}○${COLOR_RESET} $WS_NAME @ $HOST (${COLOR_YELLOW}not connected${COLOR_RESET})"
            fi
        done
        echo ""
        if [ "$REG" -gt 0 ]; then echo "  ${COLOR_GREEN}●${COLOR_RESET} $REG connected"; fi
        if [ "$UNREG" -gt 0 ]; then echo "  ${COLOR_YELLOW}○${COLOR_RESET} $UNREG available"; fi
    else
        echo "  ${COLOR_DIM}(run 'discover' to scan for workshops)${COLOR_RESET}"
    fi

    # ── Quick actions ──
    echo ""
    printf "  ${COLOR_DIM}────────────────────────────────────────────${COLOR_RESET}\n"
    printf "  ${COLOR_BOLD}Actions:${COLOR_RESET}\n"
    printf "  ${COLOR_GREEN}d${COLOR_RESET}) Discover  ${COLOR_GREEN}l${COLOR_RESET}) List   ${COLOR_GREEN}c${COLOR_RESET}) Connect   ${COLOR_GREEN}r${COLOR_RESET}) Refresh\n"
    printf "  ${COLOR_GREEN}q${COLOR_RESET}) Quit\n"
    echo ""
    printf "  Auto-refreshing every 10s. Press a key for action.\n"
}

# ─── Main loop ────────────────────────────────────────────────────────────────

setup_term() {
    stty -echo -icanon time 0 min 0 2>/dev/null || true
}

restore_term() {
    stty echo icanon 2>/dev/null || true
}

trap restore_term EXIT INT TERM

setup_term

while true; do
    render_dashboard

    KEY=""
    if read -r -t 10 -N 1 KEY 2>/dev/null; then
        case "$KEY" in
            q|Q) clear; exit 0 ;;
            d|D)
                restore_term
                "$SCRIPT_DIR/discover.sh"
                setup_term
                ;;
            l|L)
                restore_term
                "$SCRIPT_DIR/list-workshops.sh"
                echo ""
                info "Press Enter to return..."
                read -r
                setup_term
                ;;
            c|C)
                restore_term
                "$SCRIPT_DIR/connect-all.sh"
                setup_term
                ;;
            r|R) ;; # just refresh on next loop
        esac
    fi
done