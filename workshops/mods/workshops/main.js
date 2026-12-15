// Workshops: the Canonical Workshop LXD containers on your herdr machines, as
// a dialog (`mod.open workshops`). Discover them (workshop list + lxc on each
// machine), connect one as a herdr machine (ProxyJump SSH through its host),
// open its /project (the host-mounted base directory) as a space named after
// its git repo, and disconnect.
//
// The naming and matching rules live in workshops.js. bin/ is a shell tool
// for development and troubleshooting; the view never calls it.

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { hc, exec, theme, props, closeOverlay, run, checking } from "herdr";
import {
  wsKey, wsLabel, wsMachineName, isWorkshopMachine, joinWorkshops, publicKeys, lastLines,
  LOCAL_HOST, viaCommand, REMOVE_SCRIPT, LAUNCH_SCRIPT, launchProgress, sameProject,
} from "./workshops.js";

// This computer as a host. hc doesn't list it; exec runs here with on: null.
const LOCAL = { name: LOCAL_HOST, local: true };
// exec's `on` for a host name: null runs on this computer.
const onOf = (host) => (host === LOCAL_HOST ? null : host);

const I = (name) => `mods/workshops/icons/${name}.svg`;
const SSH_USER = "workshop"; // the workshop CLI's own user inside containers
const CACHE = "workshops.cache";
const LAST_LAUNCH = "workshops.launch"; // host -> { path, name } last launched
const lastLaunch = () => {
  try { return JSON.parse(localStorage.getItem(LAST_LAUNCH) ?? "{}") ?? {}; } catch { return {}; }
};
const failed = (e) => ({ code: 1, stdout: "", stderr: String(e) });

// hc --json errors carry {error: {message}}; else the output's last lines.
const hcError = (r, fallback) => {
  try { const m = JSON.parse(r.stdout || r.stderr).error?.message; if (m) return m; } catch {}
  return lastLines(r.stderr || r.stdout) || fallback;
};

export default class Workshops extends View {
  init(_props, cx) {
    this.machines = [];   // `hc machine ls --json` records, temporary ones out
    this.found = {};      // host -> { workshops, error?, stale? } | { error }
    this.actions = {};    // wsKey -> "busy" | error text
    this.stages = {};     // wsKey -> what a busy action is doing
    this.scanning = new Set(); // hosts being read now
    this.discovering = false;
    this.confirming = null; // wsKey whose Remove waits for its confirmation
    this.form = null;       // { host, path, name }: the open Launch form (InputStates)
    this.launches = {};     // host -> { stage } while launching | { error } after
    try {
      const cache = JSON.parse(localStorage.getItem(CACHE) ?? "null");
      if (cache?.found) this.found = cache.found;
    } catch {}
    this.handle = cx.focus_handle();
    if (checking()) return;
    cx.spawn(async (cx) => this.discoverAll(cx));
  }

  async refreshMachines() {
    const r = await hc(["machine", "ls", "--json"]).catch(() => null);
    try {
      this.machines = r?.code === 0
        ? (JSON.parse(r.stdout).machines ?? []).filter((m) => !m.temporary)
        : [];
    } catch { this.machines = []; }
  }

  // Hosts to scan: this computer first, then hc's machines that aren't
  // workshop machines (or named like this computer's alias).
  hosts() {
    return [LOCAL, ...this.machines.filter((m) => !isWorkshopMachine(m.name) && m.name !== LOCAL_HOST)];
  }
  // Hosts drawn: this computer only when it has the workshop CLI.
  shownHosts() { return this.hosts().filter((m) => !this.found[m.name]?.absent); }
  machineByName(name) { return this.machines.find((m) => m.name === name) ?? null; }
  connected(host, ws) { return this.machineByName(wsMachineName(host, ws)) != null; }
  online(m) { return m.local || !m.state || m.state === "connected"; }
  hostLabel(m) { return m.local ? "This computer" : m.name; }

  // One machine: its workshops (workshop list) joined with its containers (lxc).
  async discoverHost(m) {
    const opts = { on: onOf(m.name), timeout: 30000 };
    const [wsOut, lxcOut] = await Promise.all([
      exec("workshop", ["list", "--global"], opts).catch(failed),
      exec("lxc", ["list", "--all-projects", "--format", "json"], opts).catch(failed),
    ]);
    if (wsOut.code !== 0) {
      const why = lastLines(wsOut.stderr || wsOut.stdout);
      const missing = /not found|no such file|cannot find|failed to (start|spawn)/i.test(why);
      // Most computers don't run Workshop locally: hide this one, no error.
      if (missing && m.local) return { absent: true };
      return {
        error: missing
          ? "workshop CLI not found — sudo snap install --classic workshop"
          : `workshop list failed${why ? ": " + why : ""}`,
      };
    }
    let containers = [];
    try { containers = JSON.parse(lxcOut.stdout || "[]"); } catch {}
    const result = { workshops: joinWorkshops(wsOut.stdout, containers) };
    if (lxcOut.code !== 0) result.error = "lxc list failed, IPs unknown: " + lastLines(lxcOut.stderr);
    return result;
  }

  // A failed read keeps the last workshops seen, dimmed, with the reason.
  keepStale(host, error) {
    const prev = this.found[host];
    this.found[host] = prev?.workshops?.length
      ? { workshops: prev.workshops, error, stale: true }
      : { error };
  }

  saveCache() {
    const cache = {};
    for (const [host, f] of Object.entries(this.found))
      if (f?.absent) cache[host] = { absent: true };
      else if (f?.workshops && !f.stale) cache[host] = { workshops: f.workshops };
    localStorage.setItem(CACHE, JSON.stringify({ at: Date.now(), found: cache }));
  }

  // Read one host again; its rows update when it answers.
  async scanHost(m, cx) {
    if (!this.online(m)) { this.keepStale(m.name, m.state.replace(/_/g, " ")); return; }
    this.scanning.add(m.name);
    cx.notify();
    const r = await this.discoverHost(m).catch((e) => ({ error: String(e) }));
    if (r.workshops || r.absent) this.found[m.name] = r;
    else this.keepStale(m.name, r.error);
    this.scanning.delete(m.name);
    cx.notify();
  }
  hostByName(name) { return this.hosts().find((m) => m.name === name) ?? null; }

  // Every host at once: a slow or unreachable one holds no other back.
  async discoverAll(cx) {
    if (this.discovering) return;
    this.discovering = true;
    cx.notify();
    try {
      await this.refreshMachines();
      const hosts = this.hosts();
      for (const name of Object.keys(this.found))
        if (!hosts.some((m) => m.name === name)) delete this.found[name];
      await Promise.all(hosts.map((m) => this.scanHost(m, cx)));
      this.saveCache();
    } finally {
      this.discovering = false;
      cx.notify();
    }
  }

  // Let this computer ssh in as SSH_USER: its public keys (~/.ssh/*.pub and
  // the agent's) added to authorized_keys, as root via lxc exec on the host.
  // Nothing else in the container changes (Workshop images run sshd already).
  // Keys go in as arguments: no quoting. Idempotent. Returns an error, or null.
  async authorizeKeys(host, ws) {
    if (!ws.container || !ws.lxd_project) return "container not found — press Discover";
    const k = await exec("sh", ["-c", "cat ~/.ssh/*.pub 2>/dev/null; ssh-add -L 2>/dev/null"], { timeout: 10000 })
      .catch(() => null);
    const keys = publicKeys(k?.stdout);
    if (!keys.length) return "no SSH public key here (~/.ssh/*.pub or ssh-agent) — run ssh-keygen first";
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
    const r = await exec("lxc",
      ["exec", ws.container, "--project", ws.lxd_project, "--", "bash", "-c", script, "authorize-keys", ...keys],
      { on: onOf(host), timeout: 60000 }).catch(failed);
    if (r.code === 0) return null;
    const why = lastLines(r.stderr || r.stdout);
    return "Couldn't authorize your SSH key" + (why ? ": " + why : "");
  }

  // Run one row's action: busy while it runs, its error (or nothing) after.
  // work(stage, cx) resolves to an error message, or null when it worked.
  act(host, ws, cx, stage, work) {
    const key = wsKey(host, ws);
    if (this.actions[key]) return;
    this.actions[key] = "busy";
    this.stages[key] = stage;
    cx.notify();
    cx.spawn(async (cx) => {
      const error = await work((s) => { this.stages[key] = s; cx.notify(); }, cx)
        .catch((e) => String(e));
      delete this.stages[key];
      if (error) this.actions[key] = error;
      else { delete this.actions[key]; await this.refreshMachines(); }
      cx.notify();
    });
  }

  // Register the container as a herdr machine: ssh through its host (straight
  // to its IP when it runs here), after authorizing your SSH keys in it; hc
  // copies itself there if missing.
  connect(host, ws, cx) {
    if (!ws.ip) return;
    this.act(host, ws, cx, "Authorizing key", (stage) => this.connectWork(host, ws, stage));
  }
  async connectWork(host, ws, stage) {
    const target = host === LOCAL_HOST ? null : this.machineByName(host)?.target ?? host;
    const via = viaCommand(target, SSH_USER, ws.ip);
    stage("Authorizing key");
    const error = await this.authorizeKeys(host, ws);
    if (error) return error;
    stage("Connecting");
    const r = await hc(["machine", "add", "--name", wsMachineName(host, ws), "--via", via, "--install", "--json"])
      .catch(failed);
    return r.code === 0 ? null : hcError(r, "hc machine add failed");
  }

  // Forget the machine (the container keeps running on its host).
  disconnect(host, ws, cx) {
    this.act(host, ws, cx, "Disconnecting", async () => {
      const r = await hc(["machine", "rm", wsMachineName(host, ws), "--json"]).catch(failed);
      return r.code === 0 ? null : hcError(r, "couldn't remove it");
    });
  }

  // Remove the workshop itself, once confirmed: forget its machine when
  // connected, then `workshop remove` on its host (the container goes, its
  // definition stays), then read the host again.
  remove(host, ws, cx) {
    this.confirming = null;
    this.act(host, ws, cx, "Removing", async (stage, cx) => {
      if (this.connected(host, ws)) {
        stage("Disconnecting");
        const r = await hc(["machine", "rm", wsMachineName(host, ws), "--json"]).catch(failed);
        if (r.code !== 0) return hcError(r, "couldn't remove its machine");
      }
      stage("Removing");
      const r = await exec("bash", ["-c", REMOVE_SCRIPT, "remove-workshop", ws.project ?? "", ws.name],
        { on: onOf(host), timeout: 300000 }).catch(failed);
      if (r.code !== 0) return "workshop remove failed: " + (lastLines(r.stderr || r.stdout) || `exit ${r.code}`);
      const m = this.hostByName(host);
      if (m) { await this.scanHost(m, cx); this.saveCache(); }
      return null;
    });
  }

  // The Launch form of a host: a folder there and a workshop name, the last
  // ones launched on that host filled in.
  openForm(host, cx) {
    this.closeForm();
    const last = lastLaunch()[host] ?? {};
    const path = InputState.new({ placeholder: "~/repo/my-project", value: last.path ?? "" });
    const name = InputState.new({ placeholder: "dev", value: last.name ?? "" });
    path.on("submit", () => name.focus());
    name.on("submit", (_e, cx) => this.submitForm(cx));
    this.form = { host, path, name };
    delete this.launches[host]; // a new try clears the last error
    path.focus();
    cx.notify();
  }
  closeForm() {
    if (!this.form) return false;
    this.form.path.release();
    this.form.name.release();
    this.form = null;
    this.handle.focus();
    return true;
  }
  submitForm(cx) {
    const f = this.form;
    if (!f) return;
    const path = f.path.value().trim(), name = f.name.value().trim();
    if (!path || !name) { (path ? f.name : f.path).focus(); return; }
    localStorage.setItem(LAST_LAUNCH, JSON.stringify({ ...lastLaunch(), [f.host]: { path, name } }));
    this.closeForm();
    this.launch(f.host, path, name, cx);
  }

  // Launch the workshop <name> of the folder <path> on <host> (start it when
  // stopped), then connect it. The launch runs detached on the host, since
  // it can outlast exec's 10-minute cap; the dialog follows its log.
  launch(host, path, name, cx) {
    if (this.launches[host]?.stage) return;
    const state = { stage: "Starting", name };
    this.launches[host] = state;
    cx.notify();
    cx.spawn(async (cx) => {
      const stage = (s) => { state.stage = s; cx.notify(); };
      const error = await this.launchWork(host, path, name, stage, cx).catch((e) => String(e));
      if (error) this.launches[host] = { error };
      else { delete this.launches[host]; await this.refreshMachines(); }
      cx.notify();
    });
  }
  async launchWork(host, path, name, stage, cx) {
    const on = onOf(host);
    const r = await exec("bash", ["-c", LAUNCH_SCRIPT, "launch-workshop", path, name], { on, timeout: 60000 })
      .catch(failed);
    if (r.code !== 0) return lastLines(r.stderr || r.stdout) || `couldn't launch: exit ${r.code}`;
    const [abs, home, cmd, log] = r.stdout.trim().split("\n");
    if (!log) return "unexpected output: " + lastLines(r.stdout);
    const doing = cmd === "start" ? "Starting" : "Launching";

    // Follow the log to its exit mark (a first launch fetches the base and
    // SDKs). Stop following after an hour; the launch itself goes on.
    const until = Date.now() + 3600000;
    for (;;) {
      const t = await exec("tail", ["-n", "20", log], { on, timeout: 20000 }).catch(failed);
      const p = launchProgress(t.stdout);
      if (p.done) {
        if (p.code !== 0) return `workshop ${cmd} failed: ${p.stage || "exit " + p.code} (log: ${log})`;
        break;
      }
      stage(p.stage ? `${doing} — ${p.stage}` : `${doing}…`);
      if (Date.now() > until) return `still running after an hour — see ${log}`;
      await cx.sleep(2500);
    }

    // Find it, wait for its IP, connect it.
    const m = this.hostByName(host);
    if (!m) return "the host is gone";
    let ws = null;
    for (let i = 0; i < 20; i++) {
      stage(i ? "Waiting for its IP" : "Reading the host");
      await this.scanHost(m, cx);
      ws = (this.found[host]?.workshops ?? []).find((w) => w.name === name && sameProject(w.project, abs, home));
      if (ws?.ip) break;
      await cx.sleep(3000);
    }
    this.saveCache();
    if (!ws) return `${name} is up but not in workshop list for ${abs} — press Discover`;
    if (!ws.ip) return `${name} is up but has no IP yet — Connect it once it has one`;
    if (this.connected(host, ws)) return null;
    // Connect as its row would, so the row shows the stage and any error.
    const key = wsKey(host, ws);
    if (this.actions[key]) return null;
    this.actions[key] = "busy";
    const error = await this.connectWork(host, ws, (s) => { this.stages[key] = s; stage(s); })
      .catch((e) => String(e));
    delete this.stages[key];
    if (error) this.actions[key] = error; else delete this.actions[key];
    return null;
  }

  // A space on the workshop machine, in /project, named after the repo
  // (its origin remote), else the folder, else the workshop.
  openSpace(host, ws, cx) {
    this.act(host, ws, cx, "Opening", async () => {
      let name = ws.name;
      if (ws.container && ws.lxd_project) {
        const r = await exec("lxc", ["exec", ws.container, "--project", ws.lxd_project, "--", "bash", "-c",
          "u=$(git -c safe.directory='*' -C /project remote get-url origin 2>/dev/null); [ -n \"$u\" ] && basename \"$u\" .git || basename /project"],
          { on: onOf(host), timeout: 30000 }).catch(() => null);
        const out = (r?.stdout ?? "").trim().split("\n")[0];
        if (out) name = out;
      }
      run("space.new", { machine: wsMachineName(host, ws), folder: "/project", name });
      closeOverlay(props().overlay);
      return null;
    });
  }

  key(e, cx) {
    if (e.key !== "escape") return;
    cx.stop_propagation();
    if (this.closeForm() || this.confirming) { this.confirming = null; cx.notify(); return; }
    closeOverlay(props().overlay);
  }

  // A quiet text button, never the default action: dim, `hoverText` on hover
  // (blocked for Remove).
  quietBtn(id, label, hoverText, onClick) {
    const t = theme();
    return div().id(id).h(26).px(8).flex().items_center().rounded(7)
      .text_size(12).text_color(t.dim).cursor_pointer()
      .hover((s) => s.bg(t.hover).text_color(hoverText))
      .on_click((e, cx) => { cx.stop_propagation(); onClick(e, cx); })
      .child(label);
  }

  btn(id, label, primary, onClick) {
    const t = theme();
    return div().id(id).h(26).px(11).flex().items_center().rounded(7)
      .text_size(12).font_medium().cursor_pointer()
      .when(primary, (el) => el.bg(t.solid).text_color(t.solid_foreground).hover((s) => s.opacity(0.88)))
      .when(!primary, (el) => el.border_1().border_color(t.input).bg(t.raised).text_color(t.foreground)
        .hover((s) => s.bg(t.hover)))
      .on_click((e, cx) => { cx.stop_propagation(); onClick(e, cx); })
      .child(label);
  }

  wsRow(t, host, ws, stale) {
    const key = wsKey(host, ws);
    const action = this.actions[key];
    const connected = this.connected(host, ws);
    const failedAction = typeof action === "string" && action !== "busy";
    const confirming = this.confirming === key && !action;
    const right = confirming
      ? h_flex().gap(6).items_center()
          .child(this.btn(`ws-rm-no-${key}`, "Cancel", false, (_e, cx) => { this.confirming = null; cx.notify(); }))
          .child(this.btn(`ws-rm-yes-${key}`, "Remove", false, (_e, cx) => this.remove(host, ws, cx))
            .border_color(t.blocked).text_color(t.blocked))
      : action === "busy"
      ? h_flex().gap(6).items_center().text_size(12).text_color(t.muted)
          .child(svg(I("spinner")).size(12).text_color(t.working).spin(900)).child(this.stages[key] ?? "Working")
      : failedAction
        ? this.btn(`ws-dismiss-${key}`, "Dismiss", false, (_e, cx) => { delete this.actions[key]; cx.notify(); })
        : connected
          ? h_flex().gap(6).items_center()
              .child(this.btn(`ws-open-${key}`, "Open", true, (_e, cx) => this.openSpace(host, ws, cx)))
              .child(this.btn(`ws-dc-${key}`, "Disconnect", false, (_e, cx) => this.disconnect(host, ws, cx)))
              .child(this.removeBtn(key, stale))
          : h_flex().gap(6).items_center()
              .when(!!ws.ip && !stale, (el) =>
                el.child(this.btn(`ws-add-${key}`, "Connect", true, (_e, cx) => this.connect(host, ws, cx))))
              .child(this.removeBtn(key, stale)); // stopped: its status says so
    return v_flex().when(stale, (el) => el.opacity(0.55))
      .child(h_flex().id(`ws-row-${key}`).h(38).px(10).gap(10).items_center().rounded(8)
        .hover((s) => s.bg(t.hover))
        .child(div().size(7).rounded(4).flex_none().bg(connected ? t.ansi2 : ws.ip ? t.working : t.dim))
        .child(div().flex_none().text_size(13).child(wsLabel(ws)))
        .child(div().flex_none().text_size(11.5).text_color(t.muted).child(ws.status ?? "?"))
        .child(div().flex_1().min_w(0).truncate().text_size(12).text_color(t.dim).child(ws.ip ?? ""))
        .child(right))
      .when(failedAction, (el) =>
        el.child(div().px(35).pb(6).text_size(11.5).line_height("16px").text_color(t.blocked).child(action)))
      .when(confirming, (el) =>
        el.child(div().px(35).pb(6).text_size(11.5).line_height("16px").text_color(t.blocked)
          .child(`Remove ${wsLabel(ws)}? Deletes its container on ${host === LOCAL_HOST ? "this computer" : host}; its definition stays.`)));
  }

  removeBtn(key, stale) {
    return stale ? div()
      : this.quietBtn(`ws-rm-${key}`, "Remove", theme().blocked, (_e, cx) => { this.confirming = key; cx.notify(); });
  }

  // Under a host's header: its Launch form, a launch under way, or its error.
  launchArea(t, m) {
    const f = this.form?.host === m.name ? this.form : null;
    const l = this.launches[m.name];
    if (f) {
      const field = (label, state) => v_flex().gap(4).flex_1().min_w(0)
        .child(div().text_size(11).text_color(t.dim).child(label))
        .child(Input.new(state).h(30).px(8).rounded(7).border_1().border_color(t.input).bg(t.background)
          .text_size(12.5).text_color(t.foreground));
      return v_flex().mx(10).mt(6).mb(4).p(10).gap(8).rounded(8).bg(t.raised)
        .child(h_flex().gap(8).items_end()
          .child(field(`Folder on ${m.local ? "this computer" : m.name}`, f.path))
          .child(field("Workshop", f.name).w(110).flex_none()))
        .child(h_flex().gap(6).items_center()
          .child(div().flex_1().text_size(11).text_color(t.dim)
            .child("workshop launch (or start) there, then Connect."))
          .child(this.btn(`ws-launch-no-${m.name}`, "Cancel", false, (_e, cx) => { this.closeForm(); cx.notify(); }))
          .child(this.btn(`ws-launch-go-${m.name}`, "Launch", true, (_e, cx) => this.submitForm(cx))));
    }
    if (l?.stage)
      return h_flex().px(10).py(8).gap(8).items_center().text_size(12).text_color(t.muted)
        .child(svg(I("spinner")).size(12).text_color(t.working).spin(900).flex_none())
        .child(div().flex_none().child(l.name))
        .child(div().id(`ws-launch-stage-${m.name}`).flex_1().min_w(0).truncate().tooltip(l.stage).child(l.stage));
    if (l?.error)
      return h_flex().px(10).py(6).gap(8).items_center()
        .child(div().flex_1().min_w(0).text_size(11.5).line_height("16px").text_color(t.blocked).child(l.error))
        .child(this.btn(`ws-launch-ok-${m.name}`, "Dismiss", false, (_e, cx) => { delete this.launches[m.name]; cx.notify(); }));
    return null;
  }

  hostSection(t, m) {
    const f = this.found[m.name];
    const workshops = f?.workshops ?? [];
    const scanning = this.scanning.has(m.name);
    const note = scanning ? "scanning…" : f?.error ?? "";
    const launch = this.launchArea(t, m);
    const empty = (f?.error && !workshops.length) || (scanning && !f) ? null
      : f ? `No workshops — Launch… one from a folder with a .workshop/ definition`
      : "Not scanned yet — press Discover.";
    const rows = workshops.length
      ? workshops.map((ws) => this.wsRow(t, m.name, ws, !!f.stale))
      : empty ? [div().px(10).py(8).text_size(12.5).text_color(t.dim).child(empty)] : [];
    return v_flex().id(`ws-host-${m.name}`).pt(8).flex_none()
      .child(h_flex().px(10).gap(6).items_center()
        .child(scanning
          ? svg(I("spinner")).size(14).text_color(t.working).spin(900)
          : svg(I(m.local ? "monitor" : "server")).size(14).text_color(t.muted))
        .child(div().flex_none().text_size(12.5).font_medium().child(this.hostLabel(m)))
        .child(div().id(`ws-note-${m.name}`).flex_1().min_w(0).truncate().text_size(11.5)
          .text_color(f?.error && !scanning ? t.blocked : t.dim)
          .when(!!note, (el) => el.tooltip(note)).child(note))
        .child(div().flex_none().text_size(11).text_color(t.dim)
          .child(workshops.length ? String(workshops.length) : ""))
        .when(this.online(m) && !this.launches[m.name]?.stage && this.form?.host !== m.name, (el) =>
          el.child(this.quietBtn(`ws-launch-${m.name}`, "Launch…", t.foreground, (_e, cx) => this.openForm(m.name, cx))
            .h(22))))
      .when(launch != null, (el) => el.child(launch))
      .children(rows);
  }

  render() {
    const t = theme();
    const hosts = this.shownHosts();
    return v_flex().id("workshops").track_focus(this.handle)
      .on_key_down((e, cx) => this.key(e, cx))
      .w_full().min_h(0).max_h(540).p(18).bg(t.popover).text_color(t.foreground)
      .child(h_flex().items_center().gap(8)
        .child(div().flex_1().text_size(15).font_semibold().child("Workshops"))
        .child(this.btn("ws-discover", this.discovering ? "Scanning…" : "Discover", true,
          (_e, cx) => cx.spawn(async (cx) => this.discoverAll(cx))).h(28))
        .child(div().id("ws-esc").px(6).py(2).rounded(5).text_size(11).text_color(t.dim)
          .cursor_pointer().hover((s) => s.bg(t.hover).text_color(t.foreground))
          .on_click(() => closeOverlay(props().overlay)).child("Esc")))
      .child(div().pt(14).pb(2).text_size(11.5).font_medium().text_color(t.dim)
        .child(hosts.length || this.discovering ? "Machines" : "No Workshop here and no machines — hc machine add user@host"))
      .child(v_flex().id("ws-hosts").max_h(340).min_h(0).flex_shrink(1).overflow_y_scroll()
        .children(hosts.length
          ? hosts.map((m) => this.hostSection(t, m))
          : [div().px(10).py(8).text_size(12.5).text_color(t.dim)
              .child(this.discovering ? "Reading machines…" : "None registered (hc machine ls).")]))
      .child(div().pt(10).text_size(11).text_color(t.dim)
        .child("Disconnect never touches the container; Remove deletes it (its definition stays)."));
  }
}
