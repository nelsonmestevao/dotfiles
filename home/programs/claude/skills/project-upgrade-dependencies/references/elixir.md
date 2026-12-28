# Elixir projects: Hex, and npm packages through bun

For step 3 of the skill. Run every command in the worktree, through `direnv exec .`.

## Hex

`mix hex.outdated` lists what can move. It exits 1 when it finds something, which is not an error.

**With `igniter` in `mix.exs`,** use its upgrade, not `mix deps.update`. It also runs each package's upgrade task, which changes our code for the new version:

```sh
mix igniter.upgrade --all --yes 2>&1 | tail -n 30
```

- The end of the output lists what moved. Save it for the changelog.
- **Named packages:** `mix igniter.upgrade ash ash_postgres --yes`.
- **Outside the range in `mix.exs`:** `mix igniter.upgrade <package>@<major>.<minor> --yes` changes `mix.exs` too. `mix hex.outdated <package>` shows what holds it back.
- **"Cannot upgrade igniter or its dependencies":** the lock file is already updated. Run the `mix igniter.apply_upgrades ...` command it printed, with `--yes`.
- **It fails:** it puts `mix.exs` and `mix.lock` back. Find the package in the error and upgrade the rest with `--all --except <package>`. Then take that one alone: `mix deps.update <package>`, fix the compile errors, and `mix igniter.apply_upgrades <package>:<from>:<to> --yes`.

**Without igniter,** run `mix deps.update --all`, and look for code changes in each upgrade guide yourself.

Then bring generated files up to date, for the packages the project has:

- `usage_rules`: `mix usage_rules.sync --yes`.
- Ash: `mix ash.codegen --check`. If it fails, run `mix ash.codegen` and read the diff. A new migration or resource snapshot changes the database, so ask the user.

Compile with `--warnings-as-errors`, and run the audits (`mix hex.audit`, and `mix deps.audit` where the project has it).

Look for temporary pins too: `TODO: remove` comments and `override: true` in `mix.exs`, ignored advisories, and `overrides` in each `package.json`. Try without each one. If the checks pass, leave it out and say so.

## npm packages through bun

Find how the project calls bun. It may be a Mix alias, like `mix bun app update`, with plain `bun` not allowed. In each folder with a `bun.lock`:

- `outdated` lists what can move, and `update` moves what the ranges allow.
- `update --latest <package>` goes past the range, one package at a time.
- A version with no `^` is pinned on purpose. Find out why before you move it.
- A package that is in more than one `package.json` keeps the same version in each.
- When `tailwindcss`, `esbuild` or bun moves, its version in `config/config.exs` moves too.
- `playwright` must match the browsers. With Nix, that is `playwright-driver` in nixpkgs.

With npm instead of bun, use `npm outdated`, `npm update` and `npm install <package>@latest`. The rest is the same.

## Collect the changelogs

Run this before you commit, after each package manager's upgrade:

```sh
mix run --no-start ~/.agents/skills/project-upgrade-dependencies/scripts/lock_changes.exs HEAD
```

It needs `req` and `jason` among the project's packages, and `gh` logged in. `HEAD` compares with the last commit, so it lists only what this upgrade moved. Without it, the script compares with the branch's start, which helps for the pull request. Add `--no-compile` after `mix run` if the app does not compile yet, and `--all` at the end to list npm packages that no `package.json` names.

For each package it prints the versions, a checked `changelog:` link, and `notes:`, a file with the notes of every version in between. Read each file from top to bottom.

- **`commits:`** means there is no changelog, and the file holds commit titles. A title says where to look, not what changed: read the code diff of each one that could reach the app.
- **"NONE COLLECTED"** means you read the changelog yourself, every version in between.
- **"NO CHANGELOG FOUND", "NO NOTES COLLECTED" and "WARNING"** at the end are what the script could not do. Deal with each one. After a warning about `gh` or the network, fix the cause and run it again.
- `@types/*` packages have no changelog. Put them in one line.

The script reads only `mix.lock` and `bun.lock`. For a `package-lock.json` or another lock file, list what moved from `git diff`, and read each package's releases yourself (`gh release list --repo <owner>/<repo>`).

If the project lacks `req`, use each package's page on hexdocs.pm and its GitHub releases.
