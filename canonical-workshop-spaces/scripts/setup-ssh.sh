#!/usr/bin/env bash
#
# setup-ssh.sh — Install SSH server and herdr-core in a workshop container
#
# Bootstraps a workshop LXD container to be accessible as a herdr machine:
#   1. SSH into the physical host
#   2. Install openssh-server in the workshop container
#   3. Copy your SSH key into the container
#   4. Install herdr-core (hc) in the container
#
# This needs to be run once per workshop that you want to access via herdr.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$SCRIPT_DIR/lib.sh"

check_prereqs || exit 1

# ─── Load workshops ────────────────────────────────────────────────────────────

ALL_WORKSHOPS=$(load_workshop_cache)

if [ "$ALL_WORKSHOPS" = "[]" ] || [ -z "$ALL_WORKSHOPS" ]; then
    header "🔧 Setup SSH for Workshop"
    echo ""
    warn "No workshop data found. Run ${COLOR_BOLD}discover${COLOR_RESET} first."
    echo ""
    info "Alternatively, provide details manually:"
    echo ""
    SSH_TARGET=$(prompt_input "SSH target of physical machine" "")
    WORKSHOP_NAME=$(prompt_input "Workshop container name" "dev")
    WORKSHOP_IP=$(prompt_input "Container IP" "")

    if [ -n "$SSH_TARGET" ] && [ -n "$WORKSHOP_NAME" ]; then
        setup_workshop_ssh "$SSH_TARGET" "$WORKSHOP_NAME" "$WORKSHOP_IP"
        exit $?
    fi

    error "Aborted."
    exit 1
fi

header "🔧 Setup SSH for Workshop"
echo "  Prepare a workshop container for herdr machine connectivity."
echo ""

# ─── Select workshop ───────────────────────────────────────────────────────────

TOTAL=$(echo "$ALL_WORKSHOPS" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)

echo "  Select a workshop to set up:"
echo ""
for i in $(seq 0 $((TOTAL - 1))); do
    WS_NAME=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('name', ''))
" 2>/dev/null || echo "?")
    HOST=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('host_machine', ''))
" 2>/dev/null || echo "?")
    IP=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('ip', '(no IP)'))
" 2>/dev/null || echo "?")
    LABEL=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
w = ws[$i]
folder = str(w.get('project', '')).rstrip('/').split('/')[-1]
print(f'{folder}.{w[\"name\"]}' if folder else w.get('name', '?'))
" 2>/dev/null || echo "?")

    printf "  ${COLOR_CYAN}%2d${COLOR_RESET}. ${COLOR_BOLD}%-26s${COLOR_RESET} on %s  (IP: %s)\n" \
        $((i+1)) "$LABEL" "$HOST" "$IP"
done
echo ""

CHOICE=$(prompt_input "Select workshop (number)" "1")
IDX=$((CHOICE - 1))

if [ "$IDX" -lt 0 ] || [ "$IDX" -ge "$TOTAL" ]; then
    error "Invalid selection."
    exit 1
fi

WS_NAME=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$IDX].get('name', ''))
" 2>/dev/null || echo "")
SSH_TARGET=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$IDX].get('host_target', ''))
" 2>/dev/null || echo "")
WS_IP=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$IDX].get('ip', ''))
" 2>/dev/null || echo "")
WS_PROJECT=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$IDX].get('project', ''))
" 2>/dev/null || echo "")

if [ -z "$WS_NAME" ] || [ -z "$SSH_TARGET" ]; then
    error "Missing workshop data."
    exit 1
fi

echo ""
info "Setting up workshop: ${COLOR_BOLD}$WS_NAME${COLOR_RESET}"
info "Physical host:       ${COLOR_BOLD}$SSH_TARGET${COLOR_RESET}"
info "Container IP:        ${COLOR_CYAN}${WS_IP:-"(unknown — will detect)"}${COLOR_RESET}"
echo ""

if ! prompt_yes_no "Proceed with SSH setup?" "y"; then
    info "Cancelled."
    exit 0
fi

echo ""

# ─── Run setup ──────────────────────────────────────────────────────────────────

# Detect IP if not known
if [ -z "$WS_IP" ]; then
    info "Detecting workshop container IP..."
    WS_IP=$(get_workshop_ip "$SSH_TARGET" "$WS_NAME" "$WS_PROJECT" || echo "")
    if [ -n "$WS_IP" ]; then
        success "  Container IP: $WS_IP"
    else
        warn "  Could not detect IP. Container may not be running."
        WS_IP=$(prompt_input "Enter container IP manually" "")
        if [ -z "$WS_IP" ]; then
            error "No IP provided. Aborted."
            exit 1
        fi
    fi
fi

echo ""
setup_workshop_ssh "$SSH_TARGET" "$WS_NAME" "$WS_IP" "$WS_PROJECT"

echo ""
success "Setup complete for '$WS_NAME' on $SSH_TARGET"
echo ""
info "Now connect it as a herdr machine:"
echo "  hc machine add --name $(workshop_machine_name "$SSH_TARGET" "$WS_NAME" "$WS_PROJECT") --via 'ssh -o ProxyJump=${SSH_TARGET} ${WS_SSH_USER}@${WS_IP}'"
echo ""
info "Or run the ${COLOR_BOLD}connect${COLOR_RESET} action to do this automatically."
echo ""