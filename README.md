# Workshops — a Herdr app mod

Find the [Canonical Workshop](https://ubuntu.com/workshop) LXD containers on
this computer and on your herdr machines, and use each one as a herdr machine
of its own: its own spaces, terminals and agents, reached over SSH (directly
when it runs here, with ProxyJump through its host otherwise).

```
This computer ──ssh──▶ host "minis" ──lxd──▶ container "notes.dev"
     │                (workshop, lxc)         (sshd, hc)
     └──── herdr machine "ws-minis-notes-dev" (ProxyJump via minis) ────┘
```

The Workshops dialog (palette → **Workshops**, or `ctrl-alt-w`) lists every
workshop per host, **This computer** first. **Connect** authorizes your SSH key in the container and
registers it; **Open** starts a space in its `/project`, named after the
repo; **Disconnect** forgets the machine and leaves the container alone.

![The Workshops dialog: two workshops connected, the others ready to connect](workshops/preview.png)

Step by step, with screenshots: [How to use Workshops](docs/how-to-use.md).

## Install

Prerequisites: the Herdr app and `hc` ([herdr.dev](https://herdr.dev)), and
Canonical Workshop (`sudo snap install --classic workshop`) with LXD on this
computer, on remote hosts, or both. Remote hosts must be added to herdr
(`hc machine add user@host --name <name>`); this computer is always scanned.

**Ask Herdr's agent** (the way herdr.dev mods are added):

> Add the mod from `~/repo/personal/herdr-workshop/workshops`

It reads [`workshops/RECIPE.md`](workshops/RECIPE.md), copies
`mods/workshops` into `~/.config/herdr-app/mods/`, merges the key, checks
and opens it.

**Or run the script:**

```bash
./install.sh               # copy into the app, merge the key, check, open
./install.sh --dev         # symlink instead: edits here apply live
./install.sh --uninstall   # remove the mod and its key
```

Start the Herdr app once before installing, so `keys.json` exists: the
script never creates it (that would drop the default shortcuts).

### From scratch

1. Install the Herdr app and `hc`; start the app once.
2. Re-add your hosts: `hc machine add user@host --name <name>`, each one.
3. Install the mod (above).
4. Open Workshops and press **Connect** on each workshop you want back. The
   `ws-*` machines are recreated with the same names.

## Machine names

`ws-<host>-<project-folder>-<workshop>`, the folder being the project path's
last part, sanitized. hc limits names to 32 characters, so long folders are
shortened (never host or workshop).

| Host | Project | Workshop | Machine |
|---|---|---|---|
| `myserver` | `~/repo/x/notes` | `dev` | `ws-myserver-notes-dev` |
| `myserver` | `~/repo/x/notes` | `ai-lab` | `ws-myserver-notes-ai-lab` |
| `buildbox` | `~/work/api` | `backend` | `ws-buildbox-api-backend` |
| this computer | `~/repo/c/dpu-docs` | `dev` | `ws-local-dpu-docs-dev` |

## Layout

```
install.sh                      the installer
docs/how-to-use.md              connect, open, disconnect, with screenshots
workshops/                      the mod package (herdr.dev layout)
  RECIPE.md                     the brief to build or add it
  preview.png                   the mod's picture
  keys.json                     its key, per OS
  mods/workshops/
    mod.json  main.js           the dialog
    workshops.js                naming and matching rules (pure, tested)
    icons/                      its glyphs
    bin/, SKILL.md              a shell tool for development and troubleshooting
  test/                         node --test workshops/test
```

## Development

```bash
./install.sh --dev                    # the app follows your edits live
node --test workshops/test            # naming rules (mod and bin/ must agree)
herdr-app check ~/.config/herdr-app/mods/workshops
bash -n workshops/mods/workshops/bin/ws workshops/mods/workshops/bin/lib/*.sh
```

The mod folder also carries `bin/ws`, a bash tool that performs similar
operations from a shell (discover, connect, status, disconnect), for
development and troubleshooting. The dialog doesn't use it; `bin/ws help`
lists its commands.

## Troubleshooting

- **"workshop CLI not found"** on a host: `sudo snap install --classic workshop` there.
- **A host's rows are dimmed:** it isn't connected or its read failed; the
  note next to its name says which.
- **Connect: "no SSH public key here":** `ssh-keygen`, then Connect again.
- **Container rebuilt, ssh refuses its host key:** remove its line from
  `~/.ssh/known_hosts`, Disconnect, Connect.
- **"stopped":** `workshop start <name>` on the host, then Discover.

## License

MIT — see [LICENSE](LICENSE).
