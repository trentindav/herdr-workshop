#!/usr/bin/env bash
#
# lib.sh — shared library for workshop-machines
#
# Provides:
#   - herdr-core machine discovery helpers
#   - SSH-based workshop discovery on remote machines
#   - Consistent output formatting
#   - Cache management for discovered workshops
#

set -euo pipefail

# ─── Constants ──────────────────────────────────────────────────────────────────

PLUGIN_ID="workshop-machines"
HC_BIN="${HC_BIN:-hc}"

# Runs a command on a host: `"$HOST_SH" <target> <command>` (ssh, or here).
HOST_SH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/host-sh"
# This computer as a host: its label, ssh target and machine-name part.
# hc never lists it; the mod uses the same name (LOCAL_HOST in workshops.js).
LOCAL_HOST="local"

# State directory for discovered workshops
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/workshop-machines"
WORKSHOP_CACHE="$STATE_DIR/workshops.json"

# Colors
ESC=$'\033'
COLOR_RESET="${ESC}[0m"
COLOR_GREEN="${ESC}[0;32m"
COLOR_BLUE="${ESC}[0;34m"
COLOR_YELLOW="${ESC}[1;33m"
COLOR_RED="${ESC}[0;31m"
COLOR_CYAN="${ESC}[0;36m"
COLOR_BOLD="${ESC}[1m"
COLOR_DIM="${ESC}[2m"

# ─── Output helpers ────────────────────────────────────────────────────────────

info()    { printf "${COLOR_BLUE}ℹ${COLOR_RESET} %s\n" "$*"; }
success() { printf "${COLOR_GREEN}✔${COLOR_RESET} %s\n" "$*"; }
warn()    { printf "${COLOR_YELLOW}⚠${COLOR_RESET} %s\n" "$*" >&2; }
error()   { printf "${COLOR_RED}✖${COLOR_RESET} %s\n" "$*" >&2; }
header()  { printf "\n${COLOR_BOLD}%s${COLOR_RESET}\n" "$*"; }
dim()     { printf "${COLOR_CYAN}%s${COLOR_RESET}\n" "$*"; }

# ─── Prompt helpers ────────────────────────────────────────────────────────────

prompt_input() {
    local prompt="$1"
    local default="${2:-}"
    local input

    # Prompt goes to stderr so that $(...) captures only the answer
    if [ -n "$default" ]; then
        printf "${COLOR_BOLD}%s${COLOR_RESET} [${COLOR_CYAN}%s${COLOR_RESET}]: " "$prompt" "$default" >&2
    else
        printf "${COLOR_BOLD}%s${COLOR_RESET}: " "$prompt" >&2
    fi

    read -r input
    echo "${input:-$default}"
}

prompt_yes_no() {
    local prompt="$1"
    local default="${2:-y}"
    local answer

    # Prompt goes to stderr so that $(...) captures only the answer
    if [ "$default" = "y" ]; then
        printf "${COLOR_BOLD}%s${COLOR_RESET} [${COLOR_GREEN}Y${COLOR_RESET}/n]: " "$prompt" >&2
    else
        printf "${COLOR_BOLD}%s${COLOR_RESET} [y/${COLOR_GREEN}N${COLOR_RESET}]: " "$prompt" >&2
    fi

    read -r answer
    case "${answer:-$default}" in
        [yY]|[yY][eE][sS]) return 0 ;;
        *) return 1 ;;
    esac
}

# ─── hc machine helpers ────────────────────────────────────────────────────────

# Get list of all registered hc physical machines
# Returns JSON array: [{"name": "...", "addr": "...", "status": "..."}]
# Field mapping from `hc machine ls --json`:
#   name  <- name (falls back to host)
#   addr  <- target (falls back to host, then name) — the SSH target
#   status<- state
get_hc_machines() {
    if ! command -v "$HC_BIN" &>/dev/null; then
        echo "[]"
        return 1
    fi

    local output
    # hc outputs JSON when piped, so this works via the $() capture
    output=$("$HC_BIN" machine ls --json 2>/dev/null || echo '{"machines":[]}')

    # Parse the {"machines": [...]} format into a bare array
    echo "$output" | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    machines = []
    for m in data.get('machines', []):
        machines.append({
            'name': m.get('name') or m.get('host', ''),
            'addr': m.get('target') or m.get('host') or m.get('name', ''),
            'status': m.get('state', '')
        })
    print(json.dumps(machines))
except: print('[]')
" 2>/dev/null || echo "[]"
}

# Check if a machine name was created by this mod (ws- prefix)
is_workshop_machine_name() {
    local name="$1"
    [[ "$name" == ws-* ]]
}

# Get SSH target for a hc machine
get_machine_ssh_target() {
    local machine_name="$1"
    if [ "$machine_name" = "$LOCAL_HOST" ]; then echo "$LOCAL_HOST"; return 0; fi
    local machines
    machines=$(get_hc_machines)

    echo "$machines" | python3 -c "
import sys, json
name = sys.argv[1]
result = ''
try:
    machines = json.load(sys.stdin)
    for m in machines:
        if m.get('name') == name:
            result = m.get('addr', '')
            break
except Exception:
    pass
print(result)
" "$machine_name" 2>/dev/null || echo "$machine_name"
}

# ─── Remote workshop discovery ─────────────────────────────────────────────────

# SSH into a machine and list workshops globally
# Returns JSON array of workshops found (stdout must stay JSON-only —
# human-readable status goes to stderr)
#
# Remote table format (`workshop list --global`):
#   PROJECT  WORKSHOP  STATUS  NOTES
#   ~/repo/personal/notes  dev  Ready  -
# Columns are separated by 2+ spaces (column-aligned output).
# The LXD container for a workshop is named "<name>-<hash>" in the
# per-user "workshop.<user>" LXD project.
discover_workshops_on_machine() {
    local machine_label="$1"
    local ssh_target
    ssh_target=$(get_machine_ssh_target "$machine_label")

    info "Scanning ${COLOR_BOLD}$machine_label${COLOR_RESET} ($ssh_target)..." >&2

    local workshop_output
    workshop_output=$("$HOST_SH" "$ssh_target" \
        "workshop list --global 2>/dev/null || echo 'WORKSHOP_NOT_FOUND'" 2>/dev/null || echo "SSH_FAILED")

    if [ "$workshop_output" = "SSH_FAILED" ]; then
        warn "  Cannot reach $machine_label — SSH connection failed"
        echo "[]"
        return 0
    fi

    if [ "$workshop_output" = "WORKSHOP_NOT_FOUND" ]; then
        info "  No workshop CLI found on $machine_label" >&2
        echo "[]"
        return 0
    fi

    local workshops_json
    workshops_json=$(echo "$workshop_output" | WORKSHOP_HOST_LABEL="$machine_label" WORKSHOP_HOST_TARGET="$ssh_target" python3 -c "
import sys, json, os, re
machine_label = os.environ['WORKSHOP_HOST_LABEL']
ssh_target = os.environ['WORKSHOP_HOST_TARGET']
workshops = []
for line in sys.stdin.read().strip().split('\n'):
    line = line.strip()
    if not line:
        continue
    parts = re.split(r'\s{2,}', line)
    if parts[0] == 'PROJECT':
        continue
    if len(parts) >= 3:
        workshops.append({
            'project': parts[0],
            'name': parts[1],
            'status': parts[2],
            'host_machine': machine_label,
            'host_target': ssh_target
        })
print(json.dumps(workshops))
" 2>/dev/null || echo "[]")

    echo "$workshops_json"
}

# Get LXD container IP for a workshop (run on the physical machine)
#
# Workshop containers live in per-user LXD projects ("workshop.<user>")
# and are named "<workshop>-<hash>", not the bare workshop name — so we
# list all projects and prefix-match, skipping the snapshots project.
# Several workshops may share a name ("dev" of different projects): when a
# project path is given, prefer the container whose workshop.project device
# source matches it (by basename) — else the first match wins.
get_workshop_ip() {
    local ssh_target="$1"
    local workshop_name="$2"
    local project_path="${3:-}"

    local raw
    raw=$("$HOST_SH" "$ssh_target" \
        "lxc list --all-projects --format json 2>/dev/null" 2>/dev/null || echo "")

    if [ -z "$raw" ]; then
        echo ""
        return 0
    fi

    printf '%s' "$raw" | python3 -c '
import sys, json
workshop_name, project_path = sys.argv[1], sys.argv[2]
base = project_path.rstrip("/").split("/")[-1] if project_path else ""
matches = []
try:
    data = json.load(sys.stdin)
    if not isinstance(data, list): data = [data]
    for c in data:
        project = c.get("project") or ""
        # workshop.<user> only: not snapshots, not other LXD projects
        if not (project == "workshop" or project.startswith("workshop.")): continue
        name = c.get("name", "")
        if not (name == workshop_name or name.startswith(workshop_name + "-")): continue
        devs = c.get("expanded_devices") or c.get("devices") or {}
        source = (devs.get("workshop.project") or {}).get("source", "")
        src_base = source.rstrip("/").split("/")[-1]
        # a container of another project never stands in (no borrowed IPs)
        if base and src_base and src_base != base: continue
        preferred = bool(base) and src_base == base
        matches.append((preferred, c))
except Exception:
    pass
if base:
    matches.sort(key=lambda m: not m[0])
for _, c in matches:
    network = (c.get("state") or {}).get("network") or {}
    for info in network.values():
        for addr in (info.get("addresses") or []):
            if addr.get("family") == "inet" and addr.get("scope") == "global":
                print(addr.get("address", ""))
                sys.exit(0)
' "$workshop_name" "$project_path" 2>/dev/null || true
}

# ─── Cache management ──────────────────────────────────────────────────────────

save_workshop_cache() {
    mkdir -p "$STATE_DIR"
    cat > "$WORKSHOP_CACHE" <<< "$1"
}

load_workshop_cache() {
    if [ -f "$WORKSHOP_CACHE" ]; then
        cat "$WORKSHOP_CACHE"
    else
        echo "[]"
    fi
}

# ─── Naming ─────────────────────────────────────────────────────────────────────

# Sanitized folder name from a workshop's project path
# ("~/repo/x/My.Repo" -> "my-repo"); empty when no path.
project_folder_name() {
    local project="${1:-}"
    local folder=""
    if [ -n "$project" ]; then
        project="${project%"${project##*[!/]}"}"   # drop trailing slashes
        folder="${project##*/}"
        folder="${folder,,}"
        folder=$(printf '%s' "$folder" | tr -c 'a-z0-9_-' '-')
        folder=$(printf '%s' "$folder" | sed -e 's/^-*//' -e 's/-*$//')
    fi
    echo "$folder"
}

# Display label for a workshop: "<project-folder>.<workshop>" (folder =
# basename of the project path) so same-named workshops ("dev" of several
# projects) stay distinguishable; bare workshop name when no project.
workshop_display_name() {
    local project="${1:-}"
    local ws_name="$2"
    local base=""
    project="${project%"${project##*[!/]}"}"   # drop trailing slashes
    [ -n "$project" ] && base="${project##*/}"
    if [ -n "$base" ]; then
        echo "${base}.${ws_name}"
    else
        echo "$ws_name"
    fi
}

# herdr machine name for a workshop container: ws-<host>-<folder>-<workshop>
# (folder = sanitized basename of the workshop's project path); falls back
# to ws-<host>-<workshop> when the project is unknown. hc caps machine names
# at 32 chars, so the folder is truncated when needed (never host/workshop).
# The --via command for `hc machine add`: ProxyJump through the host, or
# straight to the container's IP when the host is this computer ("local" or
# empty target). Same as viaCommand in workshops.js.
workshop_via() {
    local ssh_target="$1"
    local workshop_ip="$2"
    if [ -z "$ssh_target" ] || [ "$ssh_target" = "$LOCAL_HOST" ]; then
        echo "ssh -o StrictHostKeyChecking=accept-new ${WS_SSH_USER:-workshop}@${workshop_ip}"
    else
        echo "ssh -o ProxyJump=${ssh_target} -o StrictHostKeyChecking=accept-new ${WS_SSH_USER:-workshop}@${workshop_ip}"
    fi
}

workshop_machine_name() {
    local host_machine="$1"
    local workshop_name="$2"
    local project="${3:-}"
    local folder
    folder=$(project_folder_name "$project")
    if [ -n "$folder" ]; then
        local name="ws-${host_machine}-${folder}-${workshop_name}"
        if [ "${#name}" -gt 32 ]; then
            # overhead: "ws-" + two dashes = 5
            local budget=$((32 - 5 - ${#host_machine} - ${#workshop_name}))
            if [ "$budget" -gt 0 ]; then
                folder="${folder:0:$budget}"
                name="ws-${host_machine}-${folder}-${workshop_name}"
            else
                name="ws-${host_machine}-${workshop_name}"
            fi
        fi
        echo "$name"
    else
        echo "ws-${host_machine}-${workshop_name}"
    fi
}

# Check if a workshop is already registered as a hc machine
is_workshop_registered() {
    local machine_name="$1"

    if ! command -v "$HC_BIN" &>/dev/null; then
        return 1
    fi

    local output
    output=$("$HC_BIN" machine ls --json 2>/dev/null || echo '{"machines":[]}')

    echo "$output" | python3 -c "
import sys, json
name = sys.argv[1]
try:
    data = json.load(sys.stdin)
    found = any(m.get('name') == name for m in data.get('machines', []))
    sys.exit(0 if found else 1)
except Exception:
    sys.exit(1)
" "$machine_name" 2>/dev/null
}

# ─── SSH setup ─────────────────────────────────────────────────────────────────

# SSH user inside workshop containers (created by the workshop CLI)
WS_SSH_USER="${WS_SSH_USER:-workshop}"

# Find the LXD container backing a workshop on a physical host.
# Prints "<container_name> <lxd_project>" on stdout, returns 1 if not found.
# Workshop containers live in per-user LXD projects ("workshop.<user>")
# and are named "<workshop>-<hash>"; snapshot projects are skipped.
# Several workshops may share a name ("dev" of different projects): when a
# project path is given, prefer the container whose workshop.project device
# source matches it (by basename) — else the first match wins.
find_workshop_container() {
    local ssh_target="$1"
    local workshop_name="$2"
    local project_path="${3:-}"

    local raw
    raw=$("$HOST_SH" "$ssh_target" \
        "lxc list --all-projects --format json 2>/dev/null" 2>/dev/null || echo "")

    [ -z "$raw" ] && return 1

    local result
    result=$(printf '%s' "$raw" | python3 -c '
import sys, json
workshop_name, project_path = sys.argv[1], sys.argv[2]
base = project_path.rstrip("/").split("/")[-1] if project_path else ""
matches = []
try:
    data = json.load(sys.stdin)
    if not isinstance(data, list): data = [data]
    for c in data:
        project = c.get("project") or ""
        # workshop.<user> only: not snapshots, not other LXD projects
        if not (project == "workshop" or project.startswith("workshop.")): continue
        name = c.get("name", "")
        if not (name == workshop_name or name.startswith(workshop_name + "-")): continue
        devs = c.get("expanded_devices") or c.get("devices") or {}
        source = (devs.get("workshop.project") or {}).get("source", "")
        src_base = source.rstrip("/").split("/")[-1]
        # a container of another project never stands in (no borrowed IPs)
        if base and src_base and src_base != base: continue
        preferred = bool(base) and src_base == base
        running = (c.get("status") or "").upper() in ("RUNNING", "READY")
        matches.append((preferred, running, name, project))
except Exception:
    pass
if matches:
    matches.sort(key=lambda m: (not m[0], not m[1]))
    print(matches[0][2], matches[0][3])
' "$workshop_name" "$project_path" 2>/dev/null)

    [ -n "$result" ] || return 1
    echo "$result"
}

setup_workshop_ssh() {
    local ssh_target="$1"
    local workshop_name="$2"
    local workshop_ip="${3:-}"
    local project_path="${4:-}"

    header "Setting up SSH in workshop '$workshop_name' on $ssh_target"

    # Localize container name + LXD project
    local container_name project
    if ! read -r container_name project < <(find_workshop_container "$ssh_target" "$workshop_name" "$project_path"); then
        error "  No LXD container found for workshop '$workshop_name' on $ssh_target"
        return 1
    fi
    success "  Container: $container_name (LXD project: $project)"

    # Ensure sshd is installed and running (idempotent) — show the
    # container's own words if it fails, don't eat them.
    info "  Ensuring SSH server is installed and running..."
    local sshd_log
    sshd_log=$(mktemp)
    if timeout 300 "$HOST_SH" "$ssh_target" \
        "lxc exec '$container_name' --project '$project' -- bash -c '
            dpkg -s openssh-server >/dev/null 2>&1 || { apt-get update -qq && apt-get install -y -qq openssh-server; }
            systemctl enable --now ssh 2>/dev/null || { pgrep -x sshd >/dev/null || /usr/sbin/sshd; }
        '" >"$sshd_log" 2>&1; then
        success "  SSH server ready"
    else
        warn "  SSH server setup may need attention:"
        sed 's/^/    /' "$sshd_log" | tail -n 5 >&2
    fi
    rm -f "$sshd_log"

    # Authorize our SSH key for the workshop user (base64 transport avoids quoting issues)
    local pubkey
    pubkey=$(cat ~/.ssh/id_*.pub 2>/dev/null | head -1)
    if [ -n "$pubkey" ]; then
        local pubkey_b64
        pubkey_b64=$(printf '%s' "$pubkey" | base64 -w0)
        info "  Authorizing SSH key for user '${WS_SSH_USER}'..."
        local remote_script
        remote_script=$(cat <<EOF
set -e
user='$WS_SSH_USER'
key='$pubkey_b64'
home=\$(getent passwd "\$user" | cut -d: -f6)
[ -n "\$home" ] || { echo "user \$user not found" >&2; exit 1; }
mkdir -p "\$home/.ssh"
chmod 700 "\$home/.ssh"
echo "\$key" | base64 -d >> "\$home/.ssh/authorized_keys"
chmod 600 "\$home/.ssh/authorized_keys"
chown -R "\$user:\$user" "\$home/.ssh" 2>/dev/null || chown -R "\$user" "\$home/.ssh"
EOF
)
        local key_log
        key_log=$(mktemp)
        if timeout 120 "$HOST_SH" "$ssh_target" \
            "lxc exec '$container_name' --project '$project' -- bash -s" >"$key_log" 2>&1 <<<"$remote_script"; then
            success "  SSH key authorized"
        else
            warn "  Failed to authorize SSH key:"
            sed 's/^/    /' "$key_log" | tail -n 5 >&2
        fi
        rm -f "$key_log"
    else
        warn "  No SSH public key found (~/.ssh/id_*.pub) — workshop will need password auth"
    fi

    # Install herdr-core inside the workshop (needed for herdr machine features)
    info "  Installing herdr-core (hc) inside the workshop..."
    local hc_log
    hc_log=$(mktemp)
    if timeout 300 "$HOST_SH" "$ssh_target" \
        "lxc exec '$container_name' --project '$project' -- su -l '$WS_SSH_USER' -s /bin/bash -c \
            'curl -fsSL https://releases.herdr.dev/core/install.sh | sh'" >"$hc_log" 2>&1; then
        success "  herdr-core installed"
    else
        warn "  hc install failed (SSH access will still work):"
        sed 's/^/    /' "$hc_log" | tail -n 5 >&2
    fi
    rm -f "$hc_log"

    echo ""
    if [ -n "$workshop_ip" ]; then
        info "  Test with: $(workshop_via "$ssh_target" "$workshop_ip")"
    fi
    info "  Or run ${COLOR_BOLD}connect-all${COLOR_RESET} to register it as a herdr machine."
}

# ─── Prerequisites ──────────────────────────────────────────────────────────────

check_prereqs() {
    local ok=true

    if ! command -v "$HC_BIN" &>/dev/null; then
        warn "hc (herdr-core) not found. Install from https://herdr.dev"
        ok=false
    fi

    if ! command -v ssh &>/dev/null; then
        error "SSH client not found. Install OpenSSH."
        ok=false
    fi

    if ! command -v python3 &>/dev/null; then
        error "python3 not found. Needed for JSON parsing."
        ok=false
    fi

    $ok
}