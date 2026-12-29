// A card's right-click menu: Herdr's own space menu, with the worktree-new
// and worktree-remove popups in place of Herdr's. A worktree no space is in can
// only be opened or removed. Arrows and Enter choose, Esc closes.

import { div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { run, props, theme, openOverlay, closeOverlay } from "herdr";

export function openRemove({ machine, path, repo, project, logo, spaces, shown, next, main, merged }) {
  // Modal: a click beside it shouldn't close it halfway through. No height: it's as tall as what it says.
  openOverlay({ mod: "worktree-remove", kind: "dialog", modal: true, width: 460, props: { machine, path, repo, project, logo, spaces, shown, next, main, merged } });
}

export function openNew({ machine, repo, project, logo, branch, open }) {
  openOverlay({ mod: "worktree-new", kind: "dialog", width: 560, props: { machine, repo, project, logo, branch, open } });
}

function items(c) {
  const dialog = (action, width, height) => () => openOverlay({ mod: "worktree", kind: "dialog", width, height, props: { space: c.space, action } });
  const removal = c.linked ? [["trash", "Remove worktree", () => openRemove(c)]] : [];
  if (!c.space) return [["plus", "Open", () => run("space.new", { folder: c.path, ...(c.machine ? { machine: c.machine } : {}) })], ...removal];
  return [
    ["square-pen", "Rename", () => run("space.rename", { id: c.space })],
    ...(c.git ? [["plus", "New worktree", () => openNew(c)], ["git-branch", "Open worktree", dialog("open", 560, 480)]] : []),
    ...removal,
    ["x", "Close", () => run("space.close", { id: c.space })],
  ];
}

export function cardMenu(cx) {
  const handle = cx.focus_handle();
  handle.focus();
  const list = items(props().card);
  let at = 0;
  const choose = (i) => {
    closeOverlay(props().overlay);
    list[i][2]();
  };
  const render = () => {
    const t = theme();
    return v_flex().id("wc-menu").track_focus(handle).w_full().min_h(0).p(5).bg(t.popover).text_size(12.8)
      .on_key_down((e, cx) => {
        if (e.key === "down") at = (at + 1) % list.length;
        else if (e.key === "up") at = (at + list.length - 1) % list.length;
        else if (e.key === "enter") return choose(at);
        else if (e.key === "escape") return closeOverlay(props().overlay);
        else return;
        cx.notify();
      })
      .children(list.map(([icon, label], i) => h_flex().id(`wc-mi-${i}`).h(31).px(8).gap(9).rounded(7).items_center().cursor_pointer().text_color(t.foreground)
        .when(i === at, (el) => el.bg(t.selected)).hover((s) => s.bg(t.hover)).on_click(() => choose(i))
        .child(svg(icon === "trash" ? "mods/worktree-cards/trash.svg" : `mods/workspace-chrome/${icon}.svg`).size(14).flex_none().text_color(t.muted))
        .child(div().flex_1().child(label))));
  };
  return { render };
}
