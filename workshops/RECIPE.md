# Workshops

A dialog that finds the [Canonical Workshop](https://ubuntu.com/workshop) LXD
containers on this computer and on your herdr machines and turns each one into
a herdr machine of its own, with one click: **Connect** authorizes your SSH key
in the container and registers it (directly when it runs here, with ProxyJump
through its host otherwise), **Open** starts a space in
its `/project` named after its git repo, **Disconnect** forgets the machine
and leaves the container running, **Remove** deletes the workshop's container
(`workshop remove`, after a confirmation), and **Launch…** launches a workshop
from a folder on a host and connects it.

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
- **It creates and deletes workshops, when asked:** Launch… runs `workshop
  launch <name>` (or `workshop start <name>` when it is Stopped) in the folder
  given, on that host, detached, writing its output to
  `~/.local/state/herdr-workshops/<cksum>.log` there. Remove runs `workshop
  remove <name>` from the project's folder (`--project <path>` when the folder
  is gone), only after a second, explicit click.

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

A dialog overlay 700px wide and 75% of the window tall, filled by the view,
`popover` background, 18px padding, `foreground` text. Top to bottom:

- **Header row:** "Workshops", 15px semibold, filling the row; a **Discover**
  button (28px tall, radius 7, 12px medium, `solid` / `solid_foreground`;
  reads "Scanning…" while a scan runs); "Esc", 11px `dim`, hover `hover`
  background, closes the dialog.
- **Description,** 12.8px on 19px lines, `muted`: what Connect and Open do.
- **"Your machines",** 11.5px medium `dim` (or "No machines yet — hc machine
  add user@host").
- **The hosts,** a list taking the height left over that scrolls: **This computer**
  first (only when it has the `workshop` CLI), then each herdr machine. Per host:
  - A header: a 14px icon, `monitor` for This computer and `server` for a
    machine (`muted`; a `working` spinner turning every 900 ms while that
    host is read), "This computer" or the machine name 12.5px medium, a
    note filling the row (11.5px, truncated, full text on hover): "scanning…"
    in `dim`, or the host's error in `blocked`; at the right the number of
    workshops, 11px `dim`; then **Launch…** (a quiet text button: 12px `dim`,
    `foreground` and `hover` background on hover), hidden while that host
    launches or is offline.
  - **The Launch form,** under the header when Launch… is pressed (`raised`
    background, radius 8, 10px padding): "Folder on <host>" (placeholder
    `~/repo/my-project`) and "Workshop" (placeholder `dev`, 110px), both
    `gpui-base` `Input`s 30px tall, filled with the last values launched on
    that host (`localStorage` `workshops.launch`); a hint, **Cancel** and
    **Launch** (primary). Enter in the folder moves to the name; Enter in
    the name launches; Esc closes the form (not the dialog).
  - **While launching:** a spinner, the workshop name and the stage, the last
    line of its log ("Launching — …"), truncated, full text on hover. **After
    a failure:** the error in `blocked` and **Dismiss**.
  - One 38px row per workshop (10px side padding, 10px gaps, radius 8,
    `hover` background on hover): a 7px dot (`ansi2` connected, `working`
    running with an IP, `dim` stopped); the label `<project-folder>.<workshop>`
    13px (the bare name without a project); the status from `workshop list`
    11.5px `muted`; the IP 12px `dim`, truncated; then at the right:
    - connected: **Open** (primary) and **Disconnect** (secondary: 1px
      `input` border, `raised` background, `hover` on hover), 26px tall,
      then **Remove**;
    - running, not connected: **Connect** (primary), then **Remove**;
    - stopped: **Remove** only (the status says the rest);
    - **Remove** is a quiet text button (12px `dim`, `blocked` on hover),
      never on a dimmed host. Pressing it asks first: **Cancel** and
      **Remove** (secondary, `blocked` border and text) replace the buttons,
      and under the row, in `blocked`: "Remove <label>? Deletes its container
      on <host>; its definition stays." Esc cancels;
    - while working: a 12px spinner and the stage, 12px `muted`
      ("Authorizing key", "Connecting", "Disconnecting", "Removing", "Opening");
    - after a failure: **Dismiss**, and the error under the row, 11.5px
      `blocked`, indented 35px.
  - Empty host: "No workshops — Launch… one from a folder with a
    .workshop/ definition", or "Not scanned yet — press Discover.", 12.5px `dim`.
- **Footer,** 11px `dim`: "Disconnect never touches the container; Remove
  deletes it (its definition stays)."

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
- **Remove:** after the confirmation, `hc machine rm` first when connected,
  then on the host `bash -c <script> remove-workshop <project> <name>`: `cd`
  into the project (its `~` expanded there) and `workshop remove <name>`, or
  `workshop remove --project <path> <name>` when the folder is gone. Then that
  host alone is read again.
- **Launch:** on the host, `bash -c <script> launch-workshop <folder> <name>`:
  `cd` into the folder (`~` expanded; missing → "no folder <folder> here"),
  read its `workshop list`, and run `workshop launch <name>` when the
  workshop is absent or Off, `workshop start <name>` when Stopped, nothing
  otherwise. It runs under `setsid` with output in a log ending with
  `__workshops_exit=<code>`, and the script prints the folder's absolute
  path, `$HOME`, what it ran and the log path. The dialog tails the log every
  2.5 s (the last line is the stage) and gives up following after an hour.
  On success it reads the host again (every 3 s, up to 20 times) until the
  workshop of that name and folder (`~` matched against `$HOME`) has an IP,
  then connects it as Connect does, its row showing the stages; a connect
  error stays on that row.
- One action per row at a time; errors come from hc's JSON `error.message`,
  else the last two lines of output.

## Built from

- One mod, `mods/workshops/`:
  - `mod.json`: `"place": "none"`, `"overlay": { "kind": "dialog", "width":
    700, "height": 0.75 }`, and a `palette` entry running `mod.open {name: "workshops"}`.
  - `main.js`: the view (state, scan, actions, render). Imports `hc`,
    `exec`, `theme`, `props`, `closeOverlay`, `run`, `checking` from
    `"herdr"`; `View`, `div`, `svg` from `"gpui-kit"`; `v_flex`, `h_flex`,
    `InputState`, `Input` from `"gpui-base"`. Returns in `init` when `checking()`.
  - `workshops.js`: pure functions with no imports — `parseWorkshopTable`,
    `isWorkshopProject`, `matchContainer`, `joinWorkshops`, `ipv4`,
    `wsMachineName`, `wsLabel`, `wsKey`, `viaCommand`, `publicKeys`,
    `lastLines`, `expandHome`, `sameProject`, `launchProgress`; `LOCAL_HOST`
    (`"local"`); and the host scripts `REMOVE_SCRIPT`, `LAUNCH_SCRIPT` (with
    `EXIT_MARK`), strings, so the tests run them against a fake `workshop`.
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
- `exec` stops a program after 10 minutes at most, and a first `workshop
  launch` (base image, SDKs) can take longer: hence the detached launch and
  the log, never one long `exec`.
- `workshop list --global` omits workshops that are Off: a removed workshop
  leaves the list, while the folder's own `workshop list` still shows it, Off.
- `InputState`s are made in handlers (never in `render`) and `release()`d when
  the form closes.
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
- Remove asks first; confirmed, the machine (if any) and the container are
  gone, the row leaves the list, and `.workshop/<name>.yaml` is still there.
- Launch… with a folder and a workshop defined there ends with that workshop
  running, listed, and connected as `ws-<host>-<folder>-<name>`; on a Stopped
  one it starts it; a wrong folder or name shows the error under the host.
- A host taken offline keeps its rows dimmed with its state as the note.
- `node --test test/` passes.
