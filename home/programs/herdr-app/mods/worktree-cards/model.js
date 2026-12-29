// What the cards show, worked out from Herdr's lists and git's answers.
// Apart from main.js so node can test it: node --test mods/worktree-cards/model.test.mjs

const RANK = { blocked: 4, done: 3, working: 2, idle: 1 };
const rank = (status) => RANK[status] ?? 0;

export function urgent(statuses) {
  return statuses.reduce((top, s) => (rank(s) > rank(top) ? s : top), null);
}

// The terminal that says where a space is now: its first one with a folder.
function firstPane(space, panes) {
  const tabs = new Set((space.tabs ?? []).map((t) => t.id));
  return panes.find((p) => tabs.has(p.tab) && p.cwd);
}

// A space's machine and folder as one key, which `repos` is kept by.
export function whereOf(space, panes) {
  return JSON.stringify([space.machine ?? null, firstPane(space, panes)?.cwd || space.folder]);
}

// `git worktree list --porcelain`. Git lists the main checkout first; a bare
// repo has none, and a prunable one's folder is gone.
export function parseWorktrees(out) {
  return out.split(/\n\n+/).flatMap((block, i) => {
    const lines = block.split("\n");
    const path = lines.find((l) => l.startsWith("worktree "))?.slice(9);
    if (!path || lines.some((l) => l === "bare" || l.startsWith("prunable"))) return [];
    const branch = lines.find((l) => l.startsWith("branch "))?.slice(7).replace(/^refs\/heads\//, "") ?? null;
    return [{ path, branch, main: i === 0 }];
  });
}

// The machine's projects: a repo with all its spaces, or a space outside git.
// `repos`: whereOf() -> { repo, name, top }, null outside git, absent until git
// answers (`pending`).
export function projectsOf(spaces, panes, repos, machine) {
  const byKey = new Map();
  let pending = false;
  for (const s of spaces) {
    if ((s.machine ?? null) !== machine) continue;
    const r = repos[whereOf(s, panes)];
    if (r === undefined) {
      pending = true;
      continue;
    }
    const key = r ? JSON.stringify([machine, r.repo]) : s.id;
    if (!byKey.has(key)) byKey.set(key, { key, name: r?.name ?? s.name, repo: r?.repo ?? null, machine, spaces: [] });
    byKey.get(key).spaces.push(s);
  }
  return { projects: [...byKey.values()], pending };
}

// A project's cards: one per open space, then the checkouts no space is in.
// `trees`: parseWorktrees(), null until read. The order only changes when a
// space opens, closes or moves, never with what its agents do. `linked`: git
// says it's a worktree, not the main checkout, so it can be removed.
export function cardsOf(project, trees, panes, repos) {
  const open = project.spaces.map((space) => {
    const [, folder] = JSON.parse(whereOf(space, panes));
    const path = repos[whereOf(space, panes)]?.top ?? folder;
    const tree = trees?.find((t) => t.path === path);
    // The terminal's branch is live; git's list is read now and then.
    const branch = firstPane(space, panes)?.branch ?? space.branch ?? tree?.branch ?? null;
    return { path, branch, main: tree?.main ?? false, linked: Boolean(tree && !tree.main), space };
  });
  for (const c of open) c.shared = open.some((o) => o !== c && o.path === c.path);
  const rest = (trees ?? []).filter((t) => !open.some((c) => c.path === t.path)).map((t) => ({ ...t, linked: !t.main, space: null, shared: false }));
  return [open, rest].flatMap((list) => list.sort((a, b) => b.main - a.main));
}

// A space's agents, the most urgent first, sub-agents included. One without a
// pane isn't in `listed` (agents()), so it comes from `all` (terminals()): there
// an error needs you, and done is news for its parent only.
export function agentsOf(space, listed, all) {
  const known = new Set(listed.map((a) => a.address));
  const out = listed.filter((a) => a.space === space.id);
  for (let i = 0; i < out.length; i++) {
    for (const t of all) {
      if (t.parent !== out[i].address || t.state !== "live" || !t.status || known.has(t.address)) continue;
      known.add(t.address);
      out.push({ ...t, tab: out[i].tab, status: t.status === "error" ? "blocked" : t.status === "done" ? "idle" : t.status });
    }
  }
  // Stable: a parent stays before the sub-agents as urgent as it.
  return out.sort((a, b) => rank(b.status) - rank(a.status));
}

// An agent's title says what it works on, unless it's the program's name, a
// folder or a prompt (user@host). A sub-agent may have a name instead.
export function doing(agent) {
  const title = (agent.title ?? "").replace(/^[^\p{L}\p{N}~/]+/u, "").trim();
  const names = [agent.program?.name, agent.program?.key].filter(Boolean).map((n) => n.toLowerCase());
  const telling = title && !names.includes(title.toLowerCase()) && !/^[~/]|^[A-Za-z]:\\/.test(title) && !/^\S+@\S+/.test(title);
  return telling ? title : (agent.name ?? null);
}

export function age(ms, now = Date.now()) {
  if (!ms) return "";
  const m = Math.floor((now - ms) / 60e3);
  if (m < 1) return "<1m";
  if (m < 60) return `${m}m`;
  const h = Math.floor(m / 60);
  return h < 24 ? `${h}h` : `${Math.floor(h / 24)}d`;
}
