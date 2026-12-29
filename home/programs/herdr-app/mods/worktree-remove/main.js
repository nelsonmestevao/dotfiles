// The "Remove worktree" popup of the worktree-cards mod. It looks first and
// says what would be lost: uncommitted files, commits no branch or remote has,
// submodules' commits. With nothing to lose, Enter removes the worktree; else
// only a click on the red button does. It looks again right before removing,
// and closes the spaces there only if nothing new turned up. The branch stays
// unless you tick its box. When the shown space
// goes, it shows another of the project first. Props: { machine, path, repo,
// project, logo, spaces, shown, next, main, merged }, where `merged` has the
// number of the pull request that has all of `head`, the worktree's commit.

import { View, div, svg, image } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, props, closeOverlay, theme, spaces, agents, terminals, run, notify, setShared } from "herdr";
import { afterwards, busyAgents, inspect, losses, remove, riskier } from "./plan.js";

const I = (name) => `mods/workspace-chrome/${name}.svg`;
const SHOWN = 5; // files listed before "and N more"
// The same as ~ on another machine, whose home isn't known here.
const tilde = (path) => path.replace(/^\/(home|Users)\/[^/]+(?=\/|$)/, "~");
const many = (n, one) => `${n} ${one}${n === 1 ? "" : "s"}`;
const message = (e) => String(e?.message ?? e);

function ago(ms) {
  const m = Math.floor((Date.now() - ms) / 60e3);
  if (m < 1) return "just now";
  if (m < 60) return `${m}m ago`;
  return m < 1440 ? `${Math.floor(m / 60)}h ago` : `${Math.floor(m / 1440)}d ago`;
}

export default class WorktreeRemove extends View {
  init(_props, cx) {
    this.handle = cx.focus_handle();
    this.handle.focus();
    this.found = null; // what inspect() saw
    this.deleteBranch = Boolean(props()?.merged); // a merged branch is done
    this.busy = false;
    this.error = null;
    this.look(cx);
  }

  git() {
    const on = props().machine;
    return async (cwd, args) => {
      const r = await exec("git", args, { cwd, on });
      return { ok: r.code === 0, out: r.stdout ?? "", err: (r.stderr ?? "").trim() };
    };
  }

  look(cx) {
    const p = props();
    if (!p?.path) return;
    this.error = null;
    cx.spawn(async (cx) => {
      try {
        this.found = await inspect(this.git(), p.path, p.repo, p.merged?.head);
      } catch (e) {
        this.error = message(e);
      }
      cx.notify();
    });
  }

  // The spaces in the worktree that are still open, and their busy agents.
  inside() {
    const ids = new Set(props()?.spaces ?? []);
    return {
      open: spaces().filter((s) => ids.has(s.id)),
      busy: busyAgents(ids, agents(), terminals()),
    };
  }

  close() {
    if (!this.busy) closeOverlay(props().overlay);
  }

  go(cx) {
    if (this.busy || !this.found || this.found.locked !== null) return;
    this.busy = true;
    this.error = null;
    cx.notify();
    cx.spawn(async (cx) => {
      const p = props(), git = this.git();
      try {
        const now = await inspect(git, p.path, p.repo, p.merged?.head);
        const worse = riskier(this.found, now, this.deleteBranch);
        this.found = now;
        if (worse) throw new Error("Something changed since you opened this. Look again before you remove it.");
        // Terminals first, so nothing writes in the folder while git deletes it.
        const open = this.inside().open;
        // Before they close, or Herdr would show a space of another project.
        const then = afterwards(p, open.map((s) => s.id), spaces().map((s) => s.id));
        if (then) run(...then);
        for (const s of open) run("space.close", { id: s.id, confirmed: true });
        const kept = await remove(git, p.path, p.repo, now, this.deleteBranch);
        const name = now.branch ?? tilde(p.path);
        const body = kept ? `The branch is still there: ${kept}` : !now.branch ? undefined : this.deleteBranch ? "The branch is gone too." : "The branch is still there.";
        notify({ title: `Removed ${name}`, body, level: kept ? "warning" : "success" });
        // The cards read git's list again when this changes.
        setShared("worktrees.changed", Date.now());
        this.busy = false;
        this.close();
      } catch (e) {
        this.busy = false;
        this.error = message(e);
        cx.notify();
      }
    });
  }

  // One thing to know, with an icon in its color.
  line(icon, color, text) {
    return h_flex().gap(9).items_center()
      .child(svg(icon).size(15).flex_none().text_color(color))
      .child(div().flex_1().min_w(0).child(text));
  }

  fileList(t, files) {
    const color = (state) => (state === "D" ? t.ansi1 : state === "?" || state === "A" ? t.ansi2 : t.ansi3);
    return v_flex().ml(24).px(10).py(7).gap(3).rounded(7).bg(t.background).text_size(12)
      .children(files.slice(0, SHOWN).map((f) => h_flex().gap(9).items_center()
        .child(div().w(10).flex_none().font_semibold().text_color(color(f.state)).child(f.state))
        .child(div().flex_1().min_w(0).truncate().text_color(t.muted).child(f.path))))
      .when(files.length > SHOWN, (el) => el.child(div().text_color(t.dim).child(`and ${files.length - SHOWN} more`)));
  }

  facts(t, f, lost, { open, busy }) {
    const alert = "mods/worktree-remove/alert.svg", red = t.ansi1, amber = t.ansi3;
    const gone = this.deleteBranch || !f.branch ? f.only : 0;
    const kept = f.unpushed - gone;
    const merged = props().merged;
    return [
      ...(merged && f.merged ? [this.line(I("circle-check"), t.ansi5, `Pull request #${merged.number} is merged`)] : []),
      ...(f.locked !== null ? [this.line(alert, red, `Git has this worktree locked${f.locked ? `: ${f.locked}` : ""}. Unlock it first.`)] : []),
      ...(f.files.length ? [this.line(alert, red, `${many(f.files.length, "file")} with uncommitted changes will be lost`), this.fileList(t, f.files)] : []),
      ...(gone ? [this.line(alert, red, `${many(gone, "commit")} on no other branch or remote will be lost`)] : []),
      ...(f.unpushedSubmodules.length ? [this.line(alert, red, `Unpushed commits will be lost in ${f.unpushedSubmodules.join(", ")}`)] : []),
      ...(f.branch && !this.deleteBranch && kept > 0 ? [this.line(I("git-branch"), amber, `${many(kept, "commit")} not pushed. The branch keeps ${kept === 1 ? "it" : "them"}.`)] : []),
      ...busy.map((a) => this.line(I("terminal"), amber, `${a.name || a.program?.name || "An agent"} ${a.status === "working" ? "is still working" : "is waiting for you"} here`)),
      ...(!lost.length && !f.unpushed && !f.merged && f.locked === null ? [this.line(I("circle-check"), t.ansi2, f.only ? "Everything is committed" : "Everything is committed and safe elsewhere")] : []),
      div().text_size(12).text_color(t.dim).child(`Deletes the folder, ignored files too${open.length ? `, and closes ${open.length === 1 ? "its space" : `its ${open.length} spaces`}` : ""}.`),
    ];
  }

  checkbox(t, f) {
    const on = this.deleteBranch;
    return h_flex().id("wr-branch").gap(9).items_center().cursor_pointer().text_color(t.foreground)
      .on_click((_e, cx) => {
        if (this.busy) return;
        this.deleteBranch = !on;
        cx.notify();
      })
      .child(h_flex().size(16).flex_none().rounded(4).border(1).items_center().justify_center().border_color(on ? t.accent : t.input)
        .when(on, (el) => el.bg(t.accent).child(svg(I("check")).size(11).text_color(t.accent_foreground))))
      .child(div().flex_none().child("Also delete the branch"))
      .child(div().flex_1().min_w(0).truncate().text_color(t.dim).child(f.branch));
  }

  render() {
    const t = theme(), p = props() ?? {}, f = this.found;
    const lost = f ? losses(f, this.deleteBranch) : [];
    const inside = this.inside();
    const ready = Boolean(f) && f.locked === null && !this.busy;
    const safe = ready && !lost.length && !inside.busy.length;
    const label = this.busy ? "Removing…" : lost.length ? `Remove and lose ${lost.join(", ")}` : inside.busy.length ? `Stop ${inside.busy.length === 1 ? "the agent" : `${inside.busy.length} agents`} and remove` : "Remove";
    const [bg, fg] = lost.length ? [t.ansi1, t.background] : [t.solid, t.solid_foreground];
    const button = (id) => h_flex().id(id).h(32).px(14).gap(8).flex_none().items_center().rounded(8).border(1).text_size(12.5).font_medium();
    return v_flex().id("worktree-remove").track_focus(this.handle).w_full().p(18).gap(14).bg(t.popover).text_size(13).text_color(t.foreground)
      .on_key_down((e, cx) => {
        if (e.key === "escape") this.close();
        else if (e.key === "enter") safe && this.go(cx);
        else return;
        cx.stop_propagation();
      })
      .child(h_flex().gap(12).items_center()
        .child(p.logo
          ? image(p.logo).size(34).flex_none().rounded(8)
          : h_flex().size(34).flex_none().rounded(8).bg(t.raised).items_center().justify_center().child(svg("mods/worktree-remove/trash.svg").size(17).text_color(t.muted)))
        .child(v_flex().flex_1().min_w(0).gap(1)
          .child(div().text_size(15).font_semibold().child("Remove worktree"))
          .child(div().truncate().text_size(12).text_color(t.dim).child([p.project, p.machine].filter(Boolean).join(" · "))))
        .child(div().flex_none().self_start().text_size(11).text_color(t.dim).child("Esc")))
      .child(v_flex().px(12).py(10).gap(4).rounded(9).border(1).border_color(t.border).bg(t.surface)
        .child(h_flex().gap(8).items_center()
          .child(svg(I("git-branch")).size(14).flex_none().text_color(t.muted))
          .child(div().flex_1().min_w(0).truncate().font_semibold().child(f ? (f.branch ?? "No branch (detached)") : (p.path ?? "").split("/").pop())))
        .child(div().truncate().text_size(12).text_color(t.dim).child(tilde(p.path ?? "")))
        .when(Boolean(f), (el) => el.child(div().truncate().text_size(12).text_color(t.muted).child(`Last commit ${ago(f.at)} · ${f.subject}`))))
      .when(!f && !this.error, (el) => el.child(h_flex().gap(9).items_center().text_color(t.dim)
        .child(svg(I("spinner")).size(14).flex_none().spin(900)).child("Checking what would be lost…")))
      .when(Boolean(f), (el) => el.child(v_flex().gap(8).children(this.facts(t, f, lost, inside))))
      .when(Boolean(f?.branch), (el) => el.child(this.checkbox(t, f)))
      .when(Boolean(this.error), (el) => el.child(div().px(12).py(9).rounded(8).bg(`${t.ansi1}1f`).text_size(12.5).text_color(t.ansi1).child(this.error)))
      .child(h_flex().pt(2).gap(8).justify_end().items_center()
        .child(button("wr-cancel").border_color(t.input).bg(t.raised).when(this.busy, (el) => el.opacity(0.5)).when(!this.busy, (el) => el.cursor_pointer().hover((s) => s.opacity(0.88)))
          .on_click(() => this.close()).child("Cancel"))
        .when(!f && Boolean(this.error), (el) => el.child(button("wr-retry").border_color(t.input).bg(t.raised).cursor_pointer().hover((s) => s.opacity(0.88))
          .on_click((_e, cx) => {
            this.look(cx);
            cx.notify();
          }).child("Try again")))
        .child(button("wr-go").border_color(bg).bg(bg).text_color(fg).when(!ready, (el) => el.opacity(0.55)).when(ready, (el) => el.cursor_pointer().hover((s) => s.opacity(0.88)))
          .on_click((_e, cx) => ready && this.go(cx))
          .when(this.busy, (el) => el.child(svg(I("spinner")).size(13).flex_none().spin(900)))
          .child(label)
          .when(safe, (el) => el.child(div().opacity(0.6).child("↵")))));
  }
}
