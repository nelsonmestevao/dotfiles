// node --test mods/worktree-remove/plan.test.mjs
// Real git, in throwaway repos.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { afterwards, busyAgents, files, inspect, losses, remove, riskier } from "./plan.js";

const env = {
  ...process.env, GIT_CONFIG_GLOBAL: "/dev/null", GIT_CONFIG_SYSTEM: "/dev/null",
  GIT_AUTHOR_NAME: "t", GIT_AUTHOR_EMAIL: "t@example.com", GIT_COMMITTER_NAME: "t", GIT_COMMITTER_EMAIL: "t@example.com",
};
// Hooks run the tests with these set, and they would point git at this repo.
for (const k of Object.keys(env)) if (/^GIT_(DIR|WORK_TREE|INDEX_FILE|COMMON_DIR|PREFIX)$/.test(k)) delete env[k];
const git = async (cwd, args) => {
  const r = spawnSync("git", args, { cwd, env, encoding: "utf8" });
  return { ok: r.status === 0, out: r.stdout ?? "", err: (r.stderr ?? "").trim() };
};
const must = async (cwd, ...args) => {
  const r = await git(cwd, args);
  assert.ok(r.ok, `git ${args.join(" ")}: ${r.err}`);
  return r.out.trim();
};
const commit = async (cwd, name) => {
  writeFileSync(join(cwd, name), name);
  await must(cwd, "add", name);
  await must(cwd, "commit", "-qm", `add ${name}`);
};

// A repo with a remote, and a worktree on the pushed branch ne/one.
async function repo(t) {
  const dir = realpathSync(mkdtempSync(join(tmpdir(), "worktree-remove-")));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const main = join(dir, "app"), wt = join(dir, "wt one");
  await must(dir, "init", "-q", "--bare", "origin.git");
  await must(dir, "init", "-q", "-b", "main", "app");
  await must(main, "remote", "add", "origin", join(dir, "origin.git"));
  await commit(main, "a");
  await must(main, "push", "-q", "origin", "main");
  await must(main, "worktree", "add", "-q", "-b", "ne/one", wt);
  await commit(wt, "b");
  await must(wt, "push", "-q", "origin", "ne/one");
  return { dir, main, wt, common: join(main, ".git") };
}
const branches = async (r) => (await must(r.main, "branch", "--format=%(refname:short)")).split("\n");

test("git's status: names with spaces, and a rename once", () => {
  assert.deepEqual(files(" M src/a b.ts\0R  new\0old\0?? notes.md\0"), [
    { state: "M", path: "src/a b.ts" }, { state: "R", path: "new" }, { state: "?", path: "notes.md" },
  ]);
  assert.deepEqual(files(""), []);
});

test("busy agents: the space's own and the sub-agents under them", () => {
  const listed = [{ address: "t1", space: "a", status: "idle" }, { address: "t2", space: "b", status: "working" }];
  const all = [
    { address: "t3", parent: "t1", state: "live", status: null },
    { address: "t4", parent: "t3", state: "live", status: "working" },
    { address: "t5", parent: "t2", state: "live", status: "working" },
    { address: "t6", parent: "t1", state: "exited", status: "working" },
  ];
  assert.deepEqual(busyAgents(new Set(["a"]), listed, all).map((a) => a.address), ["t4"]);
});

test("a clean, pushed worktree has nothing to lose, and goes", async (t) => {
  const r = await repo(t);
  const found = await inspect(git, r.wt, r.common);
  assert.equal(found.branch, "ne/one");
  assert.equal(found.subject, "add b");
  assert.ok(found.at > 1e12);
  assert.deepEqual([found.files, found.unpushed, found.locked], [[], 0, null]);
  assert.deepEqual(losses(found, false), []);
  assert.deepEqual(losses(found, true), []);
  await remove(git, r.wt, r.common, found, false);
  assert.equal(existsSync(r.wt), false);
  assert.deepEqual(await branches(r), ["main", "ne/one"]);
});

test("uncommitted files are a loss, untracked ones counted one by one", async (t) => {
  const r = await repo(t);
  writeFileSync(join(r.wt, "b"), "changed");
  writeFileSync(join(r.wt, "new"), "");
  const found = await inspect(git, r.wt, r.common);
  assert.deepEqual(found.files, [{ state: "M", path: "b" }, { state: "?", path: "new" }]);
  assert.deepEqual(losses(found, false), ["2 files"]);
  await remove(git, r.wt, r.common, found, false);
  assert.equal(existsSync(r.wt), false);
});

test("unpushed commits stay on the branch, and are lost only with it", async (t) => {
  const r = await repo(t);
  await commit(r.wt, "c");
  const found = await inspect(git, r.wt, r.common);
  assert.equal(found.unpushed, 1);
  assert.deepEqual(losses(found, false), []);
  assert.deepEqual(losses(found, true), ["1 commit"]);
  await remove(git, r.wt, r.common, found, true);
  assert.deepEqual(await branches(r), ["main"]);
});

test("a commit another branch has isn't lost with this one", async (t) => {
  const r = await repo(t);
  await commit(r.wt, "c");
  await must(r.wt, "branch", "copy");
  assert.deepEqual(losses(await inspect(git, r.wt, r.common), true), []);
});

test("without a remote, nothing is called unpushed", async (t) => {
  const r = await repo(t);
  await must(r.main, "remote", "remove", "origin");
  const found = await inspect(git, r.wt, r.common);
  assert.equal(found.unpushed, 0);
  assert.deepEqual(losses(found, true), ["1 commit"]);
});

test("a detached worktree loses the commits no branch has", async (t) => {
  const r = await repo(t);
  await must(r.wt, "checkout", "-q", "--detach");
  assert.deepEqual(losses(await inspect(git, r.wt, r.common), false), []);
  await commit(r.wt, "c");
  const found = await inspect(git, r.wt, r.common);
  assert.equal(found.branch, null);
  assert.deepEqual(losses(found, false), ["1 commit"]);
});

test("a submodule's unpushed commits are a loss", async (t) => {
  const r = await repo(t);
  const lib = join(r.dir, "lib");
  await must(r.dir, "init", "-q", "-b", "main", "lib");
  await commit(lib, "l");
  await must(r.wt, "-c", "protocol.file.allow=always", "submodule", "add", "-q", lib, "deps/lib");
  await must(r.wt, "commit", "-qm", "lib");
  let found = await inspect(git, r.wt, r.common);
  assert.equal(found.submodules, 1);
  assert.deepEqual(losses(found, false), []);
  await commit(join(r.wt, "deps/lib"), "mine");
  found = await inspect(git, r.wt, r.common);
  assert.deepEqual(found.unpushedSubmodules, ["deps/lib"]);
  assert.deepEqual(losses(found, false), ["1 file", "1 submodule's commits"]);
  await remove(git, r.wt, r.common, found, false);
  assert.equal(existsSync(r.wt), false);
});

test("a locked worktree says why, and git's own no is passed on", async (t) => {
  const r = await repo(t);
  await must(r.main, "worktree", "lock", "--reason", "on a USB disk", r.wt);
  const found = await inspect(git, r.wt, r.common);
  assert.equal(found.locked, "on a USB disk");
  await assert.rejects(remove(git, r.wt, r.common, found, true), /locked/);
  assert.ok(existsSync(r.wt));
  assert.deepEqual(await branches(r), ["main", "ne/one"]);
  await must(r.main, "worktree", "unlock", r.wt);
  await must(r.main, "worktree", "lock", r.wt);
  assert.equal((await inspect(git, r.wt, r.common)).locked, "");
});

test("files that appear after the look aren't forced away", async (t) => {
  const r = await repo(t);
  const before = await inspect(git, r.wt, r.common);
  writeFileSync(join(r.wt, "late"), "");
  await assert.rejects(remove(git, r.wt, r.common, before, false));
  assert.ok(existsSync(join(r.wt, "late")));
  const now = await inspect(git, r.wt, r.common);
  assert.equal(riskier(before, now, false), true);
  assert.equal(riskier(now, before, false), false);
  assert.equal(riskier(now, now, false), false);
});

test("the worktree goes even when its branch can't", async (t) => {
  const r = await repo(t);
  const found = await inspect(git, r.wt, r.common);
  await must(r.main, "worktree", "add", "-q", "--force", join(r.dir, "two"), "ne/one");
  assert.match(await remove(git, r.wt, r.common, found, true), /ne\/one/);
  assert.equal(existsSync(r.wt), false);
});

test("the main checkout is refused", async (t) => {
  const r = await repo(t);
  await assert.rejects(inspect(git, r.main, r.common), /main checkout/);
});

test("a folder git can't read is an error, not a clean worktree", async (t) => {
  const r = await repo(t);
  rmSync(join(r.wt, ".git"));
  await assert.rejects(inspect(git, r.wt, r.common));
});

test("a merged branch has nothing to lose, but commits made after the merge count", async (t) => {
  const r = await repo(t);
  await commit(r.wt, "c");
  const head = await must(r.wt, "rev-parse", "HEAD");
  assert.equal((await inspect(git, r.wt, r.common)).only, 1);
  const found = await inspect(git, r.wt, r.common, head);
  assert.deepEqual([found.merged, found.only, found.unpushed], [true, 0, 0]);
  assert.deepEqual(losses(found, true), []);
  await commit(r.wt, "d");
  const later = await inspect(git, r.wt, r.common, head);
  assert.deepEqual([later.merged, later.only], [false, 1]);
  assert.equal(riskier(found, later, true), true);
});

test("removing the shown worktree stays in its project", () => {
  const p = { shown: "a", next: ["b", "c"], main: "/app", machine: null };
  assert.deepEqual(afterwards(p, ["a"], ["a", "b", "c", "x"]), ["space.select", { id: "b" }]);
  // b was closed since the popup opened.
  assert.deepEqual(afterwards(p, ["a"], ["a", "c", "x"]), ["space.select", { id: "c" }]);
  assert.deepEqual(afterwards({ ...p, next: [] }, ["a"], ["a", "x"]), ["space.new", { folder: "/app" }]);
  assert.deepEqual(afterwards({ ...p, next: [], machine: "temis" }, ["a"], ["a"]), ["space.new", { folder: "/app", machine: "temis" }]);
  assert.equal(afterwards({ ...p, next: [], main: null }, ["a"], ["a"]), null);
  // Another space is on screen: leave it there.
  assert.equal(afterwards({ ...p, shown: "x" }, ["a"], ["a", "b", "x"]), null);
  assert.equal(afterwards(p, [], ["b"]), null);
});
