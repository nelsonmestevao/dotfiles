// Worktree cards: the sidebar of the `worktrees` layout. One line picks a
// machine (the icon) and one of its projects (with its logo). Below it, a card
// per worktree: its branch, what its agent is doing, and whether that agent is
// working, needs you, is done or idle. Its other agents and the sub-agents they
// started have a row each: click one to look at it. Click a card to show its space,
// right-click for its menu. Worktrees no space is in come last, dimmed; a click
// opens one. The trash on a hovered card opens the worktree-remove popup, and "New
// worktree" below the cards the worktree-new one. The line follows the shown
// space, however you got there. Picking a project or a machine shows the space you
// had open there last, or its first. Drag a project in its list to move it; each
// machine keeps its own order. A card also says what its branch's pull request
// waits for, and offers to clean up once it is merged.

import { View, div, svg, image } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { spaces, machines, panes, agents, terminals, focused, run, exec, theme, shared, setAgentOrder, openOverlay, window, layout, props } from "herdr";
import { age, cardsOf, crew, doing, foldRows, landOn, lookCommand, moved, nextTo, ordered, parseLook, parseWorktrees, projectsOf, urgent, whereOf } from "./model.js";
import { logo } from "./pictures.js";
import { mergedFor, parsePulls, pullOf, pullsCommand } from "./pulls.js";
import { cardMenu, openNew, openRemove } from "./menu.js";

const I = (name) => `mods/workspace-chrome/${name}.svg`;
const LABEL = { working: "working", blocked: "needs you", done: "done", idle: "idle" };
// How often to look again, while the window is in front: for worktrees made or
// removed outside Herdr, and for folders git had no answer for.
const TREES_EVERY = 20e3;
const NO_REPO_EVERY = 60e3;
const PULLS_EVERY = 60e3;
const NO_PULLS_EVERY = 600e3; // a project gh has no answer for, like one not on GitHub
const RETRY_EVERY = 4e3; // a machine that gave no answer
const ROWS = 4; // agent rows on a card before it folds
// The same avatar colors as every mod that draws them.
const MARK = { ansi6: "#22a99a", ansi3: "#e3814f", ansi4: "#5b8def", ansi5: "#8b7cf6", ansi2: "#3fae6a", ansi1: "#d9649a" };

function find(node, id) {
  if (node?.id === id) return node;
  for (const child of node?.children ?? []) {
    const found = find(child, id);
    if (found) return found;
  }
  return null;
}

// The sidebar's rail goes by its width, as in Herdr's own sidebar mods.
const narrow = () => (find(layout(), "sidebar")?.size?.px ?? Infinity) < 160;
// The space on screen. A space's `active` flag can name another one (see tabs-mods).
const shownSpace = (all) => {
  const id = focused()?.space;
  return all.find((s) => s.id === id) ?? all.find((s) => s.active);
};
const machineName = (m) => m ?? "This computer";
const base = (path) => path.replace(/\/+$/, "").split("/").pop();

export default class WorktreeCards extends View {
  init(_props, cx) {
    // The right-click menu is a copy of this mod, with the card in its props.
    if (props()?.card) {
      this.menu = cardMenu(cx);
      return;
    }
    this.repos = {}; // whereOf() -> { repo, name, top }, null: not in git, "gone": no such folder
    this.looking = new Set(); // machines being asked
    this.asked = {}; // whereOf() -> when git was last asked
    this.trees = {}; // project key -> { list, at, sig }
    this.pulls = {}; // project key -> { found, at, sig }
    this.inside = {}; // "commit number" -> whether that merged pull request has the commit
    this.reading = new Set(); // project keys whose worktrees are being read
    this.logos = {}; // project key -> picture path, null: none
    this.machine = null;
    this.picked = JSON.parse(localStorage.getItem("picked") ?? "{}"); // machine -> project key
    this.order = JSON.parse(localStorage.getItem("order") ?? "{}"); // machine -> project keys, as dragged
    this.pressed = null; // the key of the project being dragged
    this.over = null; // and of the one it's over
    this.followed = null; // the shown space and its project, once followed
    this.landing = false; // a project or machine was picked, and its space isn't shown yet
    this.last = {}; // project key -> its space that was on screen last
    this.unfolded = new Set(); // cards showing every agent row
    this.hover = null; // the card under the pointer
    this.picking = null; // "machine" or "project": the list open under the line
    cx.timer.every(20000, (cx) => cx.notify());
    cx.timer.every(5000, (cx) => {
      if (Object.keys(this.asked).some((k) => this.repos[k] === undefined)) cx.notify();
    });
  }

  // Asks git about folders it hasn't seen, and again now and then about those
  // outside a repo. One command per machine at a time. A machine that doesn't
  // answer is asked again: silence never means "outside git".
  findRepos(wheres, cx) {
    const now = Date.now(), front = window()?.active;
    const byMachine = new Map();
    for (const k of new Set(wheres)) {
      const known = this.repos[k];
      const wait = known === undefined ? RETRY_EVERY : NO_REPO_EVERY;
      if (k in this.asked && !(now - this.asked[k] > wait && (known === undefined || (front && (known === null || known === "gone"))))) continue;
      const [on] = JSON.parse(k);
      byMachine.set(on, [...(byMachine.get(on) ?? []), k]);
    }
    for (const [on, keys] of byMachine) {
      if (this.looking.has(on)) continue;
      this.looking.add(on);
      for (const k of keys) this.asked[k] = now;
      cx.spawn(async (cx) => {
        const folders = keys.map((k) => JSON.parse(k)[1]);
        const [cmd, args] = lookCommand(folders);
        const r = await exec(cmd, args, { on }).catch(() => null);
        const found = r?.code === 0 ? parseLook(r.stdout, folders) : null;
        if (found) keys.forEach((k, i) => (this.repos[k] = found[i]));
        this.looking.delete(on);
        cx.notify();
      });
    }
  }

  // Reads the project's worktrees when its spaces change, and now and then.
  readTrees(project, cx) {
    const { key, repo, machine } = project;
    if (!repo || this.reading.has(key)) return;
    // worktree-remove sets the shared value when it removed one.
    const sig = JSON.stringify([project.spaces.map((s) => s.id), shared("worktrees.changed")]);
    const last = this.trees[key];
    if (last && last.sig === sig && !(window()?.active && Date.now() - last.at > TREES_EVERY)) return;
    this.reading.add(key);
    cx.spawn(async (cx) => {
      const r = await exec("git", ["worktree", "list", "--porcelain"], { cwd: repo, on: machine }).catch(() => ({ code: 1 }));
      // No answer: keep the list it had.
      this.trees[key] = { list: r.code === 0 ? parseWorktrees(r.stdout) : (last?.list ?? null), at: Date.now(), sig };
      this.reading.delete(key);
      cx.notify();
    });
  }

  // Asks GitHub about the project's pull requests now and then, and sooner when
  // a worktree has other commits.
  readPulls(project, cx) {
    const { key, repo, machine } = project, trees = this.trees[key]?.list;
    if (!repo || !trees || !window()?.active || this.asking === key) return;
    const sig = JSON.stringify(trees.map((t) => [t.branch, t.head]));
    const last = this.pulls[key], since = Date.now() - (last?.at ?? 0);
    if (last && since < (last.found ? (last.sig === sig ? PULLS_EVERY : RETRY_EVERY) : NO_PULLS_EVERY)) return;
    this.asking = key;
    cx.spawn(async (cx) => {
      const [cmd, args] = pullsCommand;
      const r = await exec(cmd, args, { cwd: trees[0].path, on: machine }).catch(() => ({ code: 1 }));
      const found = (r.code === 0 ? parsePulls(r.stdout) : null) ?? last?.found ?? null;
      for (const tree of found ? trees.filter((t) => !t.main) : []) {
        for (const pr of mergedFor(tree, found)) {
          const id = `${tree.head} ${pr.number}`;
          // GitHub may have more commits than this branch got. Git knows once it has them.
          if (pr.headRefOid === tree.head || this.inside[id]) continue;
          this.inside[id] = (await exec("git", ["merge-base", "--is-ancestor", tree.head, pr.headRefOid], { cwd: repo, on: machine }).catch(() => ({ code: 1 }))).code === 0;
        }
      }
      this.pulls[key] = { found, at: Date.now(), sig };
      if (this.asking === key) this.asking = null;
      cx.notify();
    });
  }

  findLogos(projects, cx) {
    const next = projects.filter((p) => p.repo && !(p.key in this.logos));
    if (!next.length) return;
    for (const p of next) this.logos[p.key] = null;
    // One after another: a machine refuses a burst of commands.
    const before = this.drawing;
    let done;
    this.drawing = new Promise((f) => (done = f));
    cx.spawn(async (cx) => {
      await before;
      for (const p of next) {
        this.logos[p.key] = await logo(p.repo, p.machine);
        if (this.logos[p.key]) cx.notify();
      }
      done();
    });
  }

  // Shows the machine and project of the shown space when that changes (a
  // click, a key, a notification). Picking another here holds until then.
  follow(all, ps) {
    const s = shownSpace(all);
    if (!s) return;
    const machine = s.machine ?? null;
    const { projects } = projectsOf([s], ps, this.repos, machine);
    if (!projects.length) {
      // Its git isn't known yet; the machine is.
      if (this.followed === null) this.machine = machine;
      return;
    }
    const mark = JSON.stringify([s.id, projects[0].key]);
    if (this.followed === mark) return;
    this.followed = mark;
    this.last[projects[0].key] = s.id;
    this.landing = false;
    this.machine = machine;
    this.pick(machine, projects[0].key);
  }

  // Shows a space of what was picked, once it's known which. `ready`: the
  // machine answers, so there is something to wait for or to show.
  land(project, cards, ready, cx) {
    if (!this.landing) return;
    if (ready && !project) return;
    // The first card is only known with git's list, which puts the main checkout first.
    if (ready && project.repo && !this.last[project.key] && !this.trees[project.key]) return;
    this.landing = false;
    const id = ready ? landOn(cards, this.last[project.key], this.shown) : null;
    if (id) cx.spawn(async () => run("space.select", { id }));
  }

  pick(machine, key) {
    const m = machine ?? "";
    if (this.picked[m] === key) return;
    this.picked[m] = key;
    localStorage.setItem("picked", JSON.stringify(this.picked));
  }

  status(t, status) {
    if (status === "working") return svg(I("spinner")).size(14).flex_none().text_color(t.working).spin(900);
    if (status === "blocked") return svg("mods/worktree-cards/question.svg").size(15).flex_none().text_color(t.blocked);
    if (status === "done") return svg(I("circle-check")).size(15).flex_none().text_color(t.done);
    if (status === "idle") return div().size(11).mx(2).flex_none().rounded(6).border(1.5).border_color(t.idle ?? t.dim);
    return div().size(15).flex_none();
  }

  // The project's logo, or its first letter where there is none.
  avatar(t, project, size) {
    const pic = this.logos[project.key];
    if (pic) return image(pic).size(size).flex_none().rounded(5);
    const color = (shared("space.colors") ?? {})[project.spaces[0].id] ?? "ansi6";
    return h_flex().size(size).flex_none().rounded(5).items_center().justify_center()
      .bg(color.startsWith("#") ? color : (MARK[color] ?? t[color]))
      .text_size(size * 0.58).font_bold().text_color("#ffffff")
      .child([...project.name][0]?.toUpperCase() ?? "?");
  }

  toggle(what) {
    return (_e, cx) => {
      this.picking = this.picking === what ? null : what;
      cx.notify();
    };
  }

  // The line on top: the machine's icon, then the project.
  line(t, project, elsewhere, empty) {
    const button = (id, what) => h_flex().id(id).h(36).px(9).gap(6).flex_none().items_center().rounded(8).border(1)
      .border_color(this.picking === what ? t.accent : t.border).bg(t.surface).cursor_pointer()
      .hover((s) => s.bg(t.hover)).on_click(this.toggle(what));
    const chevron = (what) => svg(I(this.picking === what ? "chevron-down" : "chevron-right")).size(11).flex_none().text_color(t.dim);
    return h_flex().flex_none().px(8).pt(4).pb(8).gap(6).items_center()
      .child(button("wc-machine", "machine").relative()
        .tooltip(elsewhere ? `${machineName(this.machine)}: an agent on another machine needs you` : machineName(this.machine))
        .child(svg(I(this.machine ? "server" : "monitor")).size(16).flex_none().text_color(t.foreground))
        .child(chevron("machine"))
        .when(elsewhere, (el) => el.child(div().absolute().top(4).right(4).size(7).rounded(4).bg(t.blocked))))
      .child(button("wc-project", "project").flex_1().min_w(0).gap(8)
        .when(Boolean(project), (el) => el.child(this.avatar(t, project, 20)))
        .child(div().flex_1().min_w(0).truncate().font_medium().text_color(project ? t.foreground : t.dim).child(project?.name ?? empty))
        .when(Boolean(this.machine), (el) => el.child(div().flex_none().text_size(11).text_color(t.dim).child(this.machine)))
        .child(chevron("project")));
  }

  option(t, id, on, onClick) {
    return h_flex().id(id).h(34).px(10).gap(9).flex_none().items_center().rounded(8).cursor_pointer()
      .when(on, (el) => el.bg(t.selected)).when(!on, (el) => el.hover((s) => s.bg(t.hover)))
      .on_click((_e, cx) => {
        this.picking = null;
        onClick();
        cx.notify();
      });
  }

  action(t, id, label, onClick) {
    return h_flex().id(id).h(32).px(10).gap(8).flex_none().items_center().rounded(8).text_size(12).text_color(t.dim).cursor_pointer()
      .hover((s) => s.bg(t.hover).text_color(t.foreground))
      .on_click((_e, cx) => {
        this.picking = null;
        onClick();
        cx.notify();
      })
      .child(svg(I("plus")).size(13).flex_none()).child(label);
  }

  machineList(t, all, listed) {
    return listed.map((m) => this.option(t, `wc-m-${m.name ?? "local"}`, m.name === this.machine, () => {
      this.machine = m.name;
      this.landing = true;
    })
      .child(svg(I(m.name ? "server" : "monitor")).size(15).flex_none().text_color(t.muted))
      .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(machineName(m.name)))
      .when(m.layout !== "ready", (el) => el.child(div().flex_none().text_size(11).text_color(t.dim).child(m.layout === "loading" ? "loading" : "offline")))
      .child(this.status(t, urgent(all.filter((s) => (s.machine ?? null) === m.name).map((s) => s.status)))));
  }

  move(keys, from, to) {
    const m = this.machine ?? "";
    this.order[m] = moved(this.order[m] ?? [], keys, from, to);
    localStorage.setItem("order", JSON.stringify(this.order));
  }

  letGo(cx) {
    if (this.pressed === null) return;
    this.pressed = this.over = null;
    cx.notify();
  }

  newSpace() {
    run("space.new", this.machine ? { machine: this.machine } : {});
  }

  projectList(t, projects, project) {
    const keys = projects.map((p) => p.key), from = keys.indexOf(this.pressed);
    return [
      ...projects.map((p, i) => this.option(t, `wc-p-${p.key}`, p.key === project?.key, () => {
        this.pick(this.machine, p.key);
        this.landing = true;
      }).relative()
        .when(from === i && this.over !== p.key, (el) => el.opacity(0.5))
        .when(from >= 0 && from !== i && this.over === p.key, (el) => el.child(
          div().absolute().left(0).right(0).h(2).bg(t.accent).when(from < i, (line) => line.bottom(0)).when(from > i, (line) => line.top(0))))
        .on_mouse_down("left", () => (this.pressed = this.over = p.key))
        .on_mouse_move((_e, cx) => {
          if (this.pressed === null || this.over === p.key) return;
          this.over = p.key;
          cx.notify();
        })
        // Let go where it was pressed is a click, which picks the project.
        .on_mouse_up("left", (_e, cx) => {
          if (keys.includes(this.pressed) && this.pressed !== p.key) this.move(keys, this.pressed, p.key);
          this.letGo(cx);
        })
        .child(this.avatar(t, p, 20))
        .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(p.name))
        .when(p.spaces.length > 1, (el) => el.child(div().flex_none().text_size(11).text_color(t.dim).child(String(p.spaces.length))))
        .child(this.status(t, urgent(p.spaces.map((s) => s.status))))),
      this.action(t, "wc-new-space", "New space", () => this.newSpace()),
    ];
  }

  open(c) {
    if (c.space) run("space.select", { id: c.space.id });
    else run("space.new", { folder: c.path, ...(this.machine ? { machine: this.machine } : {}) });
  }

  // What the menu and the popups need to know of a card.
  about(project, c) {
    const here = project.spaces.filter((s) => s.id === c.space?.id || this.repos[whereOf(s, panes())]?.top === c.path);
    return {
      space: c.space?.id ?? null, git: Boolean(project.repo), linked: c.linked, machine: this.machine, path: c.path,
      repo: project.repo, project: project.name, logo: this.logos[project.key] ?? null, spaces: here.map((s) => s.id),
      branch: c.branch, open: Object.fromEntries(this.cards.filter((o) => o.space).map((o) => [o.path, o.space.id])),
      shown: this.shown ?? null, ...nextTo(this.cards, c.path),
    };
  }

  programIcon(t, p, size) {
    if (!p?.icon) return null;
    return p.tint ? svg(p.icon).size(size).flex_none().text_color(t.muted) : image(p.icon).size(size).flex_none();
  }

  // The card's other agents, and the sub-agents under the one that started them.
  crewRows(t, id, rows) {
    const all = this.unfolded.has(id), shown = all ? rows : foldRows(rows, ROWS);
    const toggle = (_e, cx) => {
      cx.stop_propagation();
      all ? this.unfolded.delete(id) : this.unfolded.add(id);
      cx.notify();
    };
    const label = (a) => (a.depth ? a.name || a.template || doing(a) : doing(a)) || a.program?.name || a.address;
    return v_flex().pt(5).gap(1).border_t(1).border_color(t.border)
      .children(shown.map((a) => {
        const icon = this.programIcon(t, a.program, 12);
        return h_flex().id(`wc-a-${a.address}`).h(24).pl(4 + a.depth * 12).pr(1).gap(7).items_center().rounded(6).text_size(12)
          .hover((s) => s.bg(t.hover)).tooltip(`${label(a)}: ${LABEL[a.status] ?? a.status}`)
          .on_click((_e, cx) => {
            cx.stop_propagation();
            // A sub-agent has no pane of its own, so it opens over the tab.
            run(a.depth ? "terminal.peek" : "agent.focus", { terminal: a.address });
          })
          .when(Boolean(icon), (el) => el.child(icon))
          .child(div().flex_1().min_w(0).truncate().text_color(a.status === "idle" ? t.dim : t.muted).child(label(a)))
          .child(this.status(t, a.status));
      }))
      .when(all || shown.length < rows.length, (el) => el.child(h_flex().id(`wc-more-${id}`).h(22).pl(4).items_center().rounded(6).text_size(11.5).text_color(t.dim)
        .hover((s) => s.bg(t.hover).text_color(t.foreground)).on_click(toggle)
        .child(all ? "Show fewer" : `${rows.length - shown.length} more`)));
  }

  // The card's pull request: what it waits for, one click from its page. Once
  // it is merged, the worktree can go.
  pull(t, project, c, id, pr) {
    const color = { good: t.ansi2, bad: t.ansi1, wait: t.ansi3, merged: t.ansi5 }[pr.tone] ?? t.muted;
    return h_flex().gap(6).items_center().text_size(11.5)
      .child(h_flex().id(`wc-pr-${id}`).h(20).mx(-5).px(5).gap(6).flex_1().min_w(0).items_center().rounded(5)
        .hover((s) => s.bg(t.hover)).tooltip(`#${pr.number} ${pr.title}`)
        .on_click((_e, cx) => {
          cx.stop_propagation();
          cx.open_url(pr.url);
        })
        .child(svg(I("git-compare")).size(12).flex_none().text_color(color))
        .child(div().flex_none().text_color(t.dim).child(`#${pr.number}`))
        .child(div().min_w(0).truncate().text_color(color).child(pr.text)))
      .when(pr.merged && c.linked, (el) => el.child(div().id(`wc-clean-${id}`).h(20).px(7).flex().flex_none().items_center().rounded(5).border_1().border_color(t.input).bg(t.raised)
        .font_medium().text_color(t.foreground).hover((s) => s.bg(t.hover)).tooltip("Remove the worktree and its branch")
        .on_click((_e, cx) => {
          cx.stop_propagation();
          openRemove({ ...this.about(project, c), merged: { number: pr.number, head: c.tree.head } });
        })
        .child("Clean up")));
  }

  card(t, project, c) {
    const { lead, rows, status } = c.crew;
    const on = Boolean(c.space) && c.space.id === this.shown;
    const tab = c.space?.tabs.find((x) => x.id === lead?.tab);
    // Outside git there's no branch, and a detached checkout has only its folder.
    const name = c.branch ?? (project.repo ? `${base(c.path)} (${c.gone ? "deleted" : "detached"})` : project.name);
    const title = c.shared ? `${name} · ${c.space.name}` : name;
    const program = lead?.program;
    const when = lead ? age(lead.status === "working" ? tab?.working_since : tab?.changed_at) : "";
    const id = c.space?.id ?? c.path;
    const trash = c.linked && this.hover === id;
    const pr = pullOf(c.tree && { ...c.tree, branch: c.branch }, this.pulls[project.key]?.found, this.inside);
    return v_flex().id(`wc-${id}`).flex_none().px(11).py(9).gap(5).rounded(9).border(1).cursor_pointer()
      .border_color(on ? t.accent : t.border).bg(on ? t.selected : t.surface)
      .when(!on, (el) => el.hover((s) => s.bg(t.hover)))
      .when(!c.space && this.hover !== id, (el) => el.opacity(0.55))
      .on_hover((h, cx) => {
        if (h) this.hover = id;
        else if (this.hover === id) this.hover = null;
        cx.notify();
      })
      .tooltip(title)
      .on_click(() => this.open(c))
      .when(Boolean(c.space) || c.linked, (el) => el.on_mouse_down("right", () =>
        openOverlay({ mod: "worktree-cards", kind: "popup", width: 200, height: 260, props: { card: this.about(project, c) } })))
      .child(h_flex().gap(7).items_center()
        .child(svg(I(project.repo ? "branch" : "folder")).size(13).flex_none().text_color(t.dim))
        .child(div().flex_1().min_w(0).truncate().font_medium().text_color(t.foreground).child(title))
        .when(trash, (el) => el.child(div().id(`wc-trash-${id}`).flex_none().p(3).my(-3).rounded(5).text_color(t.dim).tooltip("Remove worktree")
          .hover((s) => s.bg(t.hover).text_color(t.ansi1))
          .on_click((_e, cx) => {
            cx.stop_propagation();
            openRemove(this.about(project, c));
          })
          .child(svg("mods/worktree-cards/trash.svg").size(13))))
        .child(this.status(t, status)))
      .when(Boolean(lead), (el) => el
        .child(div().truncate().text_size(12.5).text_color(t.muted).child(doing(lead) ?? "No task title yet"))
        .child(h_flex().gap(6).items_center().text_size(11.5).text_color(t.dim)
          .when(Boolean(program?.icon), (el) => el.child(this.programIcon(t, program, 13)))
          .child(div().min_w(0).truncate().child(program?.name ?? "Agent"))
          .child(div().flex_none().text_color(t[lead.status] ?? t.dim).child(LABEL[lead.status] ?? lead.status))
          .child(div().flex_1().child(when))))
      .when(rows.length > 0, (el) => el.child(this.crewRows(t, id, rows)))
      .when(!lead, (el) => el.child(div().text_size(12).text_color(t.dim).child(c.space ? "No agent" : "Not open")))
      .when(Boolean(pr), (el) => el.child(this.pull(t, project, c, id, pr)));
  }

  // The sidebar folded to its rail: the machine, the logo and a status per card.
  rail(t, project, cards) {
    const unfold = () => run("layout.resize", { id: "sidebar", px: shared("sidebar.width") ?? 300 });
    const cell = (id, tip, onClick) => h_flex().id(id).h(28).flex_none().items_center().justify_center().rounded(6).cursor_pointer()
      .hover((s) => s.bg(t.hover)).tooltip(tip).on_click(onClick);
    return v_flex().size_full().bg(t.chrome).px(4).pt(4).gap(3)
      .child(cell("wc-machine", machineName(this.machine), unfold).child(svg(I(this.machine ? "server" : "monitor")).size(15).text_color(t.muted)))
      .when(Boolean(project), (el) => el.child(cell("wc-project", project.name, unfold).child(this.avatar(t, project, 20))))
      .children(cards.filter((c) => c.space).map((c) => cell(`wc-${c.space.id}`, c.branch ?? c.space.name, () => this.open(c))
        .when(c.space.id === this.shown, (el) => el.bg(t.selected))
        .child(c.crew.lead ? this.status(t, c.crew.status) : svg(I("branch")).size(12).text_color(t.dim))));
  }

  render(cx) {
    if (this.menu) return this.menu.render();
    const t = theme();
    const all = spaces(), ps = panes(), listed = machines();
    this.shown = shownSpace(all)?.id;
    this.follow(all, ps);
    this.findRepos(all.filter((s) => s.id === this.shown || (s.machine ?? null) === this.machine).map((s) => whereOf(s, ps)), cx);

    const { projects: found, pending } = projectsOf(all, ps, this.repos, this.machine);
    const projects = ordered(found, this.order[this.machine ?? ""] ?? []);
    this.findLogos(projects, cx);
    // While git still answers, wait for the picked one rather than flash another.
    const project = projects.find((p) => p.key === this.picked[this.machine ?? ""]) ?? (pending ? null : projects[0]) ?? null;
    if (project) this.readTrees(project, cx);
    if (project) this.readPulls(project, cx);

    const running = agents(), every = terminals();
    const cards = project
      ? cardsOf(project, this.trees[project.key]?.list ?? null, ps, this.repos).map((c) => ({ ...c, crew: crew(c.space ?? {}, running, every) }))
      : [];
    this.cards = cards;
    setAgentOrder(cards.flatMap((c) => [c.crew.lead, ...c.crew.rows].filter(Boolean).map((a) => a.address)));
    const state = listed.find((m) => (m.name ?? null) === this.machine)?.layout;
    const loading = pending || state === "loading";
    const offline = !loading && state !== "ready";
    this.land(project, cards, loading || (!offline && Boolean(project)), cx);
    if (narrow()) return this.rail(t, project, cards);

    const elsewhere = all.some((s) => (s.machine ?? null) !== this.machine && s.status === "blocked");
    const note = (text) => div().px(10).py(8).text_size(12).text_color(t.dim).child(text);
    const body = this.picking === "machine"
      ? this.machineList(t, all, listed)
      : this.picking === "project"
        ? this.projectList(t, projects, project)
        : [
            ...(offline ? [note(`${machineName(this.machine)} is offline.`)] : []),
            ...cards.map((c) => this.card(t, project, c)),
            ...(!project && !offline ? [loading ? note("Loading…") : this.action(t, "wc-new-space", "New space", () => this.newSpace())] : []),
            ...(project?.repo && !offline ? [this.action(t, "wc-new-worktree", "New worktree", () =>
              openNew(this.about(project, cards.find((c) => c.space?.id === this.shown) ?? cards[0])))] : []),
          ];
    return v_flex().size_full().min_h(0).bg(t.chrome).text_size(13)
      .child(this.line(t, project, elsewhere, offline ? "Offline" : loading ? "Loading…" : "No projects"))
      // Let go beside the list, or outside it, moves nothing.
      .child(v_flex().id("wc-body").on_mouse_up("left", (_e, cx) => this.letGo(cx)).on_hover((h, cx) => h || this.letGo(cx))
        .flex_1().min_h(0).px(8).pb(12).gap(this.picking ? 2 : 7).overflow_y_scrollbar().children(body));
  }
}
