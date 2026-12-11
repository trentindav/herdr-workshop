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
