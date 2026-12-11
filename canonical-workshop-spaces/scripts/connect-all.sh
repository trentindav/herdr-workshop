#!/usr/bin/env bash
#
# connect-all.sh — Register workshop containers as herdr machines
#
# Connects discovered workshop containers as herdr machines using
# ProxyJump SSH through the physical host machine.
#
# Usage:
#   connect-all.sh               Connect all unregistered workshops
#   connect-all.sh --interactive  Select workshops to connect interactively
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

check_prereqs || exit 1

INTERACTIVE=false
if [ "${1:-}" = "--interactive" ]; then
    INTERACTIVE=true
fi

# ─── Load cache ────────────────────────────────────────────────────────────────

ALL_WORKSHOPS=$(load_workshop_cache)

if [ "$ALL_WORKSHOPS" = "[]" ] || [ -z "$ALL_WORKSHOPS" ]; then
    header "🔗 Connect Workshops"
    warn "No workshop data found. Run ${COLOR_BOLD}discover${COLOR_RESET} first."
    exit 1
fi

# ─── Check for hc ──────────────────────────────────────────────────────────────

if ! command -v "$HC_BIN" &>/dev/null; then
    error "hc (herdr-core) is required to add machines."
    error "Install: curl -fsSL https://releases.herdr.dev/core/install.sh | sh"
    exit 1
fi

# ─── Find unregistered workshops ───────────────────────────────────────────────

TO_CONNECT="[]"

TOTAL=$(echo "$ALL_WORKSHOPS" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)

for i in $(seq 0 $((TOTAL - 1))); do
    WS_JSON=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(json.dumps(ws[$i]))
" 2>/dev/null || echo "{}")

    WS_NAME=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('name',''))" 2>/dev/null || echo "")
    HOST_MACHINE=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('host_machine',''))" 2>/dev/null || echo "")
    WS_IP=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('ip',''))" 2>/dev/null || echo "")
    SSH_TARGET=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('host_target',''))" 2>/dev/null || echo "")
    PROJECT=$(echo "$WS_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin).get('project',''))" 2>/dev/null || echo "")

    [ -z "$WS_NAME" ] && continue

    MACHINE_NAME=$(workshop_machine_name "$HOST_MACHINE" "$WS_NAME" "$PROJECT")

    if is_workshop_registered "$MACHINE_NAME"; then
        continue
    fi

    # Add to connection list (pipe JSON to avoid quoting issues)
    TO_CONNECT=$(printf '%s\n%s' \
        "$TO_CONNECT" \
        "{\"name\":\"$WS_NAME\",\"host_machine\":\"$HOST_MACHINE\",\"host_target\":\"$SSH_TARGET\",\"project\":\"$PROJECT\",\"ip\":\"$WS_IP\",\"machine_name\":\"$MACHINE_NAME\"}" | \
        python3 -c "
import sys, json
conn = json.loads(sys.stdin.readline())
entry = json.loads(sys.stdin.readline())
conn.append(entry)
print(json.dumps(conn))
" 2>/dev/null || echo "$TO_CONNECT")
done

CONNECT_COUNT=$(echo "$TO_CONNECT" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)

header "🔗 Connect Workshops"

if [ "$CONNECT_COUNT" -eq 0 ]; then
    success "All discovered workshops are already registered as herdr machines!"
    exit 0
fi

echo ""
echo "  Found ${COLOR_YELLOW}$CONNECT_COUNT unregistered workshop(s)${COLOR_RESET}"
echo ""

# ─── Interactive mode: select which to connect ─────────────────────────────────

if $INTERACTIVE; then
    echo "  Select workshops to connect:"
    echo ""

    SELECTED_INDICES=()
    for i in $(seq 0 $((CONNECT_COUNT - 1))); do
        WS_INFO=$(echo "$TO_CONNECT" | python3 -c "
import sys, json
conn = json.load(sys.stdin)
e = conn[$i]
folder = str(e.get('project', '')).rstrip('/').split('/')[-1]
label = f'{folder}.{e[\"name\"]}' if folder else e['name']
print(f\"{label} (on {e['host_machine']}, IP: {e['ip']})\")
" 2>/dev/null || echo "unknown")
        echo "  ${COLOR_CYAN}$((i+1))${COLOR_RESET}. $WS_INFO"
    done
    echo "  ${COLOR_CYAN}a${COLOR_RESET}. All workshops"
    echo "  ${COLOR_CYAN}q${COLOR_RESET}. Cancel"
    echo ""

    CHOICE=$(prompt_input "Select (number, a, or q)" "a")
    case "$CHOICE" in
        q|Q) echo ""; info "Cancelled."; exit 0 ;;
        a|A) ;; # all
        *)
            # Parse specific indices
            IFS=',' read -ra indices <<< "$CHOICE"
            FILTERED="[]"
            for idx in "${indices[@]}"; do
                idx=$((idx - 1))
                if [ "$idx" -ge 0 ] && [ "$idx" -lt "$CONNECT_COUNT" ]; then
                    ENTRY=$(echo "$TO_CONNECT" | python3 -c "
import sys, json
conn = json.load(sys.stdin)
print(json.dumps(conn[$idx]))
" 2>/dev/null || echo "{}")
                    FILTERED=$(printf '%s\n%s' \
                        "$FILTERED" "$ENTRY" | \
                        python3 -c "
import sys, json
f = json.loads(sys.stdin.readline())
entry = json.loads(sys.stdin.readline())
f.append(entry)
print(json.dumps(f))
" 2>/dev/null || echo "$FILTERED")
                fi
            done
            TO_CONNECT="$FILTERED"
            CONNECT_COUNT=$(echo "$TO_CONNECT" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)
            ;;
    esac
fi

# ─── Confirm ────────────────────────────────────────────────────────────────────

echo ""
warn "This will add $CONNECT_COUNT workshop(s) as herdr machines."
echo ""
info "Each workshop needs:"
info "  • SSH server running inside the container"
info "  • herdr-core (hc) installed in the container"
info "  • Your SSH key authorized in the container"
echo ""
info "If workshops are not set up for SSH access, run ${COLOR_BOLD}setup-ssh${COLOR_RESET} first."
echo ""

if ! prompt_yes_no "Connect $CONNECT_COUNT workshop(s) now?" "y"; then
    info "Cancelled."
    exit 0
fi

echo ""

# ─── Connect each workshop ──────────────────────────────────────────────────────

SUCCESS_COUNT=0
FAIL_COUNT=0

for i in $(seq 0 $((CONNECT_COUNT - 1))); do
    ENTRY=$(echo "$TO_CONNECT" | python3 -c "
import sys, json
conn = json.load(sys.stdin)
print(json.dumps(conn[$i]))
" 2>/dev/null || echo "{}")

    WS_NAME=$(echo "$ENTRY" | python3 -c "import sys,json; print(json.load(sys.stdin).get('name',''))" 2>/dev/null || echo "")
    HOST_MACHINE=$(echo "$ENTRY" | python3 -c "import sys,json; print(json.load(sys.stdin).get('host_machine',''))" 2>/dev/null || echo "")
    WS_IP=$(echo "$ENTRY" | python3 -c "import sys,json; print(json.load(sys.stdin).get('ip',''))" 2>/dev/null || echo "")
    SSH_TARGET=$(echo "$ENTRY" | python3 -c "import sys,json; print(json.load(sys.stdin).get('host_target',''))" 2>/dev/null || echo "")
    PROJECT=$(echo "$ENTRY" | python3 -c "import sys,json; print(json.load(sys.stdin).get('project',''))" 2>/dev/null || echo "")
    MACHINE_NAME=$(workshop_machine_name "$HOST_MACHINE" "$WS_NAME" "$PROJECT")

    printf "  ${COLOR_BOLD}%-30s${COLOR_RESET} " "$MACHINE_NAME"

    if [ -z "$WS_IP" ]; then
        printf "${COLOR_RED}✖ no IP${COLOR_RESET}\n"
        FAIL_COUNT=$((FAIL_COUNT + 1))
        continue
    fi

    # Add as hc machine via ProxyJump (ssh user inside workshop containers)
    VIA_CMD="ssh -o ProxyJump=${SSH_TARGET} -o StrictHostKeyChecking=accept-new ${WS_SSH_USER}@${WS_IP}"

    err_file=$(mktemp)
    if "$HC_BIN" machine add --name "$MACHINE_NAME" --via "$VIA_CMD" >/dev/null 2>"$err_file"; then
        printf "${COLOR_GREEN}✔ connected${COLOR_RESET}\n"
        SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
    else
        printf "${COLOR_YELLOW}⚠ failed${COLOR_RESET}\n"
        warn "  Could not connect. Workshop may need SSH/hc setup."
        info "  Try: setup-ssh for $WS_NAME on $HOST_MACHINE"
        # Show hc's actual error so the cause isn't hidden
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
        FAIL_COUNT=$((FAIL_COUNT + 1))
    fi
    rm -f "$err_file"
done

# ─── Summary ────────────────────────────────────────────────────────────────────

echo ""
if [ "$SUCCESS_COUNT" -gt 0 ]; then
    success "Connected $SUCCESS_COUNT workshop(s) as herdr machines!"
fi
if [ "$FAIL_COUNT" -gt 0 ]; then
    warn "$FAIL_COUNT workshop(s) could not be connected."
    info "Run ${COLOR_BOLD}setup-ssh${COLOR_RESET} to prepare workshops for herdr access."
fi

echo ""
info "View machines:  ${COLOR_CYAN}hc machine ls${COLOR_RESET}"
info "View in herdr:  ${COLOR_CYAN}herdr${COLOR_RESET} (sidebar shows connected machines)"
info "Run in workshop: ${COLOR_CYAN}hc run --on ws-<name> -- <cmd>${COLOR_RESET}"
echo ""