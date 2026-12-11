# Workshop Machines — Agent Skill

This skill teaches a coding agent how to discover Canonical Workshop LXD containers
on herdr physical machines and register them as herdr machines via ProxyJump SSH.

## Guardrail

If `HC_ENV` or `HERDR_ENV` is not set and the user asks you to discover or manage
workshop machines, warn that you need to be running inside a herdr-managed terminal
first, and suggest:

```
hc run <agent-command>
```

## Overview

Canonical Workshop is a tool by Canonical that creates **LXD-based development
environments** (containers or VMs). Each workshop is defined by a `.workshop/<name>.yaml`
file with a base image and SDKs.

This plugin turns those workshop containers into **herdr machines** — they appear in
your sidebar alongside your physical machines, with their own terminals, agents, and
workspaces.

## Architecture

```
User's herdr app → Physical host (herdr machine) → Workshop LXD container (herdr machine via ProxyJump)
```

Each workshop gets registered as a herdr machine using `hc machine add --via` with an
SSH ProxyJump through the physical host. The machine name follows the pattern
`ws-<host>-<project-folder>-<workshop-name>` (folder: sanitized basename of the
workshop's project path, dropped when unknown → `ws-<host>-<workshop>`).

## Entry points

You have two ways to use this:

1. **`ws` wrapper** — at `./canonical-workshop-spaces/ws`
2. **Plugin actions** — via herdr plugin system

## Workflow

### 1. Discover workshops on physical machines

```bash
./canonical-workshop-spaces/ws discover
```

This SSHes into each registered herdr physical machine and runs `workshop list --global`,
then gets each container's LXD IP address.

### 2. List what was found

```bash
./canonical-workshop-spaces/ws list
```

Shows workshops grouped by physical host, with connection status.

### 3. Connect workshops as herdr machines

```bash
./canonical-workshop-spaces/ws connect-all
```

Each workshop becomes a herdr machine with a name like `ws-myserver-notes-dev`.

### 4. Setup SSH on workshop containers

Workshop containers may not have SSH or herdr-core. Bootstrap them:

```bash
./canonical-workshop-spaces/ws setup-ssh
```

This installs `openssh-server` and `hc` inside the container via `lxc exec`.

### 5. Use the workshop machines

```bash
# List all machines
hc machine ls

# Run a command on a workshop machine
hc run --on ws-myserver-notes-dev -- workshop shell dev -- ls -la

# Run a background agent on the workshop
hc run --bg --on ws-myserver-notes-dev --name builder -- hc exec -- workshop run dev -- build

# Attach to a workshop terminal
hc attach ws-myserver-notes-dev
```

## Common workflows

### "Find my workshops and add them to herdr"

```bash
cd /project
./canonical-workshop-spaces/ws discover
./canonical-workshop-spaces/ws connect-all
# Done — workshops appear in your herdr sidebar
```

### "Setup SSH on a workshop so I can use it as a machine"

```bash
./canonical-workshop-spaces/ws setup-ssh
# Select the workshop from the list
# This installs SSH + hc inside the container
./canonical-workshop-spaces/ws connect-all
```

### "Check which workshops are connected"

```bash
./canonical-workshop-spaces/ws status
```

### "I added a new physical machine — scan it for workshops"

```bash
# First add the physical machine to herdr
hc machine add user@new-server --name new-server

# Then discover workshops on all machines
./canonical-workshop-spaces/ws discover

# Connect any new ones found
./canonical-workshop-spaces/ws connect-all
```

### "Open a workshop's project as a Herdr space"

```bash
./canonical-workshop-spaces/ws open          # interactive picker
./canonical-workshop-spaces/ws open dev      # by workshop name
```

Creates a space on the workshop's `ws-<host>-<name>` machine whose terminal
starts in `/project` (the base directory mounted from the physical host),
named after the project's git repo (its origin remote, e.g. `notes`), else the
folder name. Uses the documented `herdr-app do space.new` command — no Herdr
code is modified. The sidebar `+` still makes a plain space in the machine's
home; `ws open` is the repo-aware alternative.

### "Remove all workshop machines from herdr"

```bash
./canonical-workshop-spaces/ws disconnect-all
# The LXD containers keep running on their physical hosts.
# Re-discover and re-connect anytime.
```

### "Remove a single workshop machine from herdr"

```bash
./canonical-workshop-spaces/ws disconnect          # interactive picker
./canonical-workshop-spaces/ws disconnect dev      # by workshop name
./canonical-workshop-spaces/ws disconnect ws-myserver-notes-dev   # by machine name
```

## Machine naming

Workshop containers get unique herdr machine names,
`ws-<host>-<project-folder>-<workshop>` (folder: sanitized basename of the
workshop's project path):

| Physical machine | Project path | Workshop | herdr machine name |
|---|---|---|---|
| `myserver` | `~/repo/x/notes` | `dev` | `ws-myserver-notes-dev` |
| `myserver` | `~/repo/x/notes` | `ai-lab` | `ws-myserver-notes-ai-lab` |
| `buildbox` | `~/work/api` | `backend` | `ws-buildbox-api-backend` |

All appear in `hc machine ls` and in the herdr sidebar.

## Troubleshooting

- **"No workshop data found"**: Run `discover` first.
- **"SSH connection failed"**: Check that the physical machine is reachable and has your SSH key.
- **"Workshop CLI not found"**: On the physical machine: `sudo snap install --classic workshop`
- **"Cannot connect workshop"**: The container needs SSH + hc. Run `setup-ssh` to bootstrap.
- **"Container has no IP"**: The workshop may be stopped. Run `workshop start <name>` on the host.
- **Host key warnings**: The workshop container's host key changes on rebuild. Use `ssh -o StrictHostKeyChecking=accept-new` or configure known hosts.
- **Workshop machine recreated**: Remove old machine (`hc machine rm ws-...`) and re-register after rebuild.