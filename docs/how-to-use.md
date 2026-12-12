# How to use Workshops

Workshops turns each [Canonical Workshop](https://ubuntu.com/workshop)
container into a herdr machine: connect it, open a space in its `/project`,
and disconnect it when you are done. The container itself is never stopped
or changed beyond your SSH key.

Install the mod first ([README](../README.md#install)).

## 1. Open the dialog

Press `ctrl-alt-w` (`cmd-alt-w` on macOS, `alt-shift-w` on Windows), or open
the command palette and run **Workshops**.

![The Workshops dialog: This computer and remote1, each with its workshops](images/01-dialog.png)

The dialog shows the last scan at once and then rescans every host.
**This computer** comes first, then each herdr machine (`remote1` here). A row
is `<project-folder>.<workshop>`, with its status and IP:

- **green dot, Open / Disconnect:** already connected;
- **amber dot, Connect:** running, not connected yet;
- **grey dot, no button:** stopped; start it with Workshop first.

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
`ws-local-project-a-test` here.

## 3. Open a space

Press **Open**. The mod reads the repo name from the container (the `origin`
remote, else the folder name), starts a space named after it on the
workshop machine with its terminal in `/project`, and closes the dialog.

![A space on ws-local-project-a-test: the terminal runs as workshop@test in /project](images/03-open.png)

The terminal runs inside the container (`workshop@test:/project`), and agents
you start there run in the container too. `project-a` has no git remote, so
its space is named `project`, after the folder.

## 4. Disconnect

Open the dialog again and press **Disconnect** on the workshop. herdr forgets
the machine (`hc machine rm`) and the row goes back to **Connect**.

![project-a.test back to Connect after Disconnect; the container is still Ready](images/04-disconnected.png)

The container keeps running (`Ready` in `workshop list`). Press **Connect**
again at any time to get the same machine name back.

## When something goes wrong

- **A row shows Dismiss and a red message:** the action failed; the message
  is the error from `hc` or `lxc`. Press **Dismiss** to clear it.
- **A host's rows are dimmed:** it isn't connected, or reading it failed. The
  note next to its name says which.
- **Connect fails after a container was rebuilt:** it has a new SSH host key.
  Remove its stale line from `~/.ssh/known_hosts`, then Disconnect and
  Connect again.

More in the [README's troubleshooting](../README.md#troubleshooting).
