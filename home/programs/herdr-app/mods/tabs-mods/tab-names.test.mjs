// node --test mods/tabs-mods/tab-names.test.mjs
import assert from "node:assert/strict";
import test from "node:test";
import { GAP, TabNames, clean, due, prune, question } from "./tab-names.js";

const now = 1e12;
const program = { key: "claude", name: "Claude Code" };
const tab = (id, more = {}) => ({ id, name: "1", named: false, ...more });
const world = (tabs, agents, more = {}) => ({
  spaces: [{ id: "s", name: "lenny", machine: null, tabs }],
  agents: agents.map((a) => ({ pane: `${a.tab}-pane`, status: "idle", program, ...a })),
  panes: tabs.map((t) => ({ pane: `${t.id}-pane`, tab: t.id, branch: "ne/fix" })),
  machines: [{ name: null, layout: "ready" }],
  ...more,
});
const ids = (w, record = {}) => due(w, record, now).map((d) => d.id);

test("a tab is named once its agent's turn ends and its title says something", () => {
  const w = world([tab("a"), tab("b"), tab("c"), tab("shell")], [
    { tab: "a", title: "✳ Fix the orders filter" },
    { tab: "b", title: "✳ Claude Code" },
    { tab: "c", title: "⠂ Plan it", status: "working" },
  ]);
  assert.deepEqual(due(w, {}, now), [{ id: "a", title: "Fix the orders filter", project: "lenny", branch: "ne/fix" }]);
});

test("a name you gave stays; one from here follows the title, not too often", () => {
  const agents = [{ tab: "a", title: "Second task" }];
  const named = world([tab("a", { name: "first task", named: true })], agents);
  assert.deepEqual(ids(named), []);
  assert.deepEqual(ids(named, { a: { name: "other", title: "First", at: 0 } }), []);
  assert.deepEqual(ids(named, { a: { name: "first task", title: "First", at: now - GAP - 1 } }), ["a"]);
  assert.deepEqual(ids(named, { a: { name: "first task", title: "First", at: now - 1000 } }), []);
  assert.deepEqual(ids(named, { a: { name: "first task", title: "Second task", at: 0 } }), []);
});

test("only the project, branch and title are sent", () => {
  assert.equal(question({ id: "a", title: "Fix it", project: "lenny", branch: "ne/fix" }), "Project: lenny\nBranch: ne/fix\nTitle: Fix it");
  assert.equal(question({ id: "a", title: "Fix it", project: "~", branch: null }), "Project: ~\nTitle: Fix it");
});

test("answers that aren't a short name are dropped", () => {
  assert.equal(clean("orders status filter\n"), "orders status filter");
  assert.equal(clean('"Orders Filter."'), "orders filter");
  assert.equal(clean("fix/qa-44 filter"), "fix/qa-44 filter");
  for (const bad of ["", "  ", "I'm sorry, but I can't name this tab", "a".repeat(41), "one\ntwo"]) assert.equal(clean(bad), null);
});

test("closed tabs are forgotten, but not those of a machine that's away", () => {
  const w = world([tab("a")], [], { machines: [{ name: null, layout: "ready" }, { name: "temis", layout: "unavailable" }] });
  assert.deepEqual(Object.keys(prune({ a: 1, gone: 1, "temis/x": 1 }, w)), ["a", "temis/x"]);
});

// The runner, with Herdr and claude faked.
function rig(w, answer) {
  const r = { w, record: {}, asked: [], renamed: [], now };
  r.names = new TabNames({
    world: () => r.w, load: () => r.record, save: (v) => (r.record = v), now: () => r.now,
    ask: async (q) => (r.asked.push(q), answer(r, q)),
    rename: (id, name) => r.renamed.push([id, name]),
  });
  return r;
}

test("names every due tab, one at a time, and remembers it", async () => {
  const r = rig(world([tab("a"), tab("b")], [{ tab: "a", title: "One" }, { tab: "b", title: "Two" }]), async (_r, q) => (q.includes("One") ? "task one" : "task two"));
  await Promise.all([r.names.check(), r.names.check()]);
  assert.deepEqual(r.renamed, [["a", "task one"], ["b", "task two"]]);
  assert.deepEqual(r.record.a, { name: "task one", title: "One", at: now });
  await r.names.check();
  assert.equal(r.asked.length, 2);
});

test("a tab you name, or close, while it asks is left alone", async () => {
  const start = () => world([tab("a")], [{ tab: "a", title: "One" }]);
  for (const after of [world([tab("a", { name: "mine", named: true })], [{ tab: "a", title: "One" }]), world([], [])]) {
    const r = rig(start(), async (r) => ((r.w = after), "task one"));
    await r.names.check();
    assert.deepEqual([r.renamed, r.record], [[], {}]);
  }
});

test("a failed call keeps the names and waits before the next", async () => {
  const r = rig(world([tab("a"), tab("b")], [{ tab: "a", title: "One" }, { tab: "b", title: "Two" }]), async () => { throw new Error("no claude"); });
  await r.names.check();
  await r.names.check();
  assert.deepEqual([r.asked.length, r.renamed], [1, []]);
  r.now += GAP + 1;
  await r.names.check();
  assert.equal(r.asked.length, 2);
});

test("an answer that's no name isn't asked for again until the title changes", async () => {
  const r = rig(world([tab("a")], [{ tab: "a", title: "One" }]), async () => "I'm sorry, I can't do that for you");
  await r.names.check();
  r.now += GAP + 1;
  await r.names.check();
  assert.deepEqual([r.asked.length, r.renamed], [1, []]);
});
