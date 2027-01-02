# AGENTS.md

Nix flake for my machines: NixOS, nix-darwin (macOS), and standalone Home
Manager. The README explains the design. This file covers what an agent needs
to work here safely.

## Layout

- `config/hosts.nix`, `config/users.nix`, `config/overlays.nix`: the data.
  Hosts, users, and the overlays every config shares.
- `lib/`: turns `config/` into the flake outputs. `lib/schema.nix` checks the
  data first; a new host or user field needs an option there. `lib/checks.nix`
  holds the checks. `flake.nix` only declares inputs, checks, and the dev
  shell.
- `home/programs/plain.nix`: programs that are only a package, one line
  each. Each one gets `dotfiles.programs.<name>.enable` like a folder does.
- `home/programs/gnome/extensions/plain.nix`: GNOME extensions that are only
  a package, one name each. An extension with settings has its own folder
  there, `<name>/<name>.nix`.
- `home/programs/<name>/<name>.nix`: one Home Manager program per folder,
  wrapped by `home/lib/mkHomeModule.nix`. It adds the
  `dotfiles.programs.<name>.enable` option. A module adds its own settings
  with `options.<setting>` and reads them as `cfg.<setting>`. Every home
  module can take the `mkSymlink` and `checkoutPath` arguments, from
  `home/lib/default.nix`, and `isDarwin` and `isLinux`, from
  `lib/mkHomeConfig.nix`.
- `home/users/<username>.nix`: which programs a user gets, and where.
- `system/modules/{nixos,darwin}/<name>/<name>.nix`: system modules, with
  `dotfiles.modules.<name>.enable`. A single NixOS option needs no module:
  set it in the host file.
- `system/hosts/<hostname>.nix`: which modules a host gets, plus settings only
  that host needs (boot loader, firewall, keyboard layout).
- `bin/`: helper scripts. Each one runs inside the flake's dev shell.
- `scripts/`: shared libraries imported by the helpers in `bin/`, and
  `spellbook.xsh`, which the xonsh scripts of `mode` and `herd` import. Their
  `package.nix` is a `mkXonshPackage`, from `spellbook.nix`: it lists the
  scripts, and puts `spellbook.xsh` next to each one.
- `.github/scripts/`: scripts only CI runs, next to the workflow that calls
  them. They run outside the dev shell, so they need only bash and jq.
- `tests/lib.nix`: tests for the helpers in `lib/` and `home/lib/`, against
  `tests/fixtures/`. `bin/check --eval` runs them. Change a helper, add a case.
- `tests/docs.nix`: checks that the scripts table and the hosts tables in
  the docs match the repo. `bin/check --eval` runs it too. `bin/lint` checks
  the docs' links.

## Hosts

| Host                    | Build        | System           |
| ----------------------- | ------------ | ---------------- |
| `framework`             | NixOS        | `x86_64-linux`   |
| `temis`                 | NixOS        | `x86_64-linux`   |
| `thinkpad`              | Home Manager | `x86_64-linux`   |
| `Remote-Nelson-Estevao` | nix-darwin   | `aarch64-darwin` |

An agent may run on any of these machines, so run `hostname -s` first. A command
that only works on another OS (a Mac build on Linux, `nixos-rebuild` on the
Mac) can't run there: ask me to run it and paste the output back.

## Rules

- **Flakes only see tracked files.** `git add` a new file before you build or
  evaluate, or Nix acts as if it doesn't exist.
- **Host choices go in user and host files, not in modules.** Use
  `enableFor` / `disableFor` (or `valueFor` to pick a value) with roles
  (`desktop`, `server`, `linux`, `darwin`) or host names in
  `home/users/*.nix`. A module should not check the host name or the user
  name.
- **A value that differs per user or host is a setting.** The module declares
  it with `options.<setting>` next to its config and reads it as
  `cfg.<setting>`. The user file sets it as
  `dotfiles.programs.<name>.<setting>` (the git signing key works this way:
  `valueFor` names each host, and a host left out signs nothing).
- **A module returns a plain attribute set.** Put `lib.mkIf` on single values
  inside it. A body wrapped whole in `lib.mkIf` or `lib.mkMerge` is an error
  that names the module. A body that is `if config.… then … else …` loops
  forever. A setting can't be named `enable`; the wrapper owns it.
- **Prefer roles over host names.** A new desktop should need one line in
  `config/hosts.nix`, not edits to user files. Naming a host the user has no
  home on is an error.
- **Roles pick hosts; `isDarwin` checks the OS.** A user file uses
  `enableFor [ "darwin" ]`. A module that differs by OS uses `isDarwin` or
  `isLinux`, from `pkgs.stdenv.hostPlatform`.
- **Mark one-OS modules** with `platforms = [ "linux" ]` or `[ "darwin" ]`
  next to the config. Turning one on for the wrong OS then fails with a clear
  message. `plain.nix` can't say this, so a one-OS program gets a folder even
  when it is only a package.
- **An alias lives with its program**, as `home.shellAliases` in the module,
  so it only exists where the program is on. `home/programs/zsh/aliases.zsh`
  holds the ones that belong to no program. oh-my-zsh loads before a
  module's aliases and after that file, so a module's alias wins over
  oh-my-zsh's and that file's loses.
- **Link config files with `mkSymlink ./path`.** Give it a path, not a
  string, and keep the file in the program's folder. The file must exist in
  this repo, or the build fails. These are real links into this repo, so an
  edit takes effect on my live machine right away, with no rebuild.
- **Use Home Manager's module when the program has one.** Turn on
  `programs.<name>`: it installs the package and adds the shell hook, and
  only where the program is on (`home/programs/tldr/tldr.nix` does this).
  Your own aliases stay in `home.shellAliases`.
  - Put config in Nix (`settings`, `config`) when it is short and I rarely
    edit it. A rebuild for those edits is fine.
  - Keep `mkSymlink` when the file is long, I edit it often, or an app or
    `mode` writes to it. `mode` edits `home/programs/vscode/settings.json`,
    `home/programs/zed/settings.json` and `home/programs/ghostty/config` in
    the checkout, so those stay links.
  - Turn off what the module adds that you didn't ask for (like eza's `ls`
    aliases), and say why in a comment.
  - If an oh-my-zsh plugin in `home/programs/zsh/zsh.nix` gave the hook,
    remove the plugin, so the hook loads once.
- **A skill lives with its program**, in `home/programs/<name>/skills/<skill>`.
  The module links it with
  `home.file.".agents/skills/<skill>" = mkSymlink ./skills/<skill>;`. Every
  agent reads that folder; Claude through `~/.claude/skills`.
- **An activation script that reads from the repo uses `checkoutPath ./path`**,
  quoted with `lib.escapeShellArg`. It gives the file's place in the checkout
  and has the same checks as `mkSymlink`. Don't build the path from
  `config.dotfiles.directory` by hand.
- **Some apps write back through the link** (Claude's `settings.json`, Codex's
  `config.toml`, Herdr's `islands.json`, Colima's `colima.yaml`). A diff in
  those files may come from the app, not from me. Ask before you revert it.
- **Herdr mods are copied, not linked.** Edit them in
  `home/programs/herdr-app/` and run `bin/rebuild home`. Edits in
  `~/.config/herdr-app` get overwritten.
- **New flake input:** add it to `inputs` in `flake.nix` and its overlay to
  `config/overlays.nix`. If the overlay reuses a nixpkgs package name, give it
  a new one (like `orca-app`). A module it brings is imported in the
  `lib/mk*Config.nix` that uses it, as `inputs.<name>`.
- **A package built here lives next to its program** as `package.nix`. It
  becomes a flake output on its own, named after its folder
  (`nix build .#<name>`), and says where it runs with `meta.platforms`.
- **Wrap the override someone would delete** in
  `pkgs.expiry.untilUpstreamHas` or `pkgs.expiry.expiresWhen`
  (`lib/expiry.nix`), so it warns once the fix it waits for is out. An override
  inside a package file that goes away with it needs nothing. A package
  patched in `config/overlays.nix` is also listed in `lib/packages.nix`.
- **Never change `stateVersion` or `darwinStateVersion`** on an existing host.
- **New program, module, user, or host:** use `bin/new` or `bin/setup`. Don't
  write the files by hand. A program that is only a package is one line in
  `home/programs/plain.nix` instead, and an extension that is only a package
  is one name in `home/programs/gnome/extensions/plain.nix`.
  `bin/new module <name> --darwin` makes a nix-darwin module. `bin/setup`
  prompts in a terminal; pass its answers as flags instead (see
  `bin/setup --help`).

## Check your work

Run these before you say a change works:

```shell
bin/lint          # Nix, shell, xonsh, zsh, JavaScript, Lua, workflow and docs-link checks (CI first)
bin/format        # formats the Nix, shell and Lua files
bin/test          # the helper scripts', the mise prompt segment's and the Herdr mods' tests (CI too)
bin/check --eval  # evaluates every config, Mac ones too; tests lib/ and the docs
bin/check --same  # shows which configs your change builds differently
```

Run `bin/test` when you touch `bin/`, `scripts/`, `tests/`, `.github/`, a
Herdr mod, a script a program packages (`mode`'s, `herd`) or the prompt's
mise segment (`home/programs/zsh/prompt-mise.zsh`).
`bin/check --eval` checks the docs' tables and `bin/lint` their links, so run
both after you edit the docs. Run `bin/check --eval` after you edit
`config/hosts.nix`, too.

`bin/check --eval` takes about a minute. It catches option and assertion
errors in all seven configs, NixOS, nix-darwin and Home Manager, without a
full build. The Mac configs evaluate fine from Linux, and the Linux ones from
the Mac. Evaluating a config does not test that it activates on the other OS.

`bin/check --same` compares the derivation of every config with the last
commit, or with `<rev>` in `bin/check --same <rev>`. A refactor must show
every config as "same". A change that is meant to alter a config should alter
only the configs you expect. Add `--why` to see what differs. `git add` new
files first, or the flake can't see them; the command lists the untracked
files it found.

To check one config while you work, evaluate just that one:

```shell
nix eval --raw '.#homeConfigurations."nelson@framework".activationPackage.drvPath'
```

`bin/check` with no flag evaluates every config on every system, then builds
the checks of this machine's system, as each CI runner does for its own. It
is slow. Use it for changes to `lib/` or `flake.nix`. `bin/check
--all-systems` also builds the other OS and needs a builder for it.

To prove a change really builds on this machine, run `bin/build` (or
`bin/build home`). It builds the configs and prints what would change, but
never switches and needs no `sudo`, so you don't need to ask first.

## Ask first

- `bin/rebuild`: switches my live system or home and may need `sudo`.
- `bin/autoclean`: deletes old generations; nh asks for root. (`--dry-run`
  deletes nothing, but asks too.)
- `bin/update`: moves every flake input.
- Anything with `sudo`.
- Any `git push`, and any commit unless I asked for one.

`.claude/settings.json` makes Claude Code ask before these, and before the
`nh`, `nixos-rebuild` and `home-manager` commands that do the same things.
Change this list and that file together.

## Code style

- `bin/format` formats Nix (`nixfmt`), shell (`shfmt`) and Lua (`stylua`),
  and `bin/lint` fails on a file it would change. JavaScript has no
  formatter: keep a mod in the style it is written in.
- Nix: `nixfmt`, two-space indent. `statix.toml` turns off `empty_pattern`
  and `repeated_keys` on purpose. Don't "fix" those.
- Comments say why, in plain words. Section breaks look like
  `# ── Name ─────`.
- New scripts in `bin/` are xonsh with docopt. (`format`, `lint` and
  `test` are short bash wrappers, and `autoclean` is bash because it must run
  without the dev shell, on a full disk.) Copy the shebang, the `Usage:` block, and
  the `# vim: ft=xonsh` modeline from a xonsh script like `bin/check`. Tools a
  script needs go in the dev shell in `flake.nix`. Full rules:
  `home/programs/claude/skills/scripting-conventions/SKILL.md`.
- When you change how something works, update `README.md` in the same commit.
  It documents the helpers, the host and user fields, and the scripts table.

## Pull requests

Branch from `wip` and set `wip` as the base for every pull request. With the
GitHub CLI, use `gh pr create --base wip`.

## Commits

- A commit about one package (a program in `home/programs/`, a system module,
  or a package built here) starts with its name in brackets:
  `[zed]: lowercase imperative summary`.
- Every other commit is about the project itself (`lib/`, `bin/`, `scripts/`,
  `tests/`, `config/`, hosts, CI, the flake, the docs). It uses
  [Conventional Commits](https://www.conventionalcommits.org/):
  `type(scope): lowercase imperative summary`, like
  `fix(update): commit only flake.lock` or `docs: shorten the roadmap`. Types:
  `feat`, `fix`, `refactor`, `docs`, `test`, `ci`, `build`, `chore`. The scope
  is optional.
- Body: short prose on what changed and why.
- Input upgrades come from `bin/update --save`, which writes the
  `chore: upgrade ...` commit. Don't write those by hand.
- No `Claude-Session` or other agent trailers.

## Writing

Plain language in docs, comments, and commit messages: short sentences, active
voice, common words, no filler.
