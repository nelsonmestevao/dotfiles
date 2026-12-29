// node --test mods/worktree-cards/model.test.mjs
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { age, cardsOf, crew, doing, foldRows, landOn, lookCommand, moved, nextTo, ordered, parseLook, parseWorktrees, projectsOf, urgent, whereOf } from "./model.js";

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
    { path: "/code/app", branch: "main", head: "1", main: true },
    { path: "/wt/one", branch: "ne/one", head: "2", main: false },
    { path: "/wt/two words", branch: null, head: "3", main: false },
  ]);
  assert.deepEqual(parseWorktrees("worktree /code/app.git\nbare\n\nworktree /wt/one\nHEAD 2\nbranch refs/heads/one\n"), [{ path: "/wt/one", branch: "one", head: "2", main: false }]);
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

test("projects keep the order they were dragged into, new ones last", () => {
  const projects = ["a", "b", "c", "d"].map((key) => ({ key }));
  const keys = (saved) => ordered(projects, saved).map((p) => p.key);
  assert.deepEqual(keys([]), ["a", "b", "c", "d"]);
  assert.deepEqual(keys(["c", "gone", "a"]), ["c", "a", "b", "d"]);
  // Down, then up: the dragged one takes the place of the one it's dropped on.
  assert.deepEqual(keys(moved([], keys([]), "a", "c")), ["b", "c", "a", "d"]);
  assert.deepEqual(keys(moved([], keys([]), "d", "b")), ["a", "d", "b", "c"]);
  // One that isn't open now keeps its place.
  assert.deepEqual(moved(["a", "gone", "b"], ["a", "b", "c"], "c", "a"), ["c", "a", "gone", "b"]);
  assert.deepEqual(moved(["b", "a"], ["b", "a"], "a", "a"), ["b", "a"]);
});

test("after a removal: the open card below, then the ones above, never the same worktree", () => {
  const card = (path, id, main = false) => ({ path, main, space: id ? { id } : null });
  const cards = [card("/app", "main", true), card("/a", "a"), card("/b", "b"), card("/b", "b2"), card("/c", "c"), card("/d", null)];
  assert.deepEqual(nextTo(cards, "/b"), { next: ["c", "a", "main"], main: "/app" });
  assert.deepEqual(nextTo(cards, "/c").next, ["b2", "b", "a", "main"]);
  assert.deepEqual(nextTo([card("/app", null, true), card("/a", "a")], "/a"), { next: [], main: "/app" });
  assert.deepEqual(nextTo([card("/a", "a")], "/a"), { next: [], main: null });
});

test("a space git hasn't answered for yet is pending, not a project", () => {
  assert.deepEqual(projectsOf([space("a", "/a")], [], {}, null), { projects: [], pending: true });
});

test("one command looks at every folder: a worktree's repo, no repo, a folder that's gone", (t) => {
  const dir = realpathSync(mkdtempSync(join(tmpdir(), "worktree-cards-")));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const env = { ...process.env, GIT_CONFIG_GLOBAL: "/dev/null", GIT_CEILING_DIRECTORIES: dir };
  for (const k of Object.keys(env)) if (/^GIT_(DIR|WORK_TREE|INDEX_FILE|COMMON_DIR|PREFIX)$/.test(k)) delete env[k];
  const git = (...args) => execFileSync("git", ["-c", "user.name=t", "-c", "user.email=t@example.com", ...args], { cwd: join(dir, "app"), env });
  for (const d of ["app/src", "plain"]) mkdirSync(join(dir, d), { recursive: true });
  git("init", "-q");
  git("commit", "-q", "--allow-empty", "-m", "x");
  git("worktree", "add", "-q", "-b", "one", join(dir, "it's one"));
  const folders = ["app/src", "it's one", "plain", "gone"].map((d) => join(dir, d));
  const [cmd, args] = lookCommand(folders);
  const app = { repo: join(dir, "app/.git"), name: "app" };
  const out = execFileSync(cmd, args, { env, encoding: "utf8" });
  assert.deepEqual(parseLook(out, folders), [{ ...app, top: join(dir, "app") }, { ...app, top: join(dir, "it's one") }, null, "gone"]);
  // Cut short: no answer at all, rather than wrong ones.
  assert.equal(parseLook(out.slice(0, 40), folders), null);
});

test("a deleted worktree stays with its repo", () => {
  const spaces = [space("live", "/wt/app/one"), space("dead", "/wt/app/two (deleted)"), space("inner", "/code/app/.claude/worktrees/x"), space("stray", "/code/other")];
  const repos = { [at("/wt/app/one")]: repo("/wt/app/one"), [at("/wt/app/two")]: "gone", [at("/code/app/.claude/worktrees/x")]: "gone", [at("/code/other")]: "gone" };
  const { projects } = projectsOf(spaces, [], repos, null);
  assert.deepEqual(projects.map((p) => [p.name, p.spaces.map((s) => s.id)]), [["app", ["live", "dead", "inner"]], ["stray", ["stray"]]]);
  assert.deepEqual(cardsOf(projects[0], [], [], repos).map((c) => [c.path, c.gone]), [["/wt/app/one", false], ["/wt/app/two", true], ["/code/app/.claude/worktrees/x", true]]);
});

test("a deleted folder among several repos isn't guessed", () => {
  const repos = { [at("/code/app")]: repo("/code/app"), [at("/code/b")]: { ...repo("/code/b", "/code/b"), name: "b" }, [at("/code/gone")]: "gone" };
  assert.deepEqual(projectsOf([space("gone", "/code/gone")], [], repos, null).projects.map((p) => p.repo), [null]);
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

test("picking a project shows the space you had there last, or its first", () => {
  const cards = ["a", "b", null].map((id) => ({ space: id && { id } }));
  assert.equal(landOn(cards, undefined, "x"), "a");
  assert.equal(landOn(cards, "b", "x"), "b");
  assert.equal(landOn(cards, "closed", "x"), "a");
  assert.equal(landOn(cards, "a", "b"), null);
  assert.equal(landOn([{ space: null }], undefined, "x"), null);
});
