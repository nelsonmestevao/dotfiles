---
name: herd-clean
description: Clean up after merged work on every machine. Ends the hc sessions of merged branches, closes their tabs, removes their worktrees and local branches, ends agents whose folder is gone and helpers done long ago, and brings main up to date. Runs only when the user types /herd-clean.
argument-hint: "[--dry-run]"
disable-model-invocation: true
allowed-tools: Bash(herd --clean:*), Bash(hc machine ls:*), Bash(hc exec:*)
---

# Clean up merged work

`herd --clean` decides what is merged and does the removing. Your part is to run it on each machine and report. Typing `/herd-clean` is the user's yes, so don't ask again.

## 1. Run it

List the other machines with `hc machine ls --json`. Then run herd here and on every machine whose `state` is `connected`, all in the same turn:

```sh
herd --clean
hc exec --on <machine> --timeout 600 herd --clean
```

Give each call a timeout of 10 minutes. If the user passed `--dry-run`, add it to every command: it only lists what would go.

If a machine has no `herd`, or prints herd's usage because its version is too old for `--clean`, skip it and say so. It needs a rebuild of the dotfiles.

## 2. Report

Give one short table for each machine that had something: the project, the branch, and "removed" or "kept" with the reason. Below it, the terminals that were left over and why each was ended. Then list the machines you skipped and anything that failed, with its error. If there was nothing to clean, one line is enough.

## Rules

- Don't remove by hand what herd kept: no `git worktree remove`, `git branch -D`, `hc kill` or `herd --done --force`. The reason it gives is work that could be lost, or an agent still busy. Tell the user, and let them choose.
- Branches on GitHub stay. herd deletes local ones only.
- If herd kept the worktree you run in, say that it goes the next time `/herd-clean` runs from somewhere else.
