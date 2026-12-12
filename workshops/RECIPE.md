# Workshops

A dialog that finds the [Canonical Workshop](https://ubuntu.com/workshop) LXD
containers on this computer and on your herdr machines and turns each one into
a herdr machine of its own, with one click: **Connect** authorizes your SSH key
in the container and registers it (directly when it runs here, with ProxyJump
through its host otherwise), **Open** starts a space in
its `/project` named after its git repo, **Disconnect** forgets the machine
and leaves the container running.

![Workshops](preview.png)

## Before you add it

The mod **runs programs**; it reaches no URL.

- On this computer and every connected herdr machine that is not itself a
  workshop machine: `workshop list --global` and `lxc list --all-projects
  --format json` (through `exec(…, { on })`, `on: null` for this computer).
- On this computer: `sh -c "cat ~/.ssh/*.pub; ssh-add -L"`, reading your
  **public** SSH keys (never private ones).
- `hc machine ls | add | rm --json`. `hc machine add --install` copies `hc`
  into the container when it is missing.
- **It changes containers:** Connect runs `lxc exec <container> -- bash -c …`
  as root on its host (this computer for local ones) to append your public keys to
  `~workshop/.ssh/authorized_keys` (idempotent). Open runs `git remote get-url
  origin` in `/project` the same way. Nothing else in a container changes.

It assumes the hosts already run Canonical Workshop (`sudo snap install
--classic workshop`) and LXD, and that the workshop images run `sshd` with a
`workshop` user, as the stock images do.

The mod has no place in a layout (`"place": "none"`): it opens over the
window and goes with `Esc`. Its `keys.json` binds `ctrl-alt-w` on Linux,
`cmd-alt-w` on macOS and `alt-shift-w` on Windows; it is also in the command
palette as **Workshops**. An agent adding it opens it once afterwards with
`herdr-app do mod.open --name workshops`.

The folder also carries `bin/`, a shell tool for development and
troubleshooting. The dialog never calls it; nothing installs it anywhere.

## What you see

A dialog overlay 540px wide, at most 540px tall, `popover` background, 18px
padding, `foreground` text. Top to bottom:

- **Header row:** "Workshops", 15px semibold, filling the row; a **Discover**
  button (28px tall, radius 7, 12px medium, `solid` / `solid_foreground`;
  reads "Scanning…" while a scan runs); "Esc", 11px `dim`, hover `hover`
  background, closes the dialog.
- **Description,** 12.8px on 19px lines, `muted`: what Connect and Open do.
- **"Your machines",** 11.5px medium `dim` (or "No machines yet — hc machine
  add user@host").
- **The hosts,** a list at most 340px tall that scrolls: **This computer**
  first (only when it has the `workshop` CLI), then each herdr machine. Per host:
  - A header: a 14px icon, `monitor` for This computer and `server` for a
    machine (`muted`; a `working` spinner turning every 900 ms while that
    host is read), "This computer" or the machine name 12.5px medium, a
    note filling the row (11.5px, truncated, full text on hover): "scanning…"
    in `dim`, or the host's error in `blocked`; at the right the number of
    workshops, 11px `dim`.
  - One 38px row per workshop (10px side padding, 10px gaps, radius 8,
    `hover` background on hover): a 7px dot (`ansi2` connected, `working`
    running with an IP, `dim` stopped); the label `<project-folder>.<workshop>`
    13px (the bare name without a project); the status from `workshop list`
    11.5px `muted`; the IP 12px `dim`, truncated; then at the right:
    - connected: **Open** (primary) and **Disconnect** (secondary: 1px
      `input` border, `raised` background, `hover` on hover), 26px tall;
    - running, not connected: **Connect** (primary);
    - stopped: nothing (the status says so);
    - while working: a 12px spinner and the stage, 12px `muted`
      ("Authorizing key", "Connecting", "Disconnecting", "Opening");
    - after a failure: **Dismiss**, and the error under the row, 11.5px
      `blocked`, indented 35px.
  - Empty host: "No workshops — run workshop init and workshop launch on
    <host>", or "Not scanned yet — press Discover.", 12.5px `dim`.
- **Footer,** 11px `dim`: "Disconnect never touches the container."

## How it behaves

- **Opening** shows the last scan at once (from `localStorage`
  `workshops.cache`), then rescans every host.
- **Discover** reads all hosts **at once**; each host's rows update as soon
  as it answers, so a slow host holds no other back. Hosts are this computer
  (hc never lists it) and the machines of `hc machine ls --json` that are not
  temporary and whose name does not start with `ws-` (nor is `local`).
- **This computer** is read with `exec(…, { on: null })`. Without the
  `workshop` CLI it is left out silently, no error, and the cache remembers
  that. Its host part in machine names is `local`.
- **A host that is not connected** is not asked: its note shows its state
  ("not connected", …). **A host whose read fails** shows why. Either way its
  last workshops stay, at 55% opacity and without Connect, until a read
  works. Removed hosts are forgotten.
- **Machine names** are `ws-<host>-<project-folder>-<workshop>`: the folder
  is the project path's last part, lowercased, every character outside
  `a-z0-9_-` turned into `-`, leading and trailing dashes cut. hc limits
  names to 32 characters: past that the folder is shortened, never the host
  or the workshop; with no room left it goes (`ws-<host>-<workshop>`).
  Without a project path: `ws-<host>-<workshop>`.
- **Connect:** finds this computer's public keys; none → "no SSH public key
  here … run ssh-keygen first". Authorizes them in the container, then `hc
  machine add --name <name> --via "ssh -o ProxyJump=<host target> -o
  StrictHostKeyChecking=accept-new workshop@<ip>" --install --json`; for a
  workshop on this computer the `--via` has no ProxyJump (the LXD bridge is
  reachable here): `ssh -o StrictHostKeyChecking=accept-new workshop@<ip>`. On
  success the row turns connected.
- **Open:** asks the container for its repo name (origin remote's basename
  without `.git`, else `/project`'s basename, else the workshop name), runs
  `space.new {machine, folder: "/project", name}` and closes the dialog.
- **Disconnect:** `hc machine rm <name> --json`.
- One action per row at a time; errors come from hc's JSON `error.message`,
  else the last two lines of output.

## Built from

- One mod, `mods/workshops/`:
  - `mod.json`: `"place": "none"`, `"overlay": { "kind": "dialog", "width":
    540 }`, and a `palette` entry running `mod.open {name: "workshops"}`.
  - `main.js`: the view (state, scan, actions, render). Imports `hc`,
    `exec`, `theme`, `props`, `closeOverlay`, `run`, `checking` from
    `"herdr"`; `View`, `div`, `svg` from `"gpui-kit"`; `v_flex`, `h_flex`
    from `"gpui-base"`. Returns in `init` when `checking()`.
  - `workshops.js`: pure functions with no imports — `parseWorkshopTable`,
    `isWorkshopProject`, `matchContainer`, `joinWorkshops`, `ipv4`,
    `wsMachineName`, `wsLabel`, `wsKey`, `viaCommand`, `publicKeys`,
    `lastLines`; and `LOCAL_HOST` (`"local"`).
  - `icons/monitor.svg`, `icons/server.svg`, `icons/spinner.svg`: one-color
    glyphs, tinted.
  - `bin/`, `SKILL.md`: a shell tool for development and troubleshooting,
    never loaded by the app; `bin/lib/lib.sh` repeats the naming rules.
- `keys.json`: per-OS sections (`linux`, `macos`, `windows`) with one
  `global` binding each; merge only this OS's.
- `test/` (not installed): `node --test test/` checks `workshops.js` and,
  through bash, that `lib.sh` gives the same machine names and labels.

## Watch out

- `workshop list --global` prints a table, not JSON: columns are split on
  two or more spaces; the header row starts with `PROJECT`.
- Containers are named `<workshop>-<hash>` in per-user LXD projects
  (`workshop.<user>`); several projects often have a workshop with the same
  name (`dev`), and other LXD projects can hold unrelated containers named
  `dev`. Look only in projects named `workshop` or `workshop.*` (not
  `workshop-snapshots.*`, not `default`). Match the container whose
  `expanded_devices["workshop.project"].source` ends in the project's folder,
  else one with no such device; **never one mounting another folder**: a
  stopped workshop would borrow another's IP, and Connect would register the
  wrong container.
- hc doesn't list this computer, so it is added by hand as a host; a remote
  machine named `local` would clash with its machine names and is skipped.
- The IP is the first `inet` address with `scope: "global"` in
  `state.network`; a stopped container has `state: null`.
- Keys go to `lxc exec` as arguments after the script (`bash -c <script>
  authorize-keys <key>…`), never interpolated into the script.
- `StrictHostKeyChecking=accept-new`: a rebuilt container has a new host key
  and ssh refuses it. Remove the stale `known_hosts` line, Disconnect and
  Connect again.
- Never keep a `cx`: the scan's tasks use the `cx` their own `spawn` got.
- Saving any file in the mod folder reloads the dialog, `bin/*.sh` included.
- Herdr writes `gpui-kit.d.ts` and `jsconfig.json` into the folder; they are
  not part of the mod.
- Physical hosts are not the mod's: after a fresh install they have to be
  added again with `hc machine add user@host --name <name>`.
- Editing `keys.json` at all keeps the whole file as the person's, so later
  Herdr releases no longer add their new default shortcuts to it.

## Done when

- `herdr-app check ~/.config/herdr-app/mods/workshops` passes.
- With Workshop installed on this computer, This computer heads the list
  with its workshops, and Connect registers one as `ws-local-<folder>-<name>`
  with a `--via` without ProxyJump. Without it, no This computer section.
- A stopped workshop shows no IP and no Connect, even when another
  project's same-named workshop or a non-Workshop container of that name runs.
- `ctrl-alt-w` (Linux) and palette → Workshops open the dialog; `Esc`
  closes it.
- With a connected host running workshops, Discover lists each with its
  status and IP, and two `dev` workshops of different projects show as
  `<folder>.dev` with different IPs.
- Connect on a running workshop ends with it in `hc machine ls` as
  `ws-<host>-<folder>-<name>` and the row showing Open and Disconnect.
- Open creates a space on that machine whose terminal starts in `/project`,
  named after the repo, and closes the dialog.
- Disconnect removes the machine; the container is still running on the host.
- A host taken offline keeps its rows dimmed with its state as the note.
- `node --test test/` passes.
