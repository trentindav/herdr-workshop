# How to use Workshops

Workshops turns each [Canonical Workshop](https://ubuntu.com/workshop)
container into a herdr machine: connect it, open a space in its `/project`,
and disconnect it when you are done. The container itself is never stopped
or changed beyond your SSH key.

Install the mod first ([README](../README.md#install)).

## 1. Open the dialog

Press `ctrl-alt-w` (or corresponding registered keybinding), or open
the command palette and run **Workshops**.

![The Workshops dialog: This computer and remote1, each with its workshops](images/01-dialog.png)

The dialog shows the last scan at once and then rescans every host.
**This computer** comes first, then each herdr machine (`remote1` here). A row
is `<project-folder>.<workshop>`, with its status and IP when known.

Press **Discover** to scan again, and `Esc` to close.

## 2. Connect

Press **Connect** on a running workshop (`project-a.test` here). The row
shows a spinner with the stage, *Authorizing key* and then *Connecting*,
while the mod:

1. adds your public SSH key to the container's `workshop` user, through
   `lxc exec` on its host;
2. registers it with `hc machine add`, with ProxyJump through its host (or
   directly, for a workshop on this computer), copying `hc` into it if needed.

![project-a.test connected: Open and Disconnect, and ws-local-project-a-test in the sidebar](../workshops/preview.png)

When it is done, the row shows **Open** and **Disconnect**, and the sidebar
lists the new machine, named `ws-<host>-<project-folder>-<workshop>`:
`ws-local-project-a-test` here for example.

## 3. Open a space

Press **Open**. The mod reads the repo name from the container (the `origin`
remote, else the folder name), starts a space named after it on the
workshop machine with its terminal in `/project`, and closes the dialog.

The terminal runs inside the container, and agents you start there are confined
in the container too. `project-a` has no git remote, so its space is named
`project`, after the folder.

## 4. Disconnect

Open the dialog again and press **Disconnect** on the workshop. herdr forgets
the machine (`hc machine rm`) and the row goes back to **Connect**.

![project-a.test back to Connect after Disconnect; the container is still Ready](images/03-disconnected.png)

The container keeps running (`Ready` in `workshop list`). Press **Connect**
again at any time to get the same machine name back.

## 5. Remove a workshop

**Remove**, at the end of each row, deletes the workshop itself, not just
herdr's machine. It asks first: press **Remove** again to confirm, or
**Cancel** (or `Esc`). The mod then disconnects it if needed and runs
`workshop remove` on its host. The container is deleted; the definition in
the project's `.workshop/` folder stays, so it can be launched again.

## 6. Launch a workshop

Press **Launch…** next to a host's name, give a folder on that host (one with
a `.workshop/` definition, `~` allowed) and the workshop's name, and press
**Launch** (or Enter). The mod runs `workshop launch` in that folder, or
`workshop start` if the workshop exists but is stopped, and shows its
progress under the host. A first launch can take minutes while the base
image and SDKs download. When it is up, the mod finds it, waits for its IP
and connects it: the row ends with **Open**. The form remembers the last
folder and name used on each host.

## When something goes wrong

- **A row shows Dismiss and a red message:** the action failed; the message
  is the error from `hc`, `lxc` or `workshop`. Press **Dismiss** to clear it.
- **A launch fails:** the message under the host gives the last line of
  `workshop launch` and the path of its full log on that host.
- **A host's rows are dimmed:** it isn't connected, or reading it failed. The
  note next to its name says which.
- **Connect fails after a container was rebuilt:** it has a new SSH host key.
  Remove its stale line from `~/.ssh/known_hosts`, then Disconnect and
  Connect again.

More in the [README's troubleshooting](../README.md#troubleshooting).
