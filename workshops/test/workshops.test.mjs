// node --test workshops/test
// Pins workshops.js (the mod) and bin/lib/lib.sh (the ws CLI) to the same rules.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import * as W from "../mods/workshops/workshops.js";

const here = dirname(fileURLToPath(import.meta.url));
const fixture = (f) => readFileSync(join(here, "fixtures", f), "utf8");
const names = JSON.parse(fixture("names.json"));
const lib = join(here, "../mods/workshops/bin/lib/lib.sh");
const bash = (fn, ...args) =>
  execFileSync("bash", ["-c", `source "$0"; ${fn} "$@"`, lib, ...args], { encoding: "utf8" }).trim();

test("machine names: mod", () => {
  for (const c of names) {
    const got = W.wsMachineName(c.host, c);
    assert.equal(got, c.machine, `${c.host} ${c.project} ${c.name}`);
    assert.ok(got.length <= W.MAX_MACHINE_NAME, `${got} is over the limit`);
  }
});

test("machine names: ws CLI agrees", () => {
  for (const c of names)
    assert.equal(bash("workshop_machine_name", c.host, c.name, c.project), c.machine);
});

test("labels: mod and ws CLI", () => {
  for (const c of names) {
    assert.equal(W.wsLabel(c), c.label);
    assert.equal(bash("workshop_display_name", c.project, c.name), c.label);
  }
});

test("workshop list table", () => {
  assert.deepEqual(W.parseWorkshopTable(fixture("workshop-list.txt")), [
    { project: "~/repo/x/notes", name: "dev", status: "Running" },
    { project: "~/repo/x/notes", name: "ai-lab", status: "Stopped" },
    { project: "~/work/api", name: "dev", status: "Running" },
  ]);
  assert.deepEqual(W.parseWorkshopTable(""), []);
  assert.deepEqual(W.parseWorkshopTable(null), []);
});

test("join: same-named workshops find their own container; snapshots skipped", () => {
  const ws = W.joinWorkshops(fixture("workshop-list.txt"), JSON.parse(fixture("lxc-list.json")));
  assert.deepEqual(ws.map((w) => [w.name, w.container, w.lxd_project, w.ip]), [
    ["dev", "dev-9f8e7d", "workshop.alice", "10.10.0.12"],
    ["ai-lab", "ai-lab-555555", "workshop.alice", null],
    ["dev", "dev-1a2b3c", "workshop.alice", "10.10.0.11"],
  ]);
});

test("join: no containers (lxc failed) keeps the workshops, without IPs", () => {
  const ws = W.joinWorkshops(fixture("workshop-list.txt"), []);
  assert.equal(ws.length, 3);
  assert.ok(ws.every((w) => w.container === null && w.ip === null));
});

test("public keys: deduplicated, comments and junk dropped", () => {
  const out = "ssh-ed25519 AAAA me@x\nssh-ed25519 AAAA me@x\n\nThe agent has no identities.\necdsa-sha2-nistp256 BBBB\n";
  assert.deepEqual(W.publicKeys(out), ["ssh-ed25519 AAAA me@x", "ecdsa-sha2-nistp256 BBBB"]);
  assert.deepEqual(W.publicKeys(""), []);
});

test("workshop machines are not hosts", () => {
  assert.ok(W.isWorkshopMachine("ws-myserver-notes-dev"));
  assert.ok(!W.isWorkshopMachine("myserver"));
});

test("this computer: machine names and a direct --via", () => {
  const ws = { project: "~/repo/canonical/dpu-internal-docs", name: "dev" };
  assert.equal(W.wsMachineName(W.LOCAL_HOST, ws), "ws-local-dpu-internal-docs-dev");
  assert.equal(bash("workshop_machine_name", W.LOCAL_HOST, ws.name, ws.project), "ws-local-dpu-internal-docs-dev");
  assert.equal(W.viaCommand(null, "workshop", "10.62.232.3"),
    "ssh -o StrictHostKeyChecking=accept-new workshop@10.62.232.3");
  assert.equal(W.viaCommand("minis-wifi", "workshop", "10.202.108.200"),
    "ssh -o ProxyJump=minis-wifi -o StrictHostKeyChecking=accept-new workshop@10.202.108.200");
});

test("via: ws CLI agrees", () => {
  assert.equal(bash("workshop_via", "", "10.62.232.3"), W.viaCommand(null, "workshop", "10.62.232.3"));
  assert.equal(bash("workshop_via", "minis-wifi", "10.202.108.200"),
    W.viaCommand("minis-wifi", "workshop", "10.202.108.200"));
});

test("join: a stopped workshop never borrows another container's IP", () => {
  const table = "PROJECT                 WORKSHOP  STATUS   NOTES\n"
    + "~/tmp/microovn-operator  dev       Stopped  -\n"
    + "~/repo/c/dpu-docs        dev       Ready    -\n";
  const net = (ip) => ({ network: { eth0: { addresses: [{ family: "inet", scope: "global", address: ip }] } } });
  const dev = (name, project, source, state) =>
    ({ name, project, expanded_devices: source ? { "workshop.project": { source } } : {}, state });
  const containers = [
    dev("dev", "default", null, net("10.1.47.87")),                          // not Workshop's
    dev("dev-7910ff76", "workshop.1000", "/home/u/repo/c/dpu-docs", net("10.62.232.3")),
    dev("dev-a0cae6ff", "workshop.1000", "/home/u/tmp/microovn-operator", null), // stopped
  ];
  const ws = W.joinWorkshops(table, containers);
  assert.deepEqual(ws.map((w) => [w.project, w.container, w.ip]), [
    ["~/tmp/microovn-operator", "dev-a0cae6ff", null],
    ["~/repo/c/dpu-docs", "dev-7910ff76", "10.62.232.3"],
  ]);
  // Its container gone: no container at all, rather than another project's.
  assert.equal(W.matchContainer(containers.slice(0, 2), { project: "~/tmp/microovn-operator", name: "dev" }), null);
});

test("workshop projects", () => {
  assert.ok(W.isWorkshopProject("workshop.1000"));
  assert.ok(!W.isWorkshopProject("workshop-snapshots.1000"));
  assert.ok(!W.isWorkshopProject("default"));
});

test("home paths", () => {
  assert.equal(W.expandHome("~/repo/x", "/home/u"), "/home/u/repo/x");
  assert.equal(W.expandHome("~", "/home/u"), "/home/u");
  assert.equal(W.expandHome(" /srv/p ", "/home/u"), "/srv/p");
  assert.equal(W.expandHome("~other/x", "/home/u"), "~other/x");
  assert.ok(W.sameProject("~/repo/x", "/home/u/repo/x", "/home/u/"));
  assert.ok(W.sameProject("/home/u/repo/x/", "/home/u/repo/x", "/home/u"));
  assert.ok(!W.sameProject("~/repo/xy", "/home/u/repo/x", "/home/u"));
});

test("launch progress from a log tail", () => {
  assert.deepEqual(W.launchProgress(""), { done: false, code: null, stage: "" });
  assert.deepEqual(W.launchProgress("workshop launch dev\nFetching base\r\x1b[2KInstalling SDK go 40%\n"),
    { done: false, code: null, stage: "Installing SDK go 40%" });
  assert.deepEqual(W.launchProgress("Starting\nReady\n__workshops_exit=0\n"), { done: true, code: 0, stage: "Ready" });
  assert.deepEqual(W.launchProgress("error: no definition dev\n__workshops_exit=1"),
    { done: true, code: 1, stage: "error: no definition dev" });
});

// The host scripts, against a fake `workshop` that logs its cwd and args.
import { mkdtempSync, mkdirSync, writeFileSync, chmodSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
const sandbox = () => {
  const root = mkdtempSync(join(tmpdir(), "ws-test-"));
  const home = join(root, "home"), bin = join(root, "bin"), calls = join(root, "calls");
  mkdirSync(join(home, "repo", "proj"), { recursive: true });
  mkdirSync(bin);
  writeFileSync(join(bin, "workshop"), `#!/bin/sh
echo "$PWD|$*" >> "${calls}"
case $1 in
  list) printf 'PROJECT          WORKSHOP   STATUS    NOTES\\n%s\\n' "$FAKE_ROW" ;;
  launch|start) echo "doing $1"; exit \${FAKE_RC:-0} ;;
  remove) exit 0 ;;
esac`);
  chmodSync(join(bin, "workshop"), 0o755);
  const run = (script, args, env = {}) => execFileSync("bash", ["-c", script, "t", ...args], {
    encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], env: { PATH: `${bin}:/usr/bin:/bin`, HOME: home, ...env },
  });
  const calls_ = () => (existsSync(calls) ? readFileSync(calls, "utf8").trim().split("\n") : []);
  return { home, run, calls: calls_ };
};
const waitFor = (path) => {
  for (let i = 0; i < 100 && !readFileSync(path, "utf8").includes(W.EXIT_MARK); i++)
    execFileSync("sleep", ["0.05"]);
  return readFileSync(path, "utf8");
};

test("remove script: from inside the project, or --project when gone", () => {
  const s = sandbox();
  s.run(W.REMOVE_SCRIPT, ["~/repo/proj", "dev"]);
  s.run(W.REMOVE_SCRIPT, ["~/repo/gone", "dev"]);
  assert.deepEqual(s.calls(), [
    `${s.home}/repo/proj|remove dev`,
    `${process.cwd()}|remove --project ${s.home}/repo/gone dev`,
  ]);
});

test("launch script: launch when absent, start when stopped, nothing when up", () => {
  const s = sandbox();
  for (const [row, cmd] of [["", "launch"], ["~/repo/proj   dev   Stopped", "start"], ["~/repo/proj   dev   Ready   ", "none"]]) {
    const [abs, home, got, log] = s.run(W.LAUNCH_SCRIPT, ["~/repo/proj", "dev"], { FAKE_ROW: row }).trim().split("\n");
    assert.equal(abs, `${s.home}/repo/proj`);
    assert.equal(home, s.home);
    assert.equal(got, cmd);
    const p = W.launchProgress(waitFor(log));
    assert.equal(p.code, 0);
    if (cmd !== "none") assert.equal(p.stage, `doing ${cmd}`);
  }
  assert.deepEqual(s.calls().filter((c) => !c.endsWith("|list")),
    [`${s.home}/repo/proj|launch dev`, `${s.home}/repo/proj|start dev`]);
});

test("launch script: a failed launch ends its log with its code; a missing folder fails at once", () => {
  const s = sandbox();
  const log = s.run(W.LAUNCH_SCRIPT, ["~/repo/proj", "dev"], { FAKE_RC: "3" }).trim().split("\n")[3];
  assert.equal(W.launchProgress(waitFor(log)).code, 3);
  assert.throws(() => s.run(W.LAUNCH_SCRIPT, ["~/nope", "dev"], {}), /no folder ~\/nope/);
});
