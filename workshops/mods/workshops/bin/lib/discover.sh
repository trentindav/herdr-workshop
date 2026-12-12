#!/usr/bin/env bash
#
# discover.sh — Scan registered herdr physical machines for Workshop containers
#
# For each known herdr machine, SSH in and run:
#   workshop list --global
#
# This computer is scanned too (as host "local"), without ssh.
#
# Then for each workshop found, get its LXD container IP so it can be
# registered as a herdr machine: via ProxyJump, or directly when local.
#
# Results are cached in ~/.local/state/workshop-machines/workshops.json
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

check_prereqs || exit 1

# ─── Header ────────────────────────────────────────────────────────────────────

header "🔍 Workshop Discovery"
echo "  Scanning your registered herdr physical machines for"
echo "  Canonical Workshop LXD containers..."
echo ""

# ─── Get herdr machines ───────────────────────────────────────────────────────

MACHINES=$(get_hc_machines)

if [ "$MACHINES" = "[]" ] || [ -z "$MACHINES" ]; then
    MACHINES="[]"
    info "No hc machines registered: scanning this computer only."
    info "(Add hosts with: hc machine add user@host --name my-machine)"
fi

# Count machines
MACHINE_COUNT=$(echo "$MACHINES" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)
success "Found $MACHINE_COUNT hc machine(s)"
echo ""

# ─── Discover workshops on each machine ───────────────────────────────────────

ALL_WORKSHOPS="[]"
TOTAL_FOUND=0

# This computer first: hc doesn't list it. Quietly skipped without Workshop.
if command -v workshop &>/dev/null; then
    ALL_WORKSHOPS=$(discover_workshops_on_machine "$LOCAL_HOST")
    TOTAL_FOUND=$(echo "$ALL_WORKSHOPS" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)
    [ "$TOTAL_FOUND" -gt 0 ] && info "  Found ${COLOR_GREEN}$TOTAL_FOUND workshop(s)${COLOR_RESET} on ${COLOR_BOLD}this computer${COLOR_RESET}"
fi

for i in $(seq 0 $((MACHINE_COUNT - 1))); do
    MACHINE_LABEL=$(echo "$MACHINES" | python3 -c "
import sys, json
machines = json.load(sys.stdin)
print(machines[$i].get('label', machines[$i].get('name', '')))
" 2>/dev/null || echo "machine-$i")

    # Skip workshop machines (don't recurse)
    if is_workshop_machine_name "$MACHINE_LABEL"; then
        info "  Skipping ${COLOR_DIM}$MACHINE_LABEL${COLOR_RESET} (workshop machine, not a physical host)"
        continue
    fi

    WORKSHOPS=$(discover_workshops_on_machine "$MACHINE_LABEL")

    if [ "$WORKSHOPS" != "[]" ]; then
        COUNT=$(echo "$WORKSHOPS" | python3 -c "import sys,json; print(len(json.load(sys.stdin)))" 2>/dev/null || echo 0)
        TOTAL_FOUND=$((TOTAL_FOUND + COUNT))
        info "  Found ${COLOR_GREEN}$COUNT workshop(s)${COLOR_RESET} on ${COLOR_BOLD}$MACHINE_LABEL${COLOR_RESET}"
    fi

    # Merge into all workshops (pass both JSON arrays via heredoc)
    ALL_WORKSHOPS=$(python3 -c "
import json, sys
all_w = json.loads('''$ALL_WORKSHOPS''')
new_w = json.loads('''$WORKSHOPS''')
all_w.extend(new_w)
print(json.dumps(all_w))
" 2>/dev/null || echo "$ALL_WORKSHOPS")
done

echo ""
if [ "$TOTAL_FOUND" -eq 0 ]; then
    warn "No Canonical Workshop containers found on any machine."
    echo ""
    info "Make sure the target machines have:"
    info "  • Canonical Workshop CLI — sudo snap install --classic workshop"
    info "  • LXD — sudo snap install lxd"
    info "  • Workshops created — workshop init my-workshop ... && workshop launch"
    echo ""
    save_workshop_cache "[]"
    exit 0
fi

success "Discovered $TOTAL_FOUND workshop(s) total"

# ─── Get container IPs ─────────────────────────────────────────────────────────

echo ""
header "🌐 Workshop Details"
echo ""

ENRICHED_WORKSHOPS="[]"

for i in $(seq 0 $((TOTAL_FOUND - 1))); do
    WS_NAME=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('name', ''))
" 2>/dev/null || echo "unknown")

    HOST_MACHINE=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('host_machine', ''))
" 2>/dev/null || echo "unknown")

    SSH_TARGET=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('host_target', ''))
" 2>/dev/null || echo "unknown")

    STATUS=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('status', 'unknown'))
" 2>/dev/null || echo "unknown")

    PROJECT=$(echo "$ALL_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('project', ''))
" 2>/dev/null || echo "")

    WS_LABEL=$(workshop_display_name "$PROJECT" "$WS_NAME")
    printf "  ${COLOR_BOLD}%s${COLOR_RESET} on ${COLOR_CYAN}%s${COLOR_RESET}" "$WS_LABEL" "$HOST_MACHINE"
    echo " — status: $STATUS"

    # Get container IP from the host
    WORKSHOP_IP=$(get_workshop_ip "$SSH_TARGET" "$WS_NAME" "$PROJECT" || echo "")

    if [ -n "$WORKSHOP_IP" ]; then
        if [ "$HOST_MACHINE" = "$LOCAL_HOST" ]; then echo "         IP: $WORKSHOP_IP  (direct, this computer)"; else echo "         IP: $WORKSHOP_IP  (ProxyJump via $HOST_MACHINE)"; fi
    else
        echo "         IP: (not reachable — container may be stopped)"
    fi
    echo ""

    # Build enriched entry (pass JSON via piped stdin to avoid quoting issues)
    ENRICHED_WORKSHOPS=$(printf '%s\n%s' \
        "$ENRICHED_WORKSHOPS" \
        "{\"name\":\"$WS_NAME\",\"host_machine\":\"$HOST_MACHINE\",\"host_target\":\"$SSH_TARGET\",\"status\":\"$STATUS\",\"project\":\"$PROJECT\",\"ip\":\"$WORKSHOP_IP\"}" | \
        python3 -c "
import sys, json
enriched = json.loads(sys.stdin.readline())
entry = json.loads(sys.stdin.readline())
enriched.append(entry)
print(json.dumps(enriched))
" 2>/dev/null || echo "$ENRICHED_WORKSHOPS")
done

# Save enriched data
save_workshop_cache "$ENRICHED_WORKSHOPS"

# ─── Next steps ────────────────────────────────────────────────────────────────

echo ""
header "📋 Next Steps"

REGISTERED=0
UNREGISTERED=0

for i in $(seq 0 $((TOTAL_FOUND - 1))); do
    WS_NAME=$(echo "$ENRICHED_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('name', ''))
" 2>/dev/null || echo "")
    HOST_MACHINE=$(echo "$ENRICHED_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('host_machine', ''))
" 2>/dev/null || echo "")
    IP=$(echo "$ENRICHED_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('ip', ''))
" 2>/dev/null || echo "")
    PROJECT=$(echo "$ENRICHED_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('project', ''))
" 2>/dev/null || echo "")

    MACHINE_NAME=$(workshop_machine_name "$HOST_MACHINE" "$WS_NAME" "$PROJECT")

    if is_workshop_registered "$MACHINE_NAME"; then
        REGISTERED=$((REGISTERED + 1))
    else
        UNREGISTERED=$((UNREGISTERED + 1))
        SSH_TARGET=$(echo "$ENRICHED_WORKSHOPS" | python3 -c "
import sys, json
ws = json.load(sys.stdin)
print(ws[$i].get('host_target', ''))
" 2>/dev/null || echo "")
        echo "  ${COLOR_YELLOW}•${COLOR_RESET} $(workshop_display_name "$PROJECT" "$WS_NAME") on $HOST_MACHINE"
        if [ -n "$IP" ]; then
            echo "    Connect: ${COLOR_CYAN}hc machine add --name $MACHINE_NAME --via '$(workshop_via "$SSH_TARGET" "$IP")'${COLOR_RESET}"
        else
            echo "    ${COLOR_DIM}stopped — workshop start $WS_NAME (in its project), then discover again${COLOR_RESET}"
        fi
    fi
done

echo ""
if [ "$UNREGISTERED" -gt 0 ]; then
    info "Run ${COLOR_BOLD}connect-all${COLOR_RESET} to register all unconnected workshops as herdr machines."
    info "Or run ${COLOR_BOLD}connect${COLOR_RESET} for interactive selection."
    echo ""
    info "Workshop containers need SSH server + hc to work as herdr machines."
    info "Run ${COLOR_BOLD}setup-ssh${COLOR_RESET} to bootstrap this."
else
    success "All $REGISTERED discovered workshops are already registered as herdr machines!"
fi

echo ""
success "Discovery complete."