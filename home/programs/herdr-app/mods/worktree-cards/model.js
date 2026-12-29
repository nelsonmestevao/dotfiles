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
  // Linux adds "(deleted)" to the folder of a shell whose folder is gone.
  const folder = (firstPane(space, panes)?.cwd || space.folder || "").replace(/ \(deleted\)$/, "");
  return JSON.stringify([space.machine ?? null, folder]);
}

// Asks git about many folders with one command: a machine refuses a burst of
// them. Four lines per folder: its state, its checkout, its repo, an end mark.
const LOOK = `for d; do
  if ! cd "$d" 2>/dev/null; then printf 'gone\\n\\n\\n'
  elif r=$(git rev-parse --path-format=absolute --show-toplevel --git-common-dir 2>/dev/null); then printf 'git\\n%s\\n' "$r"
  else printf 'none\\n\\n\\n'
  fi
  echo .
done`;
export const lookCommand = (folders) => ["sh", ["-c", LOOK, "sh", ...folders]];

const base = (path) => path.replace(/\/+$/, "").split("/").pop();

// Per folder { repo, name, top }, null outside git, or "gone". Null for the whole
// output when some of it is missing: that's no answer, not "outside git".
export function parseLook(out, folders) {
  const lines = out.split("\n");
  if (lines.length !== folders.length * 4 + 1) return null;
  return folders.map((_, i) => {
    const [state, top, repo] = lines.slice(i * 4);
    if (state !== "git") return state === "gone" ? "gone" : null;
    return { repo, name: repo.endsWith("/.git") ? base(repo.slice(0, -5)) : base(repo).replace(/\.git$/, ""), top };
  });
}

// What `repos` says of a place. A folder that's gone can't say its repo, so it
// joins the one it was inside of, or the one every known folder beside it has.
function repoOf(key, repos) {
  if (repos[key] !== "gone") return repos[key];
  const [machine, path] = JSON.parse(key);
  const known = Object.entries(repos).filter(([k, r]) => r && r !== "gone" && JSON.parse(k)[0] === machine).map(([, r]) => r);
  const parent = (p) => p.slice(0, p.lastIndexOf("/"));
  const around = known.find((r) => r.repo.endsWith("/.git") && path.startsWith(r.repo.slice(0, -4)));
  const beside = known.filter((r) => parent(r.top) === parent(path));
  const kin = around ?? (new Set(beside.map((r) => r.repo)).size === 1 ? beside[0] : null);
  return kin && { ...kin, top: path, gone: true };
}

// `git worktree list --porcelain`. Git lists the main checkout first; a bare
// repo has none, and a prunable one's folder is gone.
export function parseWorktrees(out) {
  return out.split(/\n\n+/).flatMap((block, i) => {
    const lines = block.split("\n");
    const path = lines.find((l) => l.startsWith("worktree "))?.slice(9);
    if (!path || lines.some((l) => l === "bare" || l.startsWith("prunable"))) return [];
    const branch = lines.find((l) => l.startsWith("branch "))?.slice(7).replace(/^refs\/heads\//, "") ?? null;
    const head = lines.find((l) => l.startsWith("HEAD "))?.slice(5) ?? null;
    return [{ path, branch, head, main: i === 0 }];
  });
}

// The machine's projects: a repo with all its spaces, or a space outside git.
// `repos`: whereOf() -> parseLook()'s answer, absent until there is one (`pending`).
export function projectsOf(spaces, panes, repos, machine) {
  const byKey = new Map();
  let pending = false;
  for (const s of spaces) {
    if ((s.machine ?? null) !== machine) continue;
    const r = repoOf(whereOf(s, panes), repos);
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

// The projects in the order they were dragged into, `saved` being their keys. New
// ones come last, in Herdr's order.
export function ordered(projects, saved) {
  const place = (p) => (saved.includes(p.key) ? saved.indexOf(p.key) : saved.length);
  return [...projects].sort((a, b) => place(a) - place(b));
}

// The keys to save once `from` is dropped on `to`: it takes that place, and the
// rest move up or down. `keys` are the projects listed now. Those that aren't,
// closed for now or not loaded yet, keep their place for when they're back.
export function moved(saved, keys, from, to) {
  const all = [...saved, ...keys.filter((k) => !saved.includes(k))];
  const at = all.indexOf(to);
  if (from === to || at < 0 || !all.includes(from)) return all;
  const rest = all.filter((k) => k !== from);
  rest.splice(at, 0, from);
  return rest;
}

// A project's cards: one per open space, then the checkouts no space is in.
// `trees`: parseWorktrees(), null until read. The order only changes when a
// space opens, closes or moves, never with what its agents do. `linked`: git
// says it's a worktree, not the main checkout, so it can be removed.
export function cardsOf(project, trees, panes, repos) {
  const open = project.spaces.map((space) => {
    const [, folder] = JSON.parse(whereOf(space, panes));
    const at = repoOf(whereOf(space, panes), repos);
    const path = at?.top ?? folder;
    const tree = trees?.find((t) => t.path === path);
    // The terminal's branch is live; git's list is read now and then.
    const branch = firstPane(space, panes)?.branch ?? space.branch ?? tree?.branch ?? null;
    return { path, branch, tree, main: tree?.main ?? false, linked: Boolean(tree && !tree.main), gone: Boolean(at?.gone), space };
  });
  for (const c of open) c.shared = open.some((o) => o !== c && o.path === c.path);
  const rest = (trees ?? []).filter((t) => !open.some((c) => c.path === t.path)).map((t) => ({ path: t.path, branch: t.branch, tree: t, main: t.main, linked: !t.main, gone: false, space: null, shared: false }));
  return [open, rest].flatMap((list) => list.sort((a, b) => b.main - a.main));
}

// Where to go when the worktree at `path` is removed, so its project stays on
// screen: the project's other open spaces, the cards below it first, then those
// above, the nearest first. `main` is the checkout to open when there are none.
export function nextTo(cards, path) {
  const at = cards.findIndex((c) => c.path === path);
  const near = [...cards.slice(at + 1), ...cards.slice(0, Math.max(at, 0)).reverse()];
  return {
    next: near.filter((c) => c.space && c.path !== path).map((c) => c.space.id),
    main: cards.find((c) => c.main)?.path ?? null,
  };
}

// The space to show when its project is picked: the one you had open there last,
// or the first card's. Null when one of them is on screen, or none is open.
export function landOn(cards, last, shown) {
  const open = cards.filter((c) => c.space).map((c) => c.space.id);
  if (open.includes(shown)) return null;
  return open.includes(last) ? last : (open[0] ?? null);
}

// A space's agents: `lead`, the most urgent; `rows`, the lead's sub-agents, then
// each other agent with its own, `depth` deep; `status`, the most urgent of all.
// A sub-agent without a pane isn't in `listed` (agents()), so it comes from `all`
// (terminals()): there an error needs you, and done is news for its parent only.
export function crew(space, listed, all) {
  const known = new Set(listed.map((a) => a.address));
  const under = (parent, depth) => all.flatMap((t) => {
    if (t.parent !== parent || t.state !== "live" || !t.status || known.has(t.address)) return [];
    known.add(t.address);
    const status = t.status === "error" ? "blocked" : t.status === "done" ? "idle" : t.status;
    return [{ ...t, status, depth }, ...under(t.address, depth + 1)];
  });
  const [lead = null, ...others] = listed.filter((a) => a.space === space.id).sort((a, b) => rank(b.status) - rank(a.status));
  if (!lead) return { lead, rows: [], status: null };
  const rows = [...under(lead.address, 1), ...others.flatMap((a) => [{ ...a, depth: 0 }, ...under(a.address, 1)])];
  return { lead, rows, status: urgent([lead, ...rows].map((a) => a.status)) };
}

// The rows to show folded: the `max` most urgent, in the order they had. One
// row over isn't folded, as the line that says so would take its place.
export function foldRows(rows, max) {
  if (rows.length <= max + 1) return rows;
  const top = new Set([...rows].sort((a, b) => rank(b.status) - rank(a.status)).slice(0, max));
  return rows.filter((r) => top.has(r));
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
