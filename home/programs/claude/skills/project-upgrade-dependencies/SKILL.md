---
name: project-upgrade-dependencies
description: Use when asked to upgrade, update or bump a project's dependencies, programming languages, runtimes, toolchain, Docker images or flake inputs, whether all of them or named packages, or to clear a security advisory from an audit such as `mix hex.audit`, `bun audit` or `npm audit`.
argument-hint: "[package ...] (default: languages, packages and project tools)"
---

# Upgrade a project's dependencies

One branch, one pull request, and one commit for each language set, package manager and project tool. Each commit passes the project's checks and holds its own changelog and the fixes that upgrade needed.

Being asked to run this skill is the user's yes to commit, push this branch and open the pull request. It is not a yes to merge, deploy or change production.

## Rules

1. **Start green, stay green.** Every commit passes the setup, the checks and the tests.
2. **A fix goes in the commit of the upgrade that needed it,** and that commit's message explains it.
3. **Check every change that reaches the project's code.** Find where the code uses it, and run something that shows it still works. "Tests pass" is not a check of a behavior no test covers.
4. **Versions that must match move in one commit,** even when two package managers hold them, like the `playwright` package and the browsers from nixpkgs. Put them in the commit of the one that leads.
5. **Ask before anything that might affect production** (step 4).
6. **Never weaken a check to get it green.** Skipping a test, silencing a warning, ignoring an advisory, lowering a threshold or dropping a CI step needs the user's yes.

Ask with the question tool, and say what each choice costs. While an answer is pending, go on with the parts that don't depend on it.

## Before you start: the project's own rules

Read `AGENTS.md`, `CLAUDE.md` and the README. Look for upgrade notes, such as `docs/dependencies.md`: they name the packages held back, the versions that must move together, and the commands to use. Project rules win over this skill on commands, commit style, writing style and the pull request's base branch.

**With package names or an advisory as the argument,** do steps 1, 3 and 5 for those packages only. Move a language or a tool only if the package needs it.

## 1. Worktree, setup and a green start

Run this from the project's checkout:

```sh
git fetch origin
git worktree list
git branch -a | grep -iE 'upgrade|update|deps|dependenc|renovate|dependabot'
gh pr list
gh run list --branch <default branch> --limit 5
```

If another branch, worktree or pull request already holds an upgrade, ask whether to go on with it or start again. `herd` reuses `ne/upgrade-project-dependencies` if it exists, old commits included.

```sh
git config --get-all herd.setup      # note these: --setup runs instead of them
herd ne/upgrade-project-dependencies --setup 'direnv allow .'
git worktree list                    # the new worktree's path
```

`herd` makes the worktree from the remote's default branch, opens its Herdr space, and returns at once. If the project's base branch is another one, check that the new branch starts from it. Work in the new worktree from here on, never in the checkout you started from.

Then, in the worktree:

1. Run every command through `direnv exec .`, because your shell does not load the project's environment by itself. If direnv says the `.envrc` is blocked, run `direnv allow .` there.
2. Run the setup: the `herd.setup` commands you noted, then the project's setup script (`mix setup`, `bin/setup`, or what the README says). A new worktree lacks the files git ignores, such as `.env.dev`: see what the main checkout has, without printing secrets. Check what the setup shares with other worktrees, such as a database name, a port or a container, and give this one its own. Never recreate a container other worktrees use.
3. Run the full checks: the project's CI command, or each step of its CI workflow, and the end-to-end tests. Save the warnings, so you can tell new ones from old ones.

**If it fails before you changed anything,** find out why. When an upgrade is the fix, such as a new advisory, make that upgrade the first commit, before the languages, and say so in the pull request. For anything else, tell the user before you go on. Look at the last CI runs of the default branch too: files left over on your machine can hide a failure that CI has.

## 2. Programming languages: one commit

1. **Find the versions.** Look in `.tool-versions`, `flake.nix`, `mise.toml` and files such as `.nvmrc`. Search the repo for each version number: Dockerfiles, CI workflows and the README often repeat it, and all of them move together.
2. **Find the newest stable version** on the language's own release page. Your memory is out of date. Take the highest version, not the most recent release: an older line can get a patch after it.
3. **Check that the project can use it.**
   - The languages support each other, like Elixir and its Erlang/OTP version.
   - The source has it. With Nix, that is the flake input that provides it, which may have to move first (`nix flake update <input>`). With Docker, the image tag exists.
   - The main frameworks support it.
4. **Move it, and build from scratch,** so the compiler shows every warning, not only those of changed files. For Elixir that is `mix compile --force`. Then run the full checks.
5. **Fix each new warning and error in the project's code.** A warning from inside a dependency is not yours to patch: note it, and look again after step 3.
6. **Commit.**

If a new language version needs a newer package, move that one package in this commit and say why. If the project can't use the newest version, take the newest it can, and record what blocks the rest.

If every language is on its newest version, make no commit, and say so in one line of the pull request. The same goes for steps 3 and 4.

## 3. Packages: one commit for each package manager

List every manifest and lock file in the repo (`mix.lock`, `bun.lock`, `package-lock.json`, `Cargo.lock`, `uv.lock`, `go.sum`, `Gemfile.lock`, `flake.lock`, `.github/workflows/*.yml`), and the versions written by hand, such as nix-direnv in `.envrc` and copied files in `vendor/`. Each package manager gets its own commit. For a project with a `mix.exs`, read [references/elixir.md](references/elixir.md) first: it has the commands and a script that collects the changelogs.

For flake inputs, run `nix flake update <input>`, one input at a time, and compare the old and new version of each tool the dev shell gives. For GitHub Actions, compare each `uses:` version with the action's releases.

For each package manager:

1. **List what is out of date,** and read the notes on held-back packages. If what a package waits for has happened, it moves now.
2. **Upgrade everything its version range allows.** Use the tool's own upgrade command, one that also runs code migrations if there is one. Run the checks.
3. **Then take the versions outside the range, one at a time,** so a failure points at one package.
4. **Read the changelog of every version in between,** not only the newest. A package that moved eight versions has eight sets of notes. Sort each entry:

   | Kind | What you do |
   |---|---|
   | Breaking change, removed or renamed API, new default, deprecation | Search for every use. Change the code, or show that nothing uses it. |
   | Changed behavior or a bug fix in something the project uses | See a test run it, or run it by hand. Write down what you saw. |
   | Security fix | Say whether the project was exposed. Link the advisory. |
   | Anything else | No check. |

5. **Fix the new warnings and errors.** Read every file a migration changed, until you can say why it changed.
6. **Run the full checks, then commit.**

**When a check fails,** see whether it failed at the start too. Then find the package. If the error doesn't name it, make a throwaway worktree at the last good commit and upgrade half of the packages there. Fix the code the way that package's notes say. If the fix is large, leave that package at its old version, upgrade the rest, and record it as held back.

**Ask before you accept** a new database migration, a change in what a user of the app can do or see, or a fix in sign-in, permissions or data separation between customers. Do the work and the tests first, so the user has a diff to decide on.

## 4. Project tools and services: one commit for each

Look at what else the project runs on:

- `Dockerfile` base images, and the images in compose files;
- databases, caches, queues, search and file storage, and the clients that talk to them (`psql`, drivers, extensions);
- deploy configuration, such as Kamal, Terraform or Helm;
- tools pinned in config files, such as the bun, esbuild or Tailwind binaries, and browsers for tests, unless step 3 moved them. Tools that live only on someone's machine are out of scope.

For each, find where its version is written, what must match it, and where it runs: only in development, in CI, or in production. Find that last one in the deploy configuration, not by guessing. A tag like `postgres:18` floats: the repo can't say which minor version production runs, so ask the user.

**Ask first, one question for each service, when the change might affect production.** That is when at least one of these is true:

- a production or staging service runs that version;
- it stores data, or changes the format of stored data, like a major version of Postgres;
- it needs a manual step, downtime, a restart or a backup;
- it edits deploy configuration;
- it moves development or CI to another version than production has.

Say what runs today, the new version, what it brings, what has to happen in production and whether it can be undone. Offer to leave it as it is. If the user says no, keep development and CI on the version production has, and list it as held back.

Test a new version of a database in a container of its own, with a new volume.

A yes covers the change in the repo. Never run the deploy, the restart or the data migration yourself. Those steps go in the pull request.

An app's own base image or language ships with a normal release, so it needs no question. It does need a notice in the pull request, and you must build the production image to check it.

## Commit messages

Follow the project's commit style. After the title, every upgrade commit has these parts, in this order:

```text
chore: upgrade Elixir to 1.20.5 and Erlang to 29.2.1

Elixir 1.20.3 => 1.20.5
- <what matters most to this project>
- <the next one>
Full changelog: <link>

Erlang 29.0.5 => 29.2.1
- Security: <what was fixed, with the advisory's id>
Full changelog: <link>

Fixes this upgrade needed:
- <the warning or error, why the new version causes it, and what changed>
```

- **Highlights:** put breaking changes and security fixes first, then what the project uses. Write what changes for someone who uses the package, in plain English. Don't copy the upstream notes.
- **Many packages:** those that matter to the project get bullets. The rest get one line each: name, old and new version, link.
- **Links:** open each one before you use it. If there is no changelog, link the comparison of the two versions and say so.
- **No fixes needed:** leave the last part out.

## 5. Pull request

1. Update the project's upgrade notes: add what you held back, and take out what moved. If the project has no notes and you held something back, create `docs/dependencies.md`, and link it in one line from `AGENTS.md`, or from the README if there is none, so the next upgrade finds it. If you held nothing back, don't create the file. Commit the notes on their own. Each entry says:
   - the package or service, and the version it stays on;
   - why it is held back, with a link to the issue or advisory if there is one;
   - what it waits for, so the next upgrade can tell whether that has happened.
2. Run the full checks once more on the last commit.
3. Push the branch, and open the pull request against the repo's default branch: `gh repo view --json defaultBranchRef --jq .defaultBranchRef.name`. Write the description to a file and pass it with `--body-file`.

Use the project's sections where it has its own format, and keep the notices and the changelogs whatever the format is. The description has these parts:

```markdown
> [!WARNING]
> **Before you deploy:** <manual step, restart, backup or downtime, with the command>

> [!IMPORTANT]
> <breaking change, security fix that applied to us, or anything the team must do, such as run `direnv allow` again>

## Summary

- <what moved, and why now>
- <code that changed because of it>
- **Held back:** <package or service, its version, why, and what it waits for>

## Changelog

### Languages

**<name>** <old> → <new> · [full changelog](<link>)

- <highlight>
- <change that reaches the code>. Checked: <what you ran and what you saw>.

### <package manager, one section each>

**No change reaches the app**

- **<name>** <old> → <new> · [changelog](<link>): <a few words>

### Tools and services

## Testing

- <what CI does not show: checks by hand, the production image build>
- <what you did not test>
```

The notices come first, and only for what a reader must act on or know. Leave a notice out when there is nothing to say. Each upgrade's changelog matches its commit.

Then watch CI (`gh pr checks <number> --watch`) and fix what fails, in a new commit that names the upgrade behind it. If CI starts no jobs, say so, and give the results of the local run.

## 6. Report

End with the pull request's link, the notices, what is held back and why, which production changes the user accepted or turned down, and what you did not test.
