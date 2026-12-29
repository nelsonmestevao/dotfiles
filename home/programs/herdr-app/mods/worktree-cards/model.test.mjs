// node --test mods/worktree-cards/model.test.mjs
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { age, cardsOf, crew, doing, foldRows, parseWorktrees, projectsOf, urgent, whereOf } from "./model.js";

const space = (id, folder, more = {}) => ({ id, name: id, folder, machine: null, branch: null, status: null, tabs: [{ id: `${id}-tab` }], ...more });
const repo = (top, main = "/code/app") => ({ repo: `${main}/.git`, name: "app", top });
const at = (path, machine = null) => JSON.stringify([machine, path]);

test("the logo lookup is the same as profile-pictures'", () => {
  const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
  assert.equal(read("./remote.js"), read("../profile-pictures/remote.js"));
});

test("a space is where its first terminal is now, else its folder", () => {
  const s = space("a", "/old");
  assert.equal(whereOf(s, []), at("/old"));
  assert.equal(whereOf(s, [{ tab: "a-tab", cwd: null }, { tab: "a-tab", cwd: "/new" }]), at("/new"));
  assert.equal(whereOf({ ...s, machine: "temis" }, []), at("/old", "temis"));
});

test("git's worktree list: main first, detached kept, gone and bare left out", () => {
  const out = [
    "worktree /code/app\nHEAD 1\nbranch refs/heads/main",
    "worktree /wt/one\nHEAD 2\nbranch refs/heads/ne/one",
    "worktree /wt/two words\nHEAD 3\ndetached",
    "worktree /wt/gone\nHEAD 4\nbranch refs/heads/x\nprunable gitdir file points to non-existent location",
  ].join("\n\n") + "\n\n";
  assert.deepEqual(parseWorktrees(out), [
    { path: "/code/app", branch: "main", main: true },
    { path: "/wt/one", branch: "ne/one", main: false },
    { path: "/wt/two words", branch: null, main: false },
  ]);
  assert.deepEqual(parseWorktrees("worktree /code/app.git\nbare\n\nworktree /wt/one\nHEAD 2\nbranch refs/heads/one\n"), [{ path: "/wt/one", branch: "one", main: false }]);
});

test("projects: one per repo on the machine, spaces outside git on their own", () => {
  const spaces = [space("home", "/home/me", { name: "~" }), space("main", "/code/app"), space("wt", "/wt/one"), space("far", "/code/app", { machine: "temis" })];
  const repos = { [at("/home/me")]: null, [at("/code/app")]: repo("/code/app"), [at("/wt/one")]: repo("/wt/one"), [at("/code/app", "temis")]: repo("/code/app") };
  const { projects, pending } = projectsOf(spaces, [], repos, null);
  assert.equal(pending, false);
  assert.deepEqual(projects.map((p) => [p.key, p.name, p.spaces.map((s) => s.id)]), [
    ["home", "~", ["home"]],
    [at("/code/app/.git"), "app", ["main", "wt"]],
  ]);
  assert.deepEqual(projectsOf(spaces, [], repos, "temis").projects.map((p) => p.key), [at("/code/app/.git", "temis")]);
});

test("a space git hasn't answered for yet is pending, not a project", () => {
  assert.deepEqual(projectsOf([space("a", "/a")], [], {}, null), { projects: [], pending: true });
});

test("cards: open ones first, main before the rest, unopened last", () => {
  const spaces = [space("wt", "/wt/one"), space("main", "/code/app/src")];
  const repos = { [at("/wt/one")]: repo("/wt/one"), [at("/code/app/src")]: repo("/code/app") };
  const [project] = projectsOf(spaces, [], repos, null).projects;
  const trees = [
    { path: "/code/app", branch: "main", main: true },
    { path: "/wt/two", branch: "two", main: false },
    { path: "/wt/one", branch: "one", main: false },
  ];
  const panes = [{ tab: "wt-tab", cwd: "/wt/one", branch: "just-switched" }];
  assert.deepEqual(cardsOf(project, trees, panes, repos).map((c) => [c.path, c.branch, c.space?.id ?? null]), [
    ["/code/app", "main", "main"],
    ["/wt/one", "just-switched", "wt"],
    ["/wt/two", "two", null],
  ]);
  assert.deepEqual(cardsOf(project, trees, panes, repos).map((c) => c.linked), [false, true, true]);
  assert.deepEqual(cardsOf(project, null, panes, repos).map((c) => c.linked), [false, false]);
});

test("cards show before git lists the worktrees, and for a worktree it doesn't list yet", () => {
  const spaces = [space("wt", "/wt/new", { branch: "new" })];
  const repos = { [at("/wt/new")]: repo("/wt/new") };
  const [project] = projectsOf(spaces, [], repos, null).projects;
  for (const trees of [null, []]) assert.deepEqual(cardsOf(project, trees, [], repos).map((c) => [c.path, c.branch, c.space.id]), [["/wt/new", "new", "wt"]]);
});

test("two spaces in one checkout get a card each, and say which", () => {
  const spaces = [space("a", "/code/app"), space("b", "/code/app")];
  const repos = { [at("/code/app")]: repo("/code/app") };
  const [project] = projectsOf(spaces, [], repos, null).projects;
  const cards = cardsOf(project, [{ path: "/code/app", branch: "main", main: true }], [], repos);
  assert.deepEqual(cards.map((c) => [c.space.id, c.shared]), [["a", true], ["b", true]]);
});

test("the most urgent status wins", () => {
  assert.equal(urgent(["idle", "working", "done", "blocked"]), "blocked");
  assert.equal(urgent(["idle", null, "working", "done"]), "done");
  assert.equal(urgent(["idle", "working"]), "working");
  assert.equal(urgent([null]), null);
});

test("a space's crew: the most urgent agent, then rows for the rest, sub-agents under their own", () => {
  const listed = [
    { address: "t1", space: "a", status: "working", title: "x", program: {} },
    { address: "t2", space: "a", status: "done", title: "y", program: {} },
    { address: "t3", space: "b", status: "blocked", title: "z", program: {} },
  ];
  const all = [
    { address: "t4", parent: "t1", state: "live", status: "working", name: "helper" },
    { address: "t5", parent: "t4", state: "live", status: "done", name: "deep" },
    { address: "t6", parent: "t1", state: "exited", status: "working" },
    { address: "t7", parent: "t1", state: "live", status: null },
    { address: "t3", parent: "t1", state: "live", status: "blocked" },
    { address: "t8", parent: "t2", state: "live", status: "error", name: "stuck" },
  ];
  const c = crew({ id: "a" }, listed, all);
  assert.equal(c.lead.address, "t2");
  assert.equal(c.status, "blocked");
  assert.deepEqual(c.rows.map((r) => [r.address, r.status, r.depth]), [["t8", "blocked", 1], ["t1", "working", 0], ["t4", "working", 1], ["t5", "idle", 2]]);
  assert.deepEqual(crew({ id: "empty" }, listed, all), { lead: null, rows: [], status: null });
});

test("a long crew folds to its most urgent rows, in their own order", () => {
  const rows = ["idle", "working", "idle", "idle", "blocked", "idle"].map((status, address) => ({ address, status }));
  assert.deepEqual(foldRows(rows, 4).map((r) => r.address), [0, 1, 2, 4]);
  assert.deepEqual(foldRows(rows.slice(0, 5), 4).length, 5);
});

test("what an agent is doing: its title, unless that says nothing", () => {
  const program = { key: "claude", name: "Claude Code" };
  assert.equal(doing({ title: "✳ Fix the orders filter", program }), "Fix the orders filter");
  for (const title of ["✳ Claude Code", "claude", "~/code", "/home/me", "me@host: ~", "", null]) assert.equal(doing({ title, program }), null);
  assert.equal(doing({ title: null, name: "lenny-quality", program }), "lenny-quality");
});

test("ages", () => {
  const now = 1e12;
  assert.deepEqual([null, now - 5e3, now - 3 * 60e3, now - 5 * 3600e3, now - 72 * 3600e3].map((ms) => age(ms, now)), ["", "<1m", "3m", "5h", "3d"]);
});
