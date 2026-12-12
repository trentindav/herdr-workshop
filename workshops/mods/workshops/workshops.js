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
