// Pure logic of the Workshops mod: no imports, so `node --test` runs it as is.
// bin/lib/lib.sh (the development tool) repeats the naming rules;
// test/fixtures pin both to the same answers.

// hc refuses machine names longer than this.
export const MAX_MACHINE_NAME = 32;

// First global IPv4 of a container (an `lxc list --format json` record).
export const ipv4 = (c) => {
  for (const net of Object.values(c?.state?.network ?? {}))
    for (const a of net.addresses ?? [])
      if (a.family === "inet" && a.scope === "global") return a.address;
  return null;
};

// `workshop list --global` is a column table: PROJECT  WORKSHOP  STATUS  NOTES.
export const parseWorkshopTable = (out) => {
  const rows = [];
  for (const line of (out ?? "").split("\n")) {
    const parts = line.trim().split(/\s{2,}/);
    if (parts.length < 3 || parts[0] === "PROJECT") continue;
    rows.push({ project: parts[0], name: parts[1], status: parts[2] });
  }
  return rows;
};

const basename = (path) => String(path ?? "").replace(/\/+$/, "").split("/").pop() ?? "";

// Sanitized folder name from a workshop's project path
// ("~/repo/x/My.Repo" -> "my-repo"); "" when absent.
export const folderName = (project) =>
  basename(project).toLowerCase().replace(/[^a-z0-9_-]/g, "-").replace(/^-+|-+$/g, "");

// Display label: "<project-folder>.<workshop>", so same-named workshops ("dev"
// of several projects) stay apart in lists; the bare name without a project.
export const wsLabel = (ws) => {
  const base = basename(ws.project);
  return base ? `${base}.${ws.name}` : ws.name;
};

// Per-row key (element ids, action state): host + project + name.
export const wsKey = (host, ws) => `${host}/${ws.project ?? ""}/${ws.name}`;

// herdr machine name of a workshop: ws-<host>-<folder>-<workshop>. Past the
// 32-char limit the folder is cut, never host or workshop; with no room left
// it goes: ws-<host>-<workshop>.
export const wsMachineName = (host, ws) => {
  const folder = folderName(ws.project);
  if (!folder) return `ws-${host}-${ws.name}`;
  const name = `ws-${host}-${folder}-${ws.name}`;
  if (name.length <= MAX_MACHINE_NAME) return name;
  const budget = MAX_MACHINE_NAME - 5 - host.length - ws.name.length;
  return budget > 0 ? `ws-${host}-${folder.slice(0, budget)}-${ws.name}` : `ws-${host}-${ws.name}`;
};

// Machines this mod made, by name: they are not hosts to scan.
export const isWorkshopMachine = (name) => String(name ?? "").startsWith("ws-");

// This computer, as a host: hc never lists it, so it gets this name in
// machine names (ws-local-<folder>-<workshop>) and shows as "This computer".
export const LOCAL_HOST = "local";

// The --via command for `hc machine add`: through the host with ProxyJump,
// or straight to the container's IP when it runs on this computer (the LXD
// bridge is reachable here). target: the host's ssh target, null for local.
export const viaCommand = (target, user, ip) =>
  ["ssh", ...(target ? ["-o", `ProxyJump=${target}`] : []),
    "-o", "StrictHostKeyChecking=accept-new", `${user}@${ip}`].join(" ");

// LXD projects holding workshop containers: "workshop.<user>" (snapshots
// live in "workshop-snapshots.<user>"; other projects aren't Workshop's).
export const isWorkshopProject = (project) => /^workshop(\.|$)/.test(project ?? "");

// The container backing a workshop: named "<workshop>-<hash>" in a workshop
// project. Several workshops may share a name ("dev" of each project), so
// the one whose workshop.project device mounts the workshop's project folder
// wins, and one mounting a different folder never stands in: a stopped
// workshop must not borrow another one's IP.
export const matchContainer = (containers, r) => {
  const base = basename(r.project);
  const srcBase = (c) => basename((c.expanded_devices ?? c.devices ?? {})["workshop.project"]?.source);
  const candidates = (containers ?? []).filter((c) =>
    isWorkshopProject(c.project) && (c.name === r.name || c.name.startsWith(r.name + "-")));
  if (!base) return candidates[0] ?? null;
  return candidates.find((c) => srcBase(c) === base)
    ?? candidates.find((c) => !srcBase(c))
    ?? null;
};

// One host's workshops: the table joined with its containers.
export const joinWorkshops = (tableOut, containers) =>
  parseWorkshopTable(tableOut).map((r) => {
    const c = matchContainer(containers, r);
    return { ...r, container: c?.name ?? null, lxd_project: c?.project ?? null, ip: ipv4(c) };
  });

// Public keys worth authorizing, from `cat ~/.ssh/*.pub; ssh-add -L` output.
export const publicKeys = (out) =>
  [...new Set((out ?? "").split("\n").map((l) => l.trim()).filter((l) => /^(ssh-|ecdsa-|sk-)/.test(l)))];

// The last lines of a failed command, for an error message.
export const lastLines = (text, n = 2) => String(text ?? "").trim().split("\n").slice(-n).join(" ");

// "~" and "~/x" as the host's shell would read them; other paths unchanged.
export const expandHome = (path, home) => {
  const p = String(path ?? "").trim();
  if (p === "~") return home;
  return p.startsWith("~/") ? `${String(home).replace(/\/+$/, "")}/${p.slice(2)}` : p;
};

// Whether a `workshop list` project ("~/x" or "/home/u/x") is the folder `abs`
// on a host whose home is `home`.
export const sameProject = (project, abs, home) => {
  const norm = (p) => expandHome(p, home).replace(/\/+$/, "");
  return norm(project) === norm(abs);
};

// Host-side scripts, run as `bash -c <script> <name> <args…>`: arguments, never
// interpolated. Each expands a leading ~ itself (exec passes no shell).
const TILDE = `p=$1; case $p in "~") p=$HOME;; "~/"*) p=$HOME/\${p#"~/"};; esac`;

// remove <project> <workshop>: `workshop remove` from inside the project, or
// with --project when its folder is gone. Deletes the container, keeps the
// definition (.workshop/<name>.yaml).
export const REMOVE_SCRIPT = `${TILDE}
if cd "$p" 2>/dev/null; then exec workshop remove "$2"; fi
exec workshop remove --project "$p" "$2"`;

// The log line a detached launch ends with.
export const EXIT_MARK = "__workshops_exit=";

// launch <path> <workshop>: in that folder, `workshop launch` (Off or not
// there yet) or `workshop start` (Stopped), detached so it outlives exec's
// 10-minute cap, its output in a log. Prints the folder's absolute path,
// $HOME, what it ran ("launch", "start" or "none": already up) and the log.
export const LAUNCH_SCRIPT = `${TILDE}
cd "$p" 2>/dev/null || { echo "no folder $1 here" >&2; exit 2; }
command -v workshop >/dev/null || { echo "workshop CLI not found — sudo snap install --classic workshop" >&2; exit 2; }
st=$(workshop list 2>/dev/null | awk -F '  +' -v n="$2" '$1 != "PROJECT" && $2 == n { sub(/ +$/, "", $3); print $3; exit }')
case $st in
  ""|Off) cmd=launch ;;
  Stopped) cmd=start ;;
  *) cmd=none ;;
esac
dir=\${XDG_STATE_HOME:-$HOME/.local/state}/herdr-workshops
mkdir -p "$dir"
log=$dir/$(printf '%s' "$PWD/$2" | cksum | cut -d' ' -f1).log
if [ "$cmd" = none ]; then
  echo "${EXIT_MARK}0" > "$log"
else
  echo "workshop $cmd $2" > "$log"
  setsid sh -c 'workshop "$1" "$2" >> "$3" 2>&1; echo "${EXIT_MARK}$?" >> "$3"' sh "$cmd" "$2" "$log" \\
    < /dev/null > /dev/null 2>&1 &
fi
printf '%s\\n%s\\n%s\\n%s\\n' "$PWD" "$HOME" "$cmd" "$log"`;

// Where a detached launch is, from its log's last lines: { done, code, stage }.
// stage is the last line printed (progress redraws with \\r: the last part).
export const launchProgress = (tail) => {
  const lines = String(tail ?? "")
    .replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "")
    .split("\n").map((l) => l.split("\r").filter((s) => s.trim()).pop()?.trim() ?? "").filter(Boolean);
  const mark = lines.findIndex((l) => l.startsWith(EXIT_MARK));
  const before = mark >= 0 ? lines.slice(0, mark) : lines;
  return {
    done: mark >= 0,
    code: mark >= 0 ? Number(lines[mark].slice(EXIT_MARK.length)) : null,
    stage: before.pop() ?? "",
  };
};
