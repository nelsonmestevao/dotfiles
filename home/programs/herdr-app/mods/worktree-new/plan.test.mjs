// node --test mods/worktree-new/plan.test.mjs
// Real git, in throwaway repos.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, realpathSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { AGENTS, add, look, opening, rowsFor, slug, tidy } from "./plan.js";

const env = {
  ...process.env, GIT_CONFIG_GLOBAL: "/dev/null", GIT_CONFIG_SYSTEM: "/dev/null",
  GIT_AUTHOR_NAME: "t", GIT_AUTHOR_EMAIL: "t@example.com", GIT_COMMITTER_NAME: "t", GIT_COMMITTER_EMAIL: "t@example.com",
};
// Hooks run the tests with these set, and they would point git at this repo.
for (const k of Object.keys(env)) if (/^GIT_(DIR|WORK_TREE|INDEX_FILE|COMMON_DIR|PREFIX)$/.test(k)) delete env[k];
const run = (cwd, args, more = {}) => spawnSync("git", args, { cwd, env: { ...env, ...more }, encoding: "utf8" });
const git = async (cwd, args) => {
  const r = run(cwd, args);
  return { ok: r.status === 0, out: r.stdout ?? "", err: (r.stderr ?? "").trim() };
};
const must = (cwd, ...args) => {
  const r = run(cwd, args);
  assert.equal(r.status, 0, `git ${args.join(" ")}: ${r.stderr}`);
  return r.stdout.trim();
};
let day = 0;
const commit = (cwd, subject) => {
  const date = `2026-01-${String(++day).padStart(2, "0")}T00:00:00Z`;
  assert.equal(run(cwd, ["commit", "-q", "--allow-empty", "-m", subject], { GIT_AUTHOR_DATE: date, GIT_COMMITTER_DATE: date }).status, 0);
};

// A clone with main checked out, `mine` only here, `theirs` only on origin.
function clone(t) {
  day = 0;
  const dir = realpathSync(mkdtempSync(join(tmpdir(), "worktree-new-")));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const seed = join(dir, "seed"), app = join(dir, "app");
  must(dir, "init", "-q", "-b", "main", "seed");
  commit(seed, "start");
  must(seed, "switch", "-q", "-c", "theirs");
  commit(seed, "their\twork");
  must(seed, "switch", "-q", "main");
  must(dir, "clone", "-q", "seed", "app");
  must(app, "switch", "-q", "-c", "mine");
  commit(app, "my work");
  must(app, "switch", "-q", "main");
  return { dir, app, seed, repo: join(app, ".git"), root: join(dir, "worktrees") };
}

test("every branch once, the latest first, with where it is", async (t) => {
  const r = clone(t);
  const { branches, base, remote } = await look(git, r.repo);
  assert.deepEqual(branches.map((b) => [b.name, b.remote, b.path, b.subject]), [
    ["mine", null, null, "my work"], ["theirs", "origin", null, "their\twork"], ["main", null, r.app, "start"],
  ]);
  assert.equal(branches[0].at, Date.parse("2026-01-03T00:00:00Z"));
  assert.deepEqual([base, remote], ["origin/main", "origin"]);
});

test("a repo with no remote starts new branches from its own main", async (t) => {
  const r = clone(t);
  const { base, remote } = await look(git, join(r.seed, ".git"));
  assert.deepEqual([base, remote], ["main", null]);
});

test("a remote with a slash in its name, and origin first for the same branch", async (t) => {
  const r = clone(t);
  must(r.app, "remote", "add", "me/fork", r.seed);
  must(r.app, "fetch", "-q", "me/fork");
  must(r.app, "update-ref", "refs/remotes/me/fork/extra", "main");
  const far = (await look(git, r.repo)).branches.filter((b) => b.remote);
  assert.deepEqual(far.map((b) => [b.name, b.remote]).sort(), [["extra", "me/fork"], ["theirs", "origin"]]);
});

test("what you type: a new branch first, unless there is one of that name", () => {
  const branches = [{ name: "ne/fix-login" }, { name: "fix" }, { name: "main" }];
  const keys = (text) => rowsFor(branches, text).map((r) => r.key);
  assert.deepEqual(keys(""), ["ne/fix-login", "fix", "main"]);
  assert.deepEqual(keys("fix"), ["fix", "ne/fix-login"]);
  assert.deepEqual(keys("login fix"), ["+", "ne/fix-login"]);
  assert.deepEqual(keys("ne/"), ["ne/fix-login"]);
  assert.deepEqual(rowsFor(branches, " my new thing ")[0], { key: "+", name: "my-new-thing", fresh: true });
  assert.equal(tidy(" a  b "), "a-b");
  assert.equal(slug("ne/fix login"), "ne-fix-login");
});

test("a new branch starts at the base and doesn't follow it", async (t) => {
  const r = clone(t);
  const path = await add(git, r.repo, r.root, "app", { name: "ne/new", fresh: true }, "origin/main");
  assert.equal(path, join(r.root, "app/ne-new"));
  assert.equal(must(path, "branch", "--show-current"), "ne/new");
  assert.equal(must(path, "rev-parse", "HEAD"), must(r.app, "rev-parse", "origin/main"));
  assert.notEqual(run(path, ["rev-parse", "@{upstream}"]).status, 0);
});

test("a remote branch is followed, a local one checked out as it is", async (t) => {
  const r = clone(t);
  const { branches } = await look(git, r.repo);
  const theirs = await add(git, r.repo, r.root, "app", branches.find((b) => b.name === "theirs"), "origin/main");
  assert.equal(must(theirs, "rev-parse", "--abbrev-ref", "@{upstream}"), "origin/theirs");
  const mine = await add(git, r.repo, r.root, "app", branches.find((b) => b.name === "mine"), "origin/main");
  assert.equal(must(mine, "log", "-1", "--format=%s"), "my work");
  assert.equal((await look(git, r.repo)).branches.find((b) => b.name === "mine").path, mine);
});

test("a worktree whose folder is gone doesn't hold its branch", async (t) => {
  const r = clone(t);
  const mine = (await look(git, r.repo)).branches.find((b) => b.name === "mine");
  const path = await add(git, r.repo, r.root, "app", mine, null);
  rmSync(path, { recursive: true });
  assert.equal((await look(git, r.repo)).branches.find((b) => b.name === "mine").path, null);
  assert.equal(await add(git, r.repo, r.root, "app", mine, null), path);
});

test("with no agent it opens a shell, and with one it hands over the task", () => {
  const [claude] = AGENTS, path = "/w/a";
  assert.deepEqual(opening({ path, fresh: true }), ["space.new", { folder: path }]);
  assert.deepEqual(opening({ path, fresh: true, task: "Fix it", machine: "temis" }), ["space.new", { folder: path, machine: "temis" }]);
  assert.deepEqual(opening({ path, fresh: true, agent: claude }), ["space.new", { folder: path, argv: ["claude"] }]);
  assert.deepEqual(opening({ path, fresh: true, agent: claude, task: "Fix it" }), ["space.new", { folder: path, argv: ["claude"], task: "Fix it" }]);
  assert.equal(opening({ path, fresh: true, agent: claude, task: "update" })[1].task, "Task: update");
  assert.equal(opening({ path, fresh: true, agent: claude, task: "--help me" })[1].task, "Task: --help me");
  assert.deepEqual(opening({ path, space: "s1", agent: claude }), ["space.select", { id: "s1" }]);
  assert.deepEqual(opening({ path, space: "s1", agent: claude, task: "Fix it" }), ["tab.new", { space: "s1", folder: path, argv: ["claude"], task: "Fix it" }]);
});

test("git's no is passed on", async (t) => {
  const r = clone(t);
  await assert.rejects(add(git, r.repo, r.root, "app", { name: "a..b", fresh: true }, "main"), /can't be a branch name/);
  await assert.rejects(add(git, r.repo, r.root, "app", { name: "main" }, "main"), /already/);
});
