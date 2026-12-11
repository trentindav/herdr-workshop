# Workshop Machines — hc plugin

Discover [Canonical Workshop](https://ubuntu.com/workshop) LXD containers running on your
`hc` (herdr-core) physical machines and register them as **hc machines** via ProxyJump SSH.

Each workshop container becomes a machine in `hc machine ls` — with persistent terminals, agents,
and cross-machine orchestration.

## How it works

```
Your machine          herdr machine "server-1"        Workshop container "dev"
┌──────────┐          ┌──────────────────────┐        ┌────────────────────┐
│          │  SSH     │                      │  LXD   │                    │
│  herdr   │────────▶ │  workshop CLI         │────────▶  hc (herdr-core)  │
│  app     │  proxy   │  lxc                  │  nat   │  SSH server        │
│          │  jump    │                      │        │  (dev environment) │
└──────────┘          └──────────────────────┘        └────────────────────┘
     │                        │                               │
     └────────────────────────┴───────────────────────────────┘
               herdr machine "ws-server-1-dev" (via ProxyJump)
               Appears in your sidebar as a connected machine!
```

The tool:

1. **Discovers** your existing `hc` physical machines (`hc machine ls`)
2. **SSHes into each** and runs `workshop list --global` to find workshop containers
3. **Detects each container's IP** via `lxc list`
4. **Registers each workshop** as a new `hc` machine using `hc machine add --via 'ssh -o ProxyJump=...'`

## Prerequisites

- **hc** (herdr-core) — from [herdr.dev](https://herdr.dev)
- **SSH access** to your physical machines (keys configured in `~/.ssh/`)
- **Canonical Workshop** on each physical machine — `sudo snap install --classic workshop`
- **LXD** on each physical machine — `sudo snap install lxd`
- **SSH server + herdr-core** inside each workshop container (use `setup-ssh` action)

## Quick start

```bash
cd /path/to/herdr-workshop
./canonical-workshop-spaces/ws
```

### Discover workshops on your machines

```bash
./canonical-workshop-spaces/ws discover
```

This scans all registered herdr machines for Canonical Workshop containers.

### Connect them as hc machines

```bash
./canonical-workshop-spaces/ws connect-all
```

Each workshop gets a machine name like `ws-server-1-notes-dev`
(`ws-<host>-<project-folder>-<workshop>`, folder = sanitized basename of the
workshop's project path).

### Check status

```bash
./canonical-workshop-spaces/ws status
```

### Use the workshop machines

```bash
# List all machines (including workshops)
hc machine ls

# Run a command in a workshop machine
hc run --on ws-server-1-dev -- ls -la /workshop

# Attach to a workshop terminal
hc attach ws-server-1-dev
```

## Commands

| Command | Description |
|---|---|
| `ws`               | Interactive menu (default) |
| `ws discover`      | Scan all herdr machines for workshop containers |
| `ws list` (ls)     | List discovered workshops grouped by host machine |
| `ws connect-all`   | Register all unconnected workshops as herdr machines |
| `ws connect`       | Interactively select workshops to connect |
| `ws status`        | Show workshop machine connection status |
| `ws setup-ssh`     | Install SSH server and hc inside a workshop container |
| `ws open`          | Open a workshop's `/project` as a new Herdr space (named after its repo; no Herdr code modified — uses `herdr-app do space.new`) |
| `ws disconnect`    | Remove a single workshop machine (interactive, or `ws disconnect <name>`) |
| `ws disconnect-all` (rm) | Remove all workshop machines from herdr |

## Running inside hc

```bash
# Run the interactive menu
./canonical-workshop-spaces/ws

# Non-interactive commands for agents
./canonical-workshop-spaces/ws discover
./canonical-workshop-spaces/ws connect-all

# Or via hc exec (inside a hc terminal)
hc exec -- ./canonical-workshop-spaces/ws discover
```

## Setup SSH on a workshop

Workshop LXD containers usually don't have SSH servers or `hc` installed.
Run the `setup-ssh` action to bootstrap them:

```bash
./canonical-workshop-spaces/ws setup-ssh
```

This will:
1. SSH into the physical host machine
2. Install `openssh-server` inside the container
3. Copy your SSH public key into the container
4. Install herdr-core (`hc`) inside the container

## Multiple machines, multiple workshops

Each `hc` physical machine can host many workshop containers.
The tool creates unique machine names `ws-<host>-<project-folder>-<workshop>`
(folder: sanitized basename of the workshop's project path):

- `ws-myserver-notes-dev` — workshop "dev" of project `~/repo/x/notes` on machine "myserver"
- `ws-myserver-notes-ai-lab` — workshop "ai-lab" of the same project on machine "myserver"
- `ws-buildbox-api-backend` — workshop "backend" of project `api` on machine "buildbox"

All appear side by side in `hc machine ls`.

## Project Structure

```
canonical-workshop-spaces/
├── ws                        # Main CLI wrapper (the entry point)
├── SKILL.md                  # Agent skill file
├── README.md                 # This file
├── herdr-plugin.toml         # Plugin manifest (unused with hc — kept for reference)
└── scripts/
    ├── lib.sh                # Shared library (hc helpers, SSH, discovery)
    ├── discover.sh           # Scan hc physical machines for workshops
    ├── list-workshops.sh     # List discovered workshops
    ├── connect-all.sh        # Register workshops as hc machines
    ├── disconnect.sh         # Remove a single workshop machine from hc
    ├── disconnect-all.sh     # Remove workshop machines from hc
    ├── status.sh             # Check workshop machine connection status
    ├── setup-ssh.sh          # Bootstrap SSH/hc in a workshop container
    ├── open.sh               # Open a workshop's /project as a Herdr space
    └── dashboard.sh          # Interactive dashboard
```

## Configuration

No config file. The scripts take their knobs from environment variables:

| Variable | Default | What it decides |
|---|---|---|
| `WS_SSH_USER` | `workshop` | SSH user inside workshop containers (`--via` command, key authorization) |
| `HC_BIN` | `hc` | herdr-core binary to call |
| `XDG_STATE_HOME` | `~/.local/state` | Where the discovery cache lives (`workshop-machines/workshops.json`) |

## Development

All scripts are pure Bash — no build step needed.

```bash
bash -n ws
bash -n scripts/*.sh
```

## License

GPL-3.0