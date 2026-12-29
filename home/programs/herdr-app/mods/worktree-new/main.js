// The "New worktree" card of the worktree-cards mod, made like Herdr's Add a
// machine. Type a name for a new branch, or pick one that exists: each has its
// own button, and a branch that is checked out already opens where it is. The
// list shows at once and catches up when the fetch is done. Arrows and Enter
// work too. It can start an agent there with a task, or just a shell; it keeps
// your last choice. Props: { machine, repo, project, logo, branch, open }, where `branch`
// is the one of the card it came from and `open` has the space of each folder.

import { View, div, svg, image } from "gpui-kit";
import { v_flex, h_flex, InputState, Input, Textarea, TextareaState, Scrollbar, v_virtual_list, VirtualListScrollHandle } from "gpui-base";
import { exec, home, props, closeOverlay, theme, run, setShared, spaces } from "herdr";
import { AGENTS, add, look, opening, rowsFor } from "./plan.js";

const I = (name) => `mods/workspace-chrome/${name}.svg`;
const ROW = 40;
const SHOWN = 6; // rows before the list scrolls
const message = (e) => String(e?.message ?? e);

function ago(ms) {
  const m = Math.floor((Date.now() - ms) / 60e3);
  if (m < 60) return `${Math.max(1, m)}m`;
  return m < 1440 ? `${Math.floor(m / 60)}h` : m < 86400 ? `${Math.floor(m / 1440)}d` : `${Math.floor(m / 43200)}mo`;
}

export default class WorktreeNew extends View {
  init(_props, cx) {
    this.p = props() ?? {};
    this.found = null; // what look() saw
    this.base = null; // where a new branch starts
    this.text = "";
    this.picked = null; // the key of the row the arrows are on
    this.busy = null; // the key of the row being added
    this.done = false;
    this.error = null; // { key, text }
    this.fetching = null; // the fetch, while it runs
    this.stale = false; // it failed
    this.scroll = VirtualListScrollHandle.new();
    this.handle = cx.focus_handle();
    this.input = InputState.new({ placeholder: "Name a new branch, or find one" });
    this.input.on("change", (_e, cx) => {
      this.text = this.input.value();
      this.picked = this.error = null;
      this.scroll.scroll_to_item(0);
      cx.notify();
    });
    this.input.on("submit", (_e, cx) => this.go(this.current(), cx));
    this.focused = true;
    this.input.on("focus", (_e, cx) => { this.focused = true; cx.notify(); });
    this.input.on("blur", (_e, cx) => { this.focused = false; cx.notify(); });
    this.input.focus();
    cx.timer.after(600, () => this.input.focus());
    this.agents = []; // those installed there
    this.agent = localStorage.getItem("agent") ?? "none";
    this.writing = false; // the keyboard is in the task
    this.task = TextareaState.new({ placeholder: "What should it do? You can leave this empty", rows: 3 });
    this.task.on("submit", (_e, cx) => this.go(this.current(), cx));
    this.task.on("focus", (_e, cx) => { this.writing = true; cx.notify(); });
    this.task.on("blur", (_e, cx) => { this.writing = false; cx.notify(); });
    if (this.p.repo) cx.spawn(async (cx) => this.load(cx));
    cx.spawn(async (cx) => this.findAgents(cx));
  }

  async git(cwd, args) {
    const r = await exec("git", args, { cwd, on: this.p.machine });
    return { ok: r.code === 0, out: r.stdout ?? "", err: (r.stderr ?? "").trim() };
  }

  async read() {
    this.found = await look((cwd, args) => this.git(cwd, args), this.p.repo);
    if (!this.bases().includes(this.base)) this.base = this.bases()[0] ?? null;
  }

  async load(cx) {
    try {
      await this.read();
      if (this.found.remote) {
        // Nobody can answer a password prompt here, so ssh must not ask.
        this.fetching = exec("sh", ["-c", 'GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes" exec git fetch --quiet "$1"', "sh", this.found.remote], { cwd: this.p.repo, on: this.p.machine })
          .then((r) => r.code === 0, () => false);
        cx.notify();
        this.stale = !(await this.fetching);
        this.fetching = null;
        await this.read();
      }
    } catch (e) {
      this.fetching = null;
      this.error = { key: null, text: message(e) };
    }
    cx.notify();
  }

  async findAgents(cx) {
    const r = await exec("sh", ["-c", 'for a; do command -v "$a" >/dev/null && echo "$a"; done; true', "sh", ...AGENTS.map((a) => a.key)], { on: this.p.machine }).catch(() => null);
    const there = (r?.stdout ?? "").split("\n");
    this.agents = AGENTS.filter((a) => there.includes(a.key));
    cx.notify();
  }

  // The agent to start, or null for just a shell.
  starts() {
    return this.agents.find((a) => a.key === this.agent) ?? null;
  }

  // The branches a new one can start from: the default one, and the card's own.
  bases() {
    return [...new Set([this.found?.base, this.p.branch].filter(Boolean))];
  }

  rows() {
    return rowsFor(this.found?.branches ?? [], this.text);
  }

  // The row Enter goes for: the one the arrows are on, else the first one that
  // fits what's typed. With nothing typed or picked, none.
  current() {
    const rows = this.rows();
    return rows.find((r) => r.key === this.picked) ?? (this.text.trim() ? rows[0] : null) ?? null;
  }

  close() {
    closeOverlay(this.p.overlay);
  }

  show(path, fresh) {
    const { machine, open } = this.p;
    const id = open?.[path], space = id && spaces().some((s) => s.id === id) ? id : null;
    const agent = this.starts(), task = agent ? this.task.value().trim() : "";
    const [command, args] = opening({ path, machine, space, agent, task, fresh });
    if (command === "tab.new") run("space.select", { id: space });
    run(command, args);
    this.done = true;
    this.close();
  }

  go(row, cx) {
    if (!row || !this.found || this.busy || this.done) return;
    if (row.path) return this.show(row.path, false);
    this.busy = row.key;
    this.error = null;
    cx.notify();
    cx.spawn(async (cx) => {
      try {
        const { machine, repo, project } = this.p;
        // A new branch should start from the latest, not from the last fetch.
        if (row.fresh) await this.fetching;
        const at = machine ? (await exec("sh", ["-c", 'printf %s "$HOME"'], { on: machine })).stdout.trim() : home();
        if (!at) throw new Error(`Couldn't find the home folder on ${machine}.`);
        const path = await add((cwd, args) => this.git(cwd, args), repo, `${at}/.herdr/worktrees`, project, row, this.base);
        setShared("worktrees.changed", Date.now()); // the cards read git's list again
        this.show(path, true);
      } catch (e) {
        this.error = { key: row.key, text: message(e) };
      }
      this.busy = null;
      cx.notify();
    });
  }

  key(e, cx) {
    if (e.key === "escape") this.close();
    else if (this.writing && !(e.key === "enter" && (e.modifiers?.control || e.modifiers?.platform))) return;
    else if (e.key === "enter") this.go(this.current(), cx);
    else if (e.key === "down" || e.key === "up") {
      const rows = this.rows();
      if (!rows.length) return;
      const at = rows.indexOf(rows.find((r) => r.key === this.current()?.key));
      const next = e.key === "down" ? (at + 1) % rows.length : (at <= 0 ? rows.length : at) - 1;
      this.picked = rows[next].key;
      this.scroll.scroll_to_item(next); // moves only when the row is out of view
      cx.notify();
    } else return;
    cx.stop_propagation();
  }

  right(t, row) {
    if (this.busy === row.key) {
      return h_flex().flex_none().gap(6).items_center().text_size(12).text_color(t.muted)
        .child(svg(I("spinner")).size(12).text_color(t.working).spin(900)).child(row.fresh ? "Creating" : "Adding");
    }
    return div().id(`wn-go-${row.key}`).flex_none().px(10).h(26).flex().items_center().rounded(7).border_1().border_color(t.input).bg(t.raised)
      .text_size(12).font_medium().text_color(t.foreground).hover((s) => s.bg(t.hover))
      .child(row.fresh ? "Create" : row.path ? "Open" : "Add");
  }

  row(t, row, on) {
    const about = row.fresh ? `from ${this.base ?? "here"}` : [ago(row.at), row.subject].filter(Boolean).join(" · ");
    const tag = row.path ? "checked out" : row.remote;
    return h_flex().id(`wn-row-${row.key}`).w_full().h(ROW).px(10).gap(10).items_center().rounded(8)
      .when(on, (el) => el.bg(t.selected)).when(!on, (el) => el.hover((s) => s.bg(t.hover)))
      .when(Boolean(this.busy) && this.busy !== row.key, (el) => el.opacity(0.5))
      .when(!this.busy, (el) => el.cursor_pointer())
      .tooltip(row.fresh ? `New branch ${row.name}` : `${row.name}\n${row.subject}`)
      .child(svg(I(row.fresh ? "plus" : "git-branch")).size(15).flex_none().text_color(row.fresh ? t.ansi2 : t.muted))
      .child(div().min_w(0).max_w(260).truncate().text_size(13).text_color(t.foreground).child(row.name))
      .child(div().flex_1().min_w(0).truncate().text_size(12).text_color(t.dim).child(about))
      .when(Boolean(tag), (el) => el.child(div().flex_none().text_size(11).text_color(row.path ? t.accent : t.dim).child(tag)))
      .child(this.right(t, row));
  }

  // As tall as every branch and a new one need, so it doesn't jump as you type.
  height() {
    return ROW * (this.found ? Math.min(SHOWN, this.found.branches.length + 1) : SHOWN);
  }

  list(t, rows) {
    const current = this.current()?.key;
    return div().relative().h(this.height())
      .child(v_virtual_list("wn-list", rows.length, ROW, (i) => rows[i].key, (range) =>
        rows.slice(range.start, range.end).map((r) => this.row(t, r, r.key === current))).size_full().track_scroll(this.scroll)
        // A row can't have a handler of its own here.
        .on_item_click((key, cx) => this.go(this.rows().find((r) => r.key === key), cx)))
      .child(Scrollbar.vertical("wn-list").absolute().inset_0());
  }

  // A line of choices, one click to change.
  choices(t, id, label, options, chosen, icon, choose) {
    return h_flex().pt(10).gap(6).items_center().text_size(12).text_color(t.dim)
      .child(div().w(108).flex_none().child(label))
      .children(options.map(([key, name]) => {
        const on = key === chosen;
        return h_flex().id(`${id}-${key}`).h(24).px(8).gap(5).min_w(0).items_center().rounded(6).border_1().cursor_pointer()
          .border_color(on ? t.accent : t.border).text_color(on ? t.foreground : t.muted)
          .when(on, (el) => el.bg(t.selected)).when(!on, (el) => el.hover((s) => s.bg(t.hover)))
          .on_click((_e, cx) => {
            if (this.busy) return;
            choose(key);
            cx.notify();
          })
          .child(svg(I(icon)).size(12).flex_none())
          .child(div().min_w(0).truncate().child(name));
      }));
  }

  // What starts in the new space: a shell, or an agent and its first message.
  start(t) {
    const agent = this.starts();
    return v_flex()
      .child(this.choices(t, "wn-agent", "Start with", [["none", "Just a shell"], ...this.agents.map((a) => [a.key, a.name])], agent?.key ?? "none", "terminal", (key) => {
        this.agent = key;
        localStorage.setItem("agent", key);
        if (key === "none") this.input.focus();
        else this.task.focus();
      }))
      .when(Boolean(agent), (el) => el.child(Textarea.new(this.task).mt(10).h(76).px(10).py(7).rounded(8).border_1()
        .border_color(this.writing ? t.accent : t.input).bg(t.background).text_size(13).text_color(t.foreground))
        .child(div().pt(5).text_size(11).text_color(t.dim).child(this.current()?.path
          ? "This branch is checked out already: write a task to start the agent there in a new tab"
          : "Ctrl+Enter when you're done")));
  }

  render() {
    const t = theme(), p = this.p, rows = this.rows(), current = this.current();
    const ready = Boolean(current) && !this.busy;
    return v_flex().id("worktree-new").track_focus(this.handle).w_full().min_h(0).p(18).bg(t.popover).text_size(13).text_color(t.foreground)
      .on_key_down((e, cx) => this.key(e, cx))
      .child(h_flex().gap(12).items_center()
        .child(p.logo
          ? image(p.logo).size(34).flex_none().rounded(8)
          : h_flex().size(34).flex_none().rounded(8).bg(t.raised).items_center().justify_center().child(svg(I("git-branch")).size(17).text_color(t.muted)))
        .child(v_flex().flex_1().min_w(0).gap(1)
          .child(div().text_size(15).font_semibold().child("New worktree"))
          .child(div().truncate().text_size(12).text_color(t.dim).child([p.project, p.machine].filter(Boolean).join(" · "))))
        .child(div().flex_none().self_start().text_size(11).text_color(t.dim).child("Esc")))
      .child(h_flex().pt(14).gap(8)
        .child(Input.new(this.input).flex_1().h(34).px(10).gap(6).items_center().rounded(8).border_1()
          .border_color(this.focused ? t.accent : t.input).bg(t.background).text_size(13).text_color(t.foreground))
        .child(div().id("wn-go").h(34).px(14).flex().flex_none().items_center().rounded(8).bg(t.solid).text_color(t.solid_foreground).text_size(12.5).font_medium()
          .when(!ready, (el) => el.opacity(0.4)).when(ready, (el) => el.cursor_pointer().hover((s) => s.opacity(0.88)))
          .on_click((_e, cx) => this.go(this.current(), cx))
          .child(!current || current.fresh ? "Create" : current.path ? "Open" : "Add")))
      .when(this.bases().length > 0, (el) => el.child(this.choices(t, "wn-base", "New branch from", this.bases().map((b) => [b, b]), this.base, "git-branch", (b) => (this.base = b))))
      .when(this.agents.length > 0, (el) => el.child(this.start(t)))
      .when(Boolean(this.error), (el) => el.child(div().mt(12).px(12).py(9).rounded(8).bg(`${t.ansi1}1f`).text_size(12.5).text_color(t.ansi1).child(this.error?.text)))
      .child(h_flex().pt(16).pb(6).items_center().text_size(11.5).text_color(t.dim)
        .child(div().flex_1().font_medium().child(this.text.trim() ? "Matches" : "Or pick a branch"))
        .when(Boolean(this.fetching), (el) => el.child(h_flex().gap(6).items_center().child(svg(I("spinner")).size(11).spin(900)).child("Fetching")))
        .when(this.stale, (el) => el.child("Couldn't fetch: as of the last time")))
      .child(this.found ? this.list(t, rows) : h_flex().h(this.height()).px(10).gap(8).items_start().pt(10).text_size(12.5).text_color(t.dim)
        .when(!this.error, (el) => el.child(svg(I("spinner")).size(13).spin(900)).child("Reading the branches…")));
  }
}
