// What removing a worktree would lose, and the removal itself. Apart from
// main.js so node can test it: node --test mods/worktree-remove/plan.test.mjs
// `git(cwd, args)` runs git and gives { ok, out, err }.

const many = (n, one) => `${n} ${one}${n === 1 ? "" : "s"}`;

// `git status --porcelain -z`: "XY path" records ended by NUL. A rename or a
// copy has its old path as one more record.
export function files(out) {
  const records = out.split("\0").filter(Boolean), list = [];
  for (let i = 0; i < records.length; i++) {
    const state = records[i].slice(0, 2).trim()[0];
    list.push({ state, path: records[i].slice(3) });
    if (/[RC]/.test(records[i].slice(0, 2))) i++;
  }
  return list;
}

async function read(git, cwd, args) {
  const r = await git(cwd, args);
  if (!r.ok) throw new Error(r.err || `git ${args[0]} failed.`);
  return r.out;
}

// Looks at the worktree at `path` of the repo whose git folder is `repo`.
// `merged`: a commit GitHub merged, so it and those before it are safe.
// Throws when git can't say, so doubt never reads as "nothing to lose".
export async function inspect(git, path, repo, merged = null) {
  const [gitDir, common] = (await read(git, path, ["rev-parse", "--path-format=absolute", "--absolute-git-dir", "--git-common-dir"])).trim().split("\n");
  if (common !== repo) throw new Error("This folder is no longer a worktree of the repository.");
  if (gitDir === common) throw new Error("This is the repository's main checkout, not a worktree.");
  const head = await git(path, ["symbolic-ref", "--short", "-q", "HEAD"]);
  const branch = head.ok ? head.out.trim() : null;
  // Commits made since are not in the pull request, and still count.
  const safe = merged ? [merged] : [];
  const count = async (...not) => Number(await read(git, path, ["rev-list", "--count", "HEAD", "--not", ...safe, ...not]));
  const [status, log, remotes, only, list, subs] = await Promise.all([
    read(git, path, ["--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain", "-z", "--untracked-files=all"]),
    read(git, path, ["log", "-1", "--format=%ct %s"]),
    read(git, path, ["remote"]),
    // Commits on no remote, tag or other branch.
    count("--remotes", "--tags", ...(branch ? [`--exclude=${branch}`] : []), "--branches"),
    read(git, path, ["worktree", "list", "--porcelain"]),
    submodules(git, path, gitDir),
  ]);
  const lock = list.split(/\n\n+/).map((b) => b.split("\n")).find((l) => l[0] === `worktree ${path}`)?.find((l) => /^locked( |$)/.test(l));
  return {
    branch,
    merged: Boolean(merged) && (await count()) === 0,
    at: Number(log.split(" ")[0]) * 1000,
    subject: log.trim().replace(/^\d+ ?/, ""),
    files: files(status),
    unpushed: remotes.trim() ? await count("--remotes") : 0,
    only,
    locked: lock === undefined ? null : lock.slice(7), // the reason, maybe ""
    submodules: subs.all.length,
    unpushedSubmodules: subs.unpushed,
  };
}

// The submodule repos git keeps for a checkout, nested ones too: { name, dir,
// pinned }. As Herdr's `worktree` mod finds them. `config` is the args that
// read its .gitmodules; `pinned` is the commit its parent records.
async function modules(git, gitDir, config, out = [], parent = "") {
  const keys = await git(gitDir, ["--git-dir", gitDir, "config", ...config, "-z", "--get-regexp", "^submodule\\..*\\.path$"]);
  if (!keys.ok) return out; // no .gitmodules, or no submodules in it
  for (const record of keys.out.split("\0").filter(Boolean)) {
    const at = record.indexOf("\n");
    const name = record.slice("submodule.".length, at - ".path".length);
    const dir = `${gitDir}/modules/${name}`;
    if (!(await git(gitDir, ["--git-dir", dir, "rev-parse", "--git-dir"])).ok) continue; // never checked out
    const pinned = await git(gitDir, ["--git-dir", gitDir, "rev-parse", `HEAD:${record.slice(at + 1)}`]);
    out.push({ name: parent + name, dir, pinned: pinned.ok ? pinned.out.trim() : "" });
    if ((await git(gitDir, ["--git-dir", dir, "cat-file", "-e", "HEAD:.gitmodules"])).ok) await modules(git, dir, ["--blob", "HEAD:.gitmodules"], out, `${parent + name}/`);
  }
  return out;
}

// The worktree's submodules, and those with commits on no remote that the
// parent doesn't pin either: their history goes with the worktree.
async function submodules(git, path, gitDir) {
  const all = await modules(git, gitDir, ["--file", `${path}/.gitmodules`]);
  const unpushed = [];
  for (const m of all) {
    const local = await read(git, gitDir, ["--git-dir", m.dir, "rev-list", "-n1", "--all", "HEAD", "--not", "--remotes", ...(m.pinned ? [m.pinned] : [])]);
    if (local.trim()) unpushed.push(m.name);
  }
  return { all, unpushed };
}

// The agents at work in these spaces (`ids`), or waiting for you: those in
// `listed` (agents()), and the sub-agents they started, which only `all`
// (terminals()) has when they have no pane.
export function busyAgents(ids, listed, all) {
  const inside = listed.filter((a) => ids.has(a.space));
  const known = new Set(listed.map((a) => a.address));
  for (let i = 0; i < inside.length; i++) {
    for (const t of all) {
      if (t.parent !== inside[i].address || t.state !== "live" || known.has(t.address)) continue;
      known.add(t.address);
      inside.push(t);
    }
  }
  return inside.filter((a) => ["working", "blocked", "error"].includes(a.status));
}

// What would be gone for good, in words. A branch keeps its commits, so they
// count only when it's deleted too, or when there's no branch.
export function losses(found, deleteBranch) {
  const commits = deleteBranch || !found.branch ? found.only : 0;
  const subs = found.unpushedSubmodules.length;
  return [
    ...(found.files.length ? [many(found.files.length, "file")] : []),
    ...(commits ? [many(commits, "commit")] : []),
    ...(subs ? [subs === 1 ? "1 submodule's commits" : `${subs} submodules' commits`] : []),
  ];
}

// Whether `now` would lose something that `before`, which you saw, didn't show.
export function riskier(before, now, deleteBranch) {
  const seen = new Set(before.files.map((f) => f.path));
  return now.branch !== before.branch
    || now.files.some((f) => !seen.has(f.path))
    || ((deleteBranch || !now.branch) && now.only > before.only)
    || now.unpushedSubmodules.some((m) => !before.unpushedSubmodules.includes(m))
    || (now.locked !== null && before.locked === null);
}

// Removes the worktree, then its branch if asked. Forced only for what `found`
// shows: git itself then refuses files that appeared since. Git also needs
// force for any worktree with submodules. Gives git's words when only the
// branch couldn't go, else null.
export async function remove(git, path, repo, found, deleteBranch) {
  const force = found.files.length > 0 || found.submodules > 0;
  await read(git, repo, ["worktree", "remove", ...(force ? ["--force"] : []), path]);
  if (!deleteBranch || !found.branch) return null;
  const r = await git(repo, ["branch", "-D", found.branch]);
  return r.ok ? null : r.err || "git branch failed.";
}

// The command that keeps the project on screen when the shown space is one of
// `closing`: show the nearest space of the project that is still `open`, or else
// open its main checkout. Null when there's nothing to do.
export function afterwards({ shown, next, main, machine }, closing, open) {
  if (!closing.includes(shown)) return null;
  const id = (next ?? []).find((s) => open.includes(s) && !closing.includes(s));
  if (id) return ["space.select", { id }];
  return main ? ["space.new", { folder: main, ...(machine ? { machine } : {}) }] : null;
}
