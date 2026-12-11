// Workshops: the Canonical Workshop LXD containers on your herdr machines,
// as a panel. Discover them (workshop list + lxc on each machine), connect
// one as a herdr machine (ProxyJump SSH through its host), open its /project
// (the host-mounted base directory) as a space named after its git repo, and
// disconnect. The ws CLI (canonical-workshop-spaces/ws) does the same from a
// shell; this is its UI. Opened as a dialog (`mod.open workshops`).
//
// Workshop containers live in per-user LXD projects ("workshop.<user>"),
// named "<workshop>-<hash>"; snapshot projects are skipped. SSH user inside
// them: "workshop" (the workshop CLI's own user).

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { hc, exec, theme, props, closeOverlay, run, checking } from "herdr";

const I = (name) => `mods/workspace-chrome/${name}.svg`;
const SSH_USER = "workshop";

// First global IPv4 of a container (lxc list --format json record).
const ipv4 = (c) => {
  for (const net of Object.values(c?.state?.network ?? {}))
    for (const a of net.addresses ?? [])
      if (a.family === "inet" && a.scope === "global") return a.address;
  return null;
};

// `workshop list --global` is a column table: PROJECT  WORKSHOP  STATUS  NOTES.
const parseWorkshopTable = (out) => {
  const rows = [];
  for (const line of (out ?? "").split("\n")) {
    const parts = line.trim().split(/\s{2,}/);
    if (parts.length < 3 || parts[0] === "PROJECT") continue;
    rows.push({ project: parts[0], name: parts[1], status: parts[2] });
  }
  return rows;
};

// Sanitized folder name from a workshop's project path
// ("~/repo/x/My.Repo" -> "my-repo"); "" when absent.
const folderName = (project) => {
  const f = String(project ?? "").split("/").pop() ?? "";
  return f.toLowerCase().replace(/[^a-z0-9_-]/g, "-").replace(/^-+|-+$/g, "");
};

// Display label: "<project-folder>.<workshop>" (folder = basename of the
// project path) so same-named workshops ("dev" of several projects) stay
// distinguishable in lists; bare name when no project.
const wsLabel = (ws) => {
  const base = String(ws.project ?? "").split("/").pop() ?? "";
  return base ? `${base}.${ws.name}` : ws.name;
};

// Per-row key (element ids, action state): host + project + name, since one
// host often has several workshops of the same name ("dev" of each project).
const wsKey = (host, ws) => `${host}/${ws.project ?? ""}/${ws.name}`;

// The container backing a workshop: prefix match on "<name>-<hash>",
// preferring one whose workshop.project device source matches the
// workshop's project path (several workshops may share a name).
const matchContainer = (containers, r) => {
  const base = String(r.project ?? "").replace(/\/+$/, "").split("/").pop() ?? "";
  const srcBase = (c) => String((c.expanded_devices ?? c.devices ?? {})["workshop.project"]?.source ?? "")
    .replace(/\/+$/, "").split("/").pop();
  const candidates = containers.filter((c) =>
    !(c.project ?? "").startsWith("workshop-snapshots")
    && (c.name === r.name || c.name.startsWith(r.name + "-")));
  if (base) {
    const hit = candidates.find((c) => srcBase(c) === base);
    if (hit) return hit;
  }
  return candidates[0] ?? null;
};

export default class Workshops extends View {
  init(_props, cx) {
    this.machines = [];   // `hc machine ls --json` records, temporary ones out
    this.found = {};      // host name -> { workshops: [...] } | { error }
    this.actions = {};   // wsKey -> "busy" | error text
    this.stages = {};    // wsKey -> what a busy action is doing ("Connecting")
    this.discovering = false;
    try {
      const cache = JSON.parse(localStorage.getItem("workshops.cache") ?? "null");
      if (cache?.found) this.found = cache.found;
    } catch {}
    this.handle = cx.focus_handle();
    if (checking()) return;
    cx.spawn(async (cx) => {
      await this.refreshMachines();
      await this.discoverAll(cx);
    });
  }

  async refreshMachines() {
    const r = await hc(["machine", "ls", "--json"]).catch(() => null);
    try {
      this.machines = r?.code === 0
        ? (JSON.parse(r.stdout).machines ?? []).filter((m) => !m.temporary)
        : [];
    } catch { this.machines = []; }
  }

  hosts() { return this.machines.filter((m) => !m.name.startsWith("ws-")); }
  machineByName(name) { return this.machines.find((m) => m.name === name) ?? null; }
  // herdr machine name for a workshop: ws-<host>-<folder>-<workshop>,
  // folder truncated when hc's 32-char machine-name limit demands it.
  wsMachineName(host, ws) {
    const folder = folderName(ws.project);
    if (!folder) return `ws-${host}-${ws.name}`;
    let name = `ws-${host}-${folder}-${ws.name}`;
    if (name.length > 32) {
      const budget = 32 - 5 - host.length - ws.name.length;
      name = budget > 0
        ? `ws-${host}-${folder.slice(0, budget)}-${ws.name}`
        : `ws-${host}-${ws.name}`;
    }
    return name;
  }
  connected(host, ws) { return this.machineByName(this.wsMachineName(host, ws)) != null; }

  // One machine: its workshops (workshop list) joined with their containers (lxc).
  async discoverHost(m) {
    const [wsOut, lxcOut] = await Promise.all([
      exec("workshop", ["list", "--global"], { on: m.name, timeout: 30000 }).catch(() => null),
      exec("lxc", ["list", "--all-projects", "--format", "json"], { on: m.name, timeout: 30000 }).catch(() => null),
    ]);
    if (!wsOut || wsOut.code !== 0)
      return { error: "workshop CLI not found — sudo snap install --classic workshop" };
    let containers = [];
    try { containers = JSON.parse(lxcOut?.stdout ?? "[]"); } catch {}
    const workshops = parseWorkshopTable(wsOut.stdout).map((r) => {
      const c = matchContainer(containers, r);
      return { ...r, container: c?.name ?? null, lxd_project: c?.project ?? null, ip: ipv4(c) };
    });
    return { workshops };
  }

  discoverAll(cx) {
    if (this.discovering) return;
    this.discovering = true;
    cx.notify();
    cx.spawn(async (cx) => {
      try {
        await this.refreshMachines();
        for (const m of this.hosts()) {
          this.found[m.name] = await this.discoverHost(m);
          cx.notify();
        }
        const cache = {};
        for (const [host, f] of Object.entries(this.found))
          if (f?.workshops) cache[host] = f;
        localStorage.setItem("workshops.cache", JSON.stringify({ at: Date.now(), found: cache }));
      } finally {
        this.discovering = false;
        cx.notify();
      }
    });
  }

  // Let this computer ssh in as SSH_USER: its public keys (~/.ssh/*.pub and
  // the agent's) added to authorized_keys, as root via lxc exec on the host.
  // Nothing else in the container changes (Workshop images run sshd already).
  // Keys go in as arguments: no quoting. Idempotent. Returns an error, or null.
  async authorizeKeys(host, ws) {
    if (!ws.container || !ws.lxd_project) return "container not found on " + host + " — press Discover";
    const k = await exec("sh", ["-c", "cat ~/.ssh/*.pub 2>/dev/null; ssh-add -L 2>/dev/null"], { timeout: 10000 })
      .catch(() => null);
    const keys = [...new Set((k?.stdout ?? "").split("\n").map((l) => l.trim())
      .filter((l) => /^(ssh-|ecdsa-|sk-)/.test(l)))];
    if (!keys.length) return "no SSH public key here (~/.ssh/*.pub or ssh-agent) — ssh-keygen first";
    const script = `set -e
u=${SSH_USER}
home=$(getent passwd "$u" | cut -d: -f6)
[ -n "$home" ] || { echo "user $u not found in the container" >&2; exit 1; }
install -d -m 700 -o "$u" -g "$u" "$home/.ssh"
ak="$home/.ssh/authorized_keys"
touch "$ak"
for key in "$@"; do
  grep -qxF "$key" "$ak" || echo "$key" >> "$ak"
done
chmod 600 "$ak"; chown "$u:$u" "$ak"`;
    const r = await exec("lxc", ["exec", ws.container, "--project", ws.lxd_project, "--", "bash", "-c", script, "authorize-keys", ...keys],
      { on: host, timeout: 60000 }).catch((e) => ({ code: 1, stdout: "", stderr: String(e) }));
    if (r.code === 0) return null;
    const why = (r.stderr || r.stdout || "").trim().split("\n").slice(-2).join(" ");
    return "Couldn't authorize your SSH key" + (why ? ": " + why : "");
  }

  // Register the container as a herdr machine: ssh through its host, after
  // authorizing your SSH keys in it; hc is copied there if missing.
  connect(host, ws, cx) {
    const key = wsKey(host, ws);
    if (this.actions[key] || !ws.ip) return;
    const target = this.machineByName(host)?.target ?? host;
    const name = this.wsMachineName(host, ws);
    const via = `ssh -o ProxyJump=${target} -o StrictHostKeyChecking=accept-new ${SSH_USER}@${ws.ip}`;
    this.actions[key] = "busy";
    this.stages[key] = "Authorizing key";
    cx.notify();
    cx.spawn(async (cx) => {
      let error = await this.authorizeKeys(host, ws);
      if (!error) {
        this.stages[key] = "Connecting";
        cx.notify();
        const r = await hc(["machine", "add", "--name", name, "--via", via, "--install", "--json"])
          .catch((e) => ({ code: 1, stdout: "", stderr: String(e) }));
        if (r.code !== 0) {
          try { error = JSON.parse(r.stdout || r.stderr).error?.message ?? null; } catch {}
          error = error ?? (r.stderr || r.stdout || "it didn't work").trim();
        }
      }
      delete this.stages[key];
      if (error) this.actions[key] = error;
      else { delete this.actions[key]; await this.refreshMachines(); }
      cx.notify();
    });
  }

  // Forget the machine (the container keeps running on its host).
  disconnect(host, ws, cx) {
    const key = wsKey(host, ws);
    if (this.actions[key]) return;
    this.actions[key] = "busy";
    cx.notify();
    cx.spawn(async (cx) => {
      const r = await hc(["machine", "rm", this.wsMachineName(host, ws), "--json"]).catch(() => null);
      if (r?.code === 0) { delete this.actions[key]; await this.refreshMachines(); }
      else this.actions[key] = (r?.stderr || "couldn't remove it").trim() || "couldn't remove it";
      cx.notify();
    });
  }

  // A space on the workshop machine, in /project, named after the repo.
  openSpace(host, ws, cx) {
    const key = wsKey(host, ws);
    if (this.actions[key]) return;
    this.actions[key] = "busy";
    cx.notify();
    cx.spawn(async (cx) => {
      let name = ws.name;
      if (ws.container && ws.lxd_project) {
        const r = await exec("lxc", ["exec", ws.container, "--project", ws.lxd_project, "--", "bash", "-c",
          "u=$(git -c safe.directory='*' -C /project remote get-url origin 2>/dev/null); [ -n \"$u\" ] && basename \"$u\" .git || basename /project"],
          { on: host, timeout: 30000 }).catch(() => null);
        const out = (r?.stdout ?? "").trim().split("\n")[0];
        if (out) name = out;
      }
      delete this.actions[key];
      run("space.new", { machine: this.wsMachineName(host, ws), folder: "/project", name });
      closeOverlay(props().overlay);
      cx.notify();
    });
  }

  key(e, cx) {
    if (e.key === "escape") { closeOverlay(props().overlay); cx.stop_propagation(); }
  }

  btn(id, label, primary, onClick) {
    const t = theme();
    return div().id(id).h(26).px(11).flex().items_center().rounded(7)
      .text_size(12).font_medium().cursor_pointer()
      .when(primary, (el) => el.bg(t.solid).text_color(t.solid_foreground).hover((s) => s.opacity(0.88)))
      .when(!primary, (el) => el.border_1().border_color(t.input).bg(t.raised).text_color(t.foreground)
        .hover((s) => s.bg(t.hover)))
      .on_click((_e, cx) => { cx.stop_propagation(); onClick(_e, cx); })
      .child(label);
  }

  wsRow(t, host, ws) {
    const key = wsKey(host, ws);
    const action = this.actions[key];
    const connected = this.connected(host, ws);
    const right = action === "busy"
      ? h_flex().gap(6).items_center().text_size(12).text_color(t.muted)
          .child(svg(I("spinner")).size(12).text_color(t.working).spin(900)).child(this.stages[key] ?? "Working")
      : action
        ? div().max_w(230).truncate().text_size(11.5).text_color(t.blocked).tooltip(action).child(action)
        : connected
          ? h_flex().gap(6).items_center()
              .child(this.btn(`ws-open-${key}`, "Open", true, (_e, cx) => this.openSpace(host, ws, cx)))
              .child(this.btn(`ws-rm-${key}`, "Disconnect", false, (_e, cx) => this.disconnect(host, ws, cx)))
          : ws.ip
            ? this.btn(`ws-add-${key}`, "Connect", true, (_e, cx) => this.connect(host, ws, cx))
            : div().text_size(11.5).text_color(t.dim).child("stopped");
    return v_flex()
      .child(h_flex().id(`ws-row-${key}`).h(38).px(10).gap(10).items_center().rounded(8)
        .hover((s) => s.bg(t.hover))
        .child(div().size(7).rounded(4).flex_none().bg(connected ? t.ansi2 : ws.ip ? t.working : t.dim))
        .child(div().flex_none().text_size(13).child(wsLabel(ws)))
        .child(div().flex_none().text_size(11.5).text_color(t.muted).child(ws.status ?? "?"))
        .child(div().flex_1().min_w(0).truncate().text_size(12).text_color(t.dim).child(ws.ip ?? ""))
        .child(right))
      .when(typeof action === "string" && action !== "busy", (el) =>
        el.child(div().px(35).pb(6).text_size(11.5).line_height("16px").text_color(t.blocked).child(action)));
  }

  hostSection(t, m) {
    const f = this.found[m.name];
    const workshops = f?.workshops ?? [];
    const away = m.state && m.state !== "connected" ? m.state.replace(/_/g, " ") : null;
    const rows = workshops.length
      ? workshops.map((ws) => this.wsRow(t, m.name, ws))
      : [div().px(10).py(8).text_size(12.5).text_color(t.dim).child(
          f?.error ?? (f ? "No workshops — workshop init <name> … && workshop launch, on " + m.name
                          : this.discovering ? "Scanning…" : "Not scanned yet — press Discover."))];
    return v_flex().id(`ws-host-${m.name}`).pt(8).flex_none()
      .child(h_flex().px(10).gap(6).items_center()
        .child(svg(I("server")).size(14).text_color(t.muted))
        .child(div().text_size(12.5).font_medium().child(m.name))
        .child(div().flex_1().min_w(0).truncate().text_size(11.5)
          .text_color(away ? t.blocked : t.dim).child(away ?? ""))
        .child(div().flex_none().text_size(11).text_color(t.dim)
          .child(workshops.length ? String(workshops.length) : "")))
      .children(rows);
  }

  render() {
    const t = theme();
    const hosts = this.hosts();
    return v_flex().id("workshops").track_focus(this.handle)
      .on_key_down((e, cx) => this.key(e, cx))
      .w_full().min_h(0).max_h(540).p(18).bg(t.popover).text_color(t.foreground)
      .child(h_flex().items_center().gap(8)
        .child(div().flex_1().text_size(15).font_semibold().child("Workshops"))
        .child(this.btn("ws-discover", this.discovering ? "Scanning…" : "Discover", true,
          (_e, cx) => this.discoverAll(cx)).h(28))
        .child(div().id("ws-esc").px(6).py(2).rounded(5).text_size(11).text_color(t.dim)
          .cursor_pointer().hover((s) => s.bg(t.hover).text_color(t.foreground))
          .on_click(() => closeOverlay(props().overlay)).child("Esc")))
      .child(div().pt(6).text_size(12.8).line_height("19px").text_color(t.muted)
        .child("Canonical Workshop containers on your machines. Connect authorizes your SSH key in it and registers it as a herdr machine (ProxyJump through its host); Open starts a space in its /project, named after its repo."))
      .child(div().pt(14).pb(2).text_size(11.5).font_medium().text_color(t.dim)
        .child(this.machines.length || this.discovering ? "Your machines" : "No machines yet — hc machine add user@host"))
      .child(v_flex().id("ws-hosts").max_h(340).min_h(0).flex_shrink(1).overflow_y_scroll()
        .children(hosts.length
          ? hosts.map((m) => this.hostSection(t, m))
          : [div().px(10).py(8).text_size(12.5).text_color(t.dim)
              .child(this.discovering ? "Reading machines…" : "None registered (hc machine ls)…")]))
      .child(div().pt(10).text_size(11).text_color(t.dim)
        .child("The ws CLI does the same from a shell: ./ws discover · connect · open. Containers are never touched by disconnect."));
  }
}