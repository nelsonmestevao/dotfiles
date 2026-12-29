// The branches a worktree can be made on, and making it. Apart from main.js so
// node can test it: node --test mods/worktree-new/plan.test.mjs
// `git(cwd, args)` runs git and gives { ok, out, err }. `repo` is its git folder.

async function read(git, cwd, args) {
  const r = await git(cwd, args);
  // Above what went wrong, git may say what it was doing.
  if (!r.ok) throw new Error(r.err.replace(/^[^]*?^(fatal|error): /m, "") || `git ${args[0]} failed.`);
  return r.out;
}

// A worktree's folder is named after its branch, as Herdr and herd do it.
export const slug = (branch) => branch.replace(/[^A-Za-z0-9._-]+/g, "-").replace(/^-+|-+$/g, "");
// What you type, as a branch name: git takes no spaces.
export const tidy = (text) => text.trim().replace(/\s+/g, "-");

// Every branch, the last committed to first: { name, remote, at, subject, path }.
// `remote` is where it is when there's no local one, `path` the worktree it is
// checked out in. `base` is where new branches start: the remote's default
// branch. `remote` is the one to fetch, or null.
export async function look(git, repo) {
  const [refs, remotesOut, list] = await Promise.all([
    read(git, repo, ["for-each-ref", "--sort=-committerdate", "--format=%(refname)%09%(symref)%09%(committerdate:unix)%09%(contents:subject)", "refs/heads", "refs/remotes"]),
    read(git, repo, ["remote"]),
    read(git, repo, ["worktree", "list", "--porcelain"]),
  ]);
  const paths = new Map();
  for (const block of list.split(/\n\n+/)) {
    const lines = block.split("\n");
    const branch = lines.find((l) => l.startsWith("branch refs/heads/"))?.slice(18);
    if (branch && !lines.some((l) => l.startsWith("prunable"))) paths.set(branch, lines[0].slice(9));
  }
  const remotes = remotesOut.split("\n").filter(Boolean);
  const remote = remotes.includes("origin") ? "origin" : (remotes[0] ?? null);
  // origin first, so its branch wins over another remote's of the same name.
  const byLength = [...remotes].sort((a, b) => b.length - a.length);
  const local = [], far = [], heads = new Set(), all = new Set();
  let head = null;
  for (const line of refs.split("\n").filter(Boolean)) {
    const [ref, points, at, ...subject] = line.split("\t");
    const more = { at: Number(at) * 1000, subject: subject.join("\t") };
    if (ref.startsWith("refs/heads/")) {
      const name = ref.slice(11);
      heads.add(name);
      local.push({ name, remote: null, ...more, path: paths.get(name) ?? null });
      continue;
    }
    const short = ref.slice(13);
    const on = byLength.find((r) => short.startsWith(`${r}/`));
    if (!on) continue;
    if (points) {
      if (on === remote && short === `${on}/HEAD`) head = points.slice(13);
      continue;
    }
    all.add(short);
    far.push({ name: short.slice(on.length + 1), remote: on, ...more, path: null });
  }
  const known = new Set(heads);
  const only = [];
  for (const b of [...far.filter((b) => b.remote === remote), ...far.filter((b) => b.remote !== remote)]) {
    if (known.has(b.name)) continue;
    known.add(b.name);
    only.push(b);
  }
  const base = [head, `${remote}/main`, `${remote}/master`].find((b) => b && all.has(b)) ?? ["main", "master"].find((b) => heads.has(b)) ?? null;
  return { branches: [...local, ...only].sort((a, b) => b.at - a.at), base, remote };
}

// The rows for what's typed: a new branch of that name, unless there is one,
// then the branches that have every word in their name. "ne/" is half a name.
export function rowsFor(branches, text) {
  const name = tidy(text), words = text.toLowerCase().split(/\s+/).filter(Boolean);
  const exact = branches.find((b) => b.name === name);
  const rest = branches.filter((b) => b !== exact && words.every((w) => b.name.toLowerCase().includes(w)));
  const first = exact ? { ...exact, key: exact.name } : name && !name.endsWith("/") ? { key: "+", name, fresh: true } : null;
  return [...(first ? [first] : []), ...rest.map((b) => ({ ...b, key: b.name }))];
}

// The agents it can start with. Codex shares a background server, whose commands
// would run outside Herdr, unless it's told not to.
export const AGENTS = [
  { key: "claude", name: "Claude", argv: ["claude"] },
  { key: "codex", name: "Codex", argv: ["codex", "--no-daemon"] },
];

// How to show a worktree: the command and its arguments. `space` is the one open
// on it, if any. A worktree that was there already gets an agent only when you
// wrote a task for it, and in a tab of its own.
export function opening({ path, machine, space, agent, task, fresh }) {
  // Herdr puts the task on the agent's command line. "update" or
  // "--help" alone would be read as a command or an option of the agent.
  const said = /^-|^\S+$/.test(task ?? "") ? `Task: ${task}` : task;
  const start = agent && (fresh || task) ? { argv: agent.argv, ...(task ? { task: said } : {}) } : null;
  if (space) return start ? ["tab.new", { space, folder: path, ...start }] : ["space.select", { id: space }];
  return ["space.new", { folder: path, ...(machine ? { machine } : {}), ...start }];
}

// Makes the worktree for a row below `root`, and gives its folder. A new branch
// starts at `base`, and doesn't follow it: a push should not go there.
export async function add(git, repo, root, project, row, base) {
  if (!(await git(repo, ["check-ref-format", "--branch", row.name])).ok) throw new Error(`"${row.name}" can't be a branch name.`);
  const path = `${root}/${project}/${slug(row.name)}`;
  // Forgets worktrees whose folder is gone, which still hold their branch.
  await git(repo, ["worktree", "prune"]);
  await read(git, repo, ["worktree", "add", ...(row.fresh
    ? ["--no-track", "-b", row.name, path, base ?? "HEAD"]
    : row.remote ? ["--track", "-b", row.name, path, `${row.remote}/${row.name}`] : [path, row.name])]);
  return path;
}
