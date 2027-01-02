[releases]: https://github.com/nelsonmestevao/dotfiles/releases/latest
[ci]: https://github.com/nelsonmestevao/dotfiles/actions/workflows/ci.yml
[license]: #-license
[spells]: https://github.com/nelsonmestevao/spells

<h1 align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="/.github/header-LIGHT.png">
  <source media="(prefers-color-scheme: light)" srcset="/.github/header-DARK.png">
  <img alt="Dotfiles" src="/.github/header-DARK.png" width="750">
</picture>
</h1>

[![Latest Release](https://img.shields.io/github/release-pre/nelsonmestevao/dotfiles.svg?style=flat-square)][releases]
[![GitHub Actions CI](https://img.shields.io/github/actions/workflow/status/nelsonmestevao/dotfiles/ci.yml?style=flat-square)][ci]
[![License](https://img.shields.io/github/license/nelsonmestevao/dotfiles?logo=WTFNMFPL&style=flat-square)][license]
![Repo size](https://img.shields.io/github/repo-size/nelsonmestevao/dotfiles.svg?style=flat-square)

I enjoy customizing every aspect of my system. This repository contains my
complete setup — from configuration files for the tools I use (managed through
symlinks) to the declarative configuration of my entire system using the Nix
package manager, language, and operating system.

If you're just getting started, feel free to use my setup (_I don't mind_ — see
the [LICENSE][license]). But for your own good, **take the time to read through
it**. You won't get the most out of it otherwise.

<div align="center">
  <img alt="screenshot" src=".github/screenshot.png" width="85%"/>
</div>

<div align="center" class="flex">
  <sub>Light and Dark mode support.</sub><br/>
  <img alt="darkmode" src=".github/dark-mode.png" width="45%"/>
  <img alt="lightmode" src=".github/light-mode.png" width="45%"/>
</div>

<div align="center">
  <sub>Desktop apps like VS Code and Zen Browser.</sub><br/>
  <img alt="apps" src=".github/desktop-apps.png" width="85%"/>
</div>

## 🧩 Overview

This configuration is as modular as I can make it. It's split into two main
layers:

- **`home/`** — portable Home Manager configuration that works across any Linux
distribution **and macOS**. Most modules run everywhere; platform-specific ones
like GNOME, Hyprland, or Vicinae are simply left disabled where they don't
apply, and cross-platform modules (e.g. Ghostty, Docker) adapt their config per
OS with the `isDarwin` argument.

- **`system/`** — OS-level configuration for both **NixOS** (Linux) and
**nix-darwin** (macOS). It holds only what's truly necessary for the system
layer (at least I try to), with modules split by platform under
`system/modules/nixos/` and `system/modules/darwin/`.

Together these produce three kinds of builds: NixOS hosts, nix-darwin (macOS)
hosts, and standalone Home Manager setups on any other machine. These are my
hosts today:

| Host                    | Build             | Roles     | System           | What runs there                           |
| ----------------------- | ----------------- | --------- | ---------------- | ----------------------------------------- |
| `framework`             | NixOS             | `desktop` | `x86_64-linux`   | GNOME desktop with my full set of apps    |
| `temis`                 | NixOS             | `server`  | `x86_64-linux`   | No desktop: SSH, Tailscale, and Docker    |
| `thinkpad`              | Home Manager only | —         | `x86_64-linux`   | Another Linux distro; only my home config |
| `Remote-Nelson-Estevao` | nix-darwin        | `desktop` | `aarch64-darwin` | A Mac managed by [Workbrew] (MDM)         |

### How modules work

Each program lives in its own folder under `home/programs/` as a self-contained
module. A helper called `mkHomeModule` wraps each one and gives it a
`dotfiles.programs.<name>.enable` option. Every home module can also take a
`mkSymlink` argument, which links a config file back to this repo. It takes a
path, like `mkSymlink ./config`. A path must be in this repo and must exist,
or the build fails. A script that needs the file's place in the checkout, like
the Herdr mods copy, gets it from `checkoutPath ./mods`.

A program that is only a package needs no folder. It is one line in
[`home/programs/plain.nix`](home/programs/plain.nix), and it gets the same
`enable` option. Give it a folder once it needs more, like a config file or
a setting, or when it only runs on one OS, so it can say so with `platforms`:

```nix
# home/programs/plain.nix
inherit
  dig
  tokei
  ;

# home/profiles/development.nix
dotfiles.programs.tokei.enable = lib.mkDefault true;
```

`plain.nix` also imports four commands from
[`home/programs/scripts.nix`](home/programs/scripts.nix). Each has the same
`enable` option. `writeShellApplication` puts the tools each command needs on
its `PATH` and runs ShellCheck at build time.

- `pkgversion <package> [ref]` prints the package version at the nixpkgs
  revision pinned in `flake.lock`. To check another branch, tag or commit,
  pass it as the second argument, as in `pkgversion hello nixpkgs-unstable`.
  If `nix eval` fails, `pkgversion` returns its exit code.
- `hm-diff` compares Home Manager generations and `nixos-diff` compares system
  generations. `hm-diff` looks for profiles in `$XDG_STATE_HOME/nix/profiles`
  and defaults to `~/.local/state/nix/profiles`.
  Mark two with Tab in fzf and press Enter, or press Esc to
  cancel quietly. Both commands use [generation-diff.sh](home/programs/generation-diff.sh)
  to show the changes in `nvd`, older generation first. When timestamps match,
  the lower generation number comes first.
- `wake-hades` sends a Wake-on-LAN packet to Hades.

GNOME extensions work the same way. One that is only a package is a name in
[`home/programs/gnome/extensions/plain.nix`](home/programs/gnome/extensions/plain.nix).
One with settings has its own folder there.

> [!NOTE]
> `mkSymlink` creates **true symlinks** (on Linux and macOS alike) pointing
> directly from your home directory into this repo, so you can edit config files
> in place and see changes immediately — no rebuild needed. This is how I like
> it. A path that is not in the repo fails the build, so a link can't dangle.
>
> By default, Nix/Home Manager copies files into the read-only Nix store,
> requiring a rebuild for every change. This provides more guarantees like
> immutability. If you prefer that approach, replace `mkSymlink` calls with the
> standard `source` attribute. It takes the same path:
> ```nix
> # Instead of:
> xdg.configFile."ghostty/config" = mkSymlink ./config;
>
> # Use the standard Nix way:
> xdg.configFile."ghostty/config".source = ./config;
> ```

When Home Manager has a module for a program, the program's module uses it:
`programs.<name>.enable = true` installs the package and adds the shell hook,
only where the program is on. Short config that rarely changes goes in Nix,
with the module's `settings` or `config`, and needs a rebuild to change. A
long file, one I edit often, or one that an app or `mode` writes to stays a
link made with `mkSymlink`. `mode` writes to the VS Code and Zed
`settings.json` and to Ghostty's `config`, so those stay links.

A module that only runs on one OS says so with `platforms = [ "linux" ]` or
`[ "darwin" ]`, next to its config. Turning it on for a host on the other OS
stops the build with a message that names the host, instead of failing deep
inside a package build. Most modules run everywhere and leave it out. A module
that runs on both but differs a little, like a package only one OS needs,
takes the `isDarwin` or `isLinux` argument.

A program can also offer **settings** beside `enable`. It declares each one
with `options.<setting>`, next to its config, and reads it as `cfg.<setting>`:
the wrapper hands each module its own settings as `cfg`. A user file sets it,
with `enableFor` for the exceptions:

```nix
# home/programs/zsh/zsh.nix
options.showHost = lib.mkEnableOption "the host name in the prompt";

home.sessionVariables.PROMPT_SHOW_HOST = lib.mkIf cfg.showHost "1";

# home/users/nelson.nix
dotfiles.programs.zsh.showHost = enableFor [ "server" ];
```

A misspelled setting stops the build with its name. So a module never checks
a host name or a user name: it offers a setting, and the user file picks.
GNOME extensions take `options` and `cfg` the same way. System modules take
`options` too, but get no `cfg`: they read a setting from
`config.dotfiles.modules.<name>.<setting>`.

If you move the checkout, set `dotfiles.directory` to an absolute path
outside the Nix store. In zsh, run `dot` to go to that directory.

A user's full name must contain at least one non-whitespace character.
The same rule applies to Git signing keys and programs. Omit either
setting or use `null` to leave it unset.

A setting can also gather things from other programs. GNOME's `shortcuts` is
one: ghostty adds its own as `dotfiles.programs.gnome.shortcuts.terminal`, and
the GNOME program writes every shortcut to dconf. A binding such as
`<Super>Return` must contain at least one non-whitespace character.

Zsh loads the plugins for Docker Compose, Git and Mix only where you enable
the matching program. Docker controls Docker Compose, Elixir controls Mix,
and fzf controls fzf-tab.

One rule: a module returns a plain attribute set, with `lib.mkIf` on single
values inside it. A body wrapped whole in `lib.mkIf` or `lib.mkMerge` stops
the build with a message that names the module, because the wrapper could not
see its settings. A body that picks between two sets with
`if config.… then … else …` loops forever. The wrapper also owns the name
`enable`, so a setting can't be called that.

Similarly, system-level concerns live under `system/modules/`, split by platform
into `nixos/` and `darwin/`. Each module provides a
`dotfiles.modules.<name>.enable` option — the NixOS side covers things like
audio, printing, networking, and Docker, while the macOS (nix-darwin) side
currently manages Homebrew (see [macOS notes](#-macos--nix-darwin)). A module
is for more than one line: a single NixOS option, like
`services.tailscale.enable`, is set in the host file itself.

Every folder in those trees is picked up as `<name>/<name>.nix`, with no list
to keep. A folder without that file stops the build and says which one. Start
a folder's name with `_` to keep drafts or notes there.

#### Where things are wired together

- **`config/hosts.nix`** — lists each host (see
  [What goes into a host entry](#what-goes-into-a-host-entry)).
- **`config/users.nix`** — defines each user (see
  [What goes into a user entry](#what-goes-into-a-user-entry)).
- **`config/overlays.nix`** — the nixpkgs overlays every host and user shares (see
  [Using another flake](#using-another-flake)).
- **`home/users/<username>.nix`** — toggles which programs a user gets.
- **`system/hosts/<hostname>.nix`** — toggles which system modules a host gets.
  It also holds settings that only that host needs, like its boot loader. The
  modules hold only what all hosts share.
- **`flake.nix`** — declares the flake inputs and passes them on. The code in
  `lib/` turns `config/` into the flake's outputs.

Both users turn on the optional [development profile](home/profiles/development.nix).
It enables their shared programs by default. To use the profile and turn off
one program, set these options in your user file.

```nix
dotfiles.profiles.development = true;
dotfiles.programs.tokei.enable = false;
```

Both users also turn on the [desktop profile](home/profiles/desktop.nix) on
hosts with the `desktop` role. It enables fonts, Ghostty, Herdr App, Mode,
VS Code, and Zed by default. To skip a program, set its `enable` option to
`false` in your user file.

Keep personal settings and host choices in the user file. Both `enableFor`
and `disableFor` take host names, roles, or a mix.

```nix
# home/users/nelson.nix
dotfiles.programs.nushell.enable = true;                              # everywhere
dotfiles.profiles.desktop = enableFor [ "desktop" ];                  # hosts with the desktop role
dotfiles.programs.jetbrains.enable = enableFor [ "framework" ];       # only on framework
dotfiles.programs.herdr-core.enable = enableFor [ "desktop" "temis" ]; # desktops and temis
dotfiles.programs.mpv.enable = disableFor [ "server" ];                # everywhere except servers
```

Each host also gets a role for its OS, `"linux"` or `"darwin"`. It comes from
the host's `system`. Both `bin/setup` and the flake reject a role for the
wrong OS. Use `enableFor [ "linux" ]` for programs that only run on Linux.
Both names always work, even when no host runs that OS. That's for user files.
A module checks the OS itself with `isDarwin` or `isLinux`, which come from
`pkgs.stdenv.hostPlatform`, not from the roles.

Use roles where you can. A new desktop then needs one line in
`config/hosts.nix`, with no edits to the user files. Three rules keep this
safe:

- A name that is neither a host nor a role stops the build, so a typo can't
  quietly turn a program off.
- A host the user has no home on stops the build too. Your user file is never
  used there, so naming it does nothing. Roles stay open: you may name a role
  none of your hosts has yet.
- A role can't have the same name as a host, so every name means one thing.

A third helper, `valueFor`, picks a value instead of on or off. It takes a set
keyed by the same names. A host name beats a role, a role beats `default`, and
with no match the value is `null`. The rules above apply to every key, on
every host. Two of a host's roles with different values stop the build too:
name the host to pick one. The git signing key uses it (see
[What goes into a user entry](#what-goes-into-a-user-entry)).

```nix
# system/hosts/framework.nix
dotfiles.modules.audio.enable = true;
dotfiles.modules.docker.enable = true;
services.tailscale.enable = true;
```

## 🚀 Installing

> [!WARNING]
> Helper scripts are available in the `bin/` directory.
> **Read them before running anything** — as always, never execute code you don't
> understand or trust.

The only requirement is to have NixOS, nix-darwin, or the Nix package manager
installed.

### 1. Clone the repos

Start by cloning my `dotfiles` into `~/.dotfiles`:

```shell
git clone https://github.com/nelsonmestevao/dotfiles ~/.dotfiles
```

You can also clone my [`spells`][spells] into `~/.spells`. Spells are the small
shell scripts I use every day. They're optional: zsh only loads them when
`~/.spells/spells.init` exists. But there's a lot of goodies there. A spell
runs on any machine with only nix. A script that needs this repo, or a program
these dotfiles set up, is a program here instead: `mode` in
`home/programs/mode/`, `herd` in `home/programs/herd/`.

`herd <branch>` opens a Herdr space on a worktree. It also tells you, and your
agents, what is going on across machines: `herd ls` lists every terminal by
project and branch, `herd inbox` the agents that need you and the pull requests
ready to merge, `herd status` where a branch stands, and `herd whoami` who else
works in the same worktree. `herd go` shows one in the window. They print JSON
when piped. See `herd --help`.

```shell
git clone https://github.com/nelsonmestevao/spells ~/.spells
```

### 2. Add your user and host

`bin/rebuild` finds the machine in `config/hosts.nix` by its short host name
(`hostname -s`), and your home by your username. On a new machine, add both
first, or it stops and names the hosts it knows.

The fast way is `bin/setup`. It asks a few questions, writes the files, and adds
the entries to `config/`:

```shell
bin/setup user <username>  # home/users/<username>.nix + an entry in config/users.nix
bin/setup host <hostname>  # system/hosts/ files + an entry in config/hosts.nix
```

Add the user first, since `bin/setup host` asks which users go on the host. It
also asks for the host's roles.

You can pass the answers as flags instead. Anything you leave out is asked for,
or, with no terminal (a script or an agent), set to its default when it has
one:

```shell
bin/setup user alice --name "Alice Smith" --groups docker,wheel
bin/setup host box --platform nixos --system x86_64-linux --users alice --roles server
```

`bin/setup host` writes a stub `hardware.nix` by default, even in a terminal.
To detect hardware, run setup on the new NixOS machine and pass
`--detect-hardware`:

```shell
bin/setup host box --platform nixos --users alice --roles server --detect-hardware
```

Before evaluating or rebuilding a NixOS host, replace any hardware stub with
the target machine's configuration, verify its root and boot filesystems, and
set a boot loader in `system/hosts/<hostname>.nix`. Setup prints these next
steps. Hardware detection failures stop setup without creating host files.

Both scaffolding helpers validate names and rendered Nix in a temporary
directory before changing the repository. Setup also checks platform and
architecture compatibility, registered users and their module files, and role
collisions. Display names can contain quotes, backslashes, and literal Nix
interpolation syntax. File names must be single components containing letters,
digits, underscores, or hyphens; host and user names can also contain dots.
Program, module, and extension names must start with a lowercase letter.

New files are formatted, linted, and staged. Changes to existing `config/`
files stay unstaged, preserving any edits already staged there. Review and
stage those configuration changes when ready. If writing or staging fails,
the helpers restore the files they changed. This is validation of the scaffold,
not a full configuration evaluation; unknown package names and incomplete
hardware still need to be resolved before building.

To do it by hand:

1. **Add your user** to `config/users.nix` and create
   `home/users/<username>.nix`. Use `nelson.nix` as a reference.
2. **Add your host** to `config/hosts.nix`. Set its `system`, its `users`, its
   `roles` (like `[ "desktop" ]`), its `stateVersion` (the release you are
   installing, like `"26.05"`), and `platform = "nixos"` or
   `platform = "darwin"`. Leave `platform` out for a standalone Home Manager
   host. A Mac also needs `darwinStateVersion`.
3. **Add the host's system files:**
   - **NixOS:** both `system/hosts/<hostname>.nix` and
     `system/hosts/<hostname>/hardware.nix`. Make the hardware file on the
     target machine with `nixos-generate-config --show-hardware-config`. Also
     set a boot loader (for example `boot.loader.systemd-boot.enable = true;`)
     in the host file. No module sets one, so the build fails without it.
   - **nix-darwin:** `system/hosts/<hostname>.nix` (see
     `Remote-Nelson-Estevao.nix`).
   - **Home Manager only:** nothing.
4. **Pick your programs** by setting `dotfiles.programs.<name>.enable = true` in
   your user file.

> [!IMPORTANT]
> Flakes only see files that git tracks. Run `git add` on new files before you
> build. `bin/setup` does this for you.

### 3. Build it

`bin/rebuild` switches what `config/hosts.nix` gives the machine: its system
when the host has a `platform` (NixOS or nix-darwin), and your home. It says
which configs first, like "Switching nixosConfigurations.framework and
nelson@framework".

```shell
bin/rebuild            # the system, when the host has one, and your home
bin/rebuild os         # only the system (NixOS or nix-darwin)
bin/rebuild home       # only your home
bin/rebuild os --boot  # start the new NixOS system on the next boot (for major upgrades)
```

On a host with only a home, plain `bin/rebuild` switches the home, and
`bin/rebuild os` stops before it runs anything. `--boot` works only for a
NixOS system.

To see what would change first, run `bin/build`. It takes the same `os` and
`home` arguments, builds the configs, and prints the package diff. It doesn't
switch, so it needs no `sudo`.

### Starting from an empty disk

Each NixOS host's disk layout is written down in
`system/hosts/<hostname>/disks.nix`, for
[disko](https://github.com/nix-community/disko). From the NixOS installer,
with this repo cloned, for framework:

```shell
sudo nix --extra-experimental-features 'nix-command flakes' run \
  github:nix-community/disko/latest -- \
  --mode destroy,format,mount system/hosts/framework/disks.nix
sudo nixos-install --flake .#framework
```

The first command erases the disk the file names, so check the name with
`lsblk` first. It makes each partition with the UUID that `hardware.nix`
already names, so that file stays as it is. Nothing reads the layout while the
system runs.

temis works the same way, with `temis` in both commands. It starts with a
BIOS, so its layout has a small partition for GRUB where framework has an EFI
one.

### What a switch can't make

A few things are made by hand on each machine, because they are secrets or
live outside this repo: the Restic password file, the rclone remotes, the
checkout and the SSH key of the `backup-dbclient` timer, the keys that may log
in to temis, the SSH key that signs your commits, and `~/.zshenv.local` for
tokens. `bin/doctor` checks them on the machine it runs on and says what is
missing and how to make it. It changes nothing.

A NixOS config that needs such a thing adds it to `dotfiles.madeByHand`
(`system/made-by-hand.nix`), next to what needs it. The lists go to
`/etc/dotfiles/made-by-hand.json`, which `bin/doctor` reads. The timers do, in
`system/timers/`, and temis does for its SSH keys.

### Rolling back

Each switch keeps the one before it, so you can go back:

- **NixOS:** `nh os rollback`, or pick an older entry in the boot menu. The
  menu keeps the last 10.
- **Mac:** `sudo darwin-rebuild --rollback`.
- **Home:** `home-manager generations` lists them. Run the `activate` script
  inside the one you want, like `/nix/store/…-home-manager-generation/activate`.

Config files are live links into this checkout, so an old generation alone
doesn't bring back old app settings. Check out the matching commit too.

Old generations are deleted after 31 days, keeping at least the newest 3 of
each profile (`config/cleanup.nix`): once a month on NixOS, and whenever you
run `bin/autoclean`. Both clean every profile, the system's and each user's,
and leave the `result` links and direnv dev shells in your projects alone.
`bin/autoclean --dry-run` lists what it would delete first. A Home
Manager–only Linux machine and the Mac clean their own home once a month too,
by the same rule. The Mac's system generations belong to root, and nothing
deletes those on its own (Determinate Nix only removes what no generation
uses), so run `bin/autoclean` there now and then.

### Backups

framework backs up `Archive`, `Books`, `Code`, `Documents`, `Downloads`,
`Pictures` and `Videos` to three Restic repositories, each at its own hour on
weekdays (`system/timers/nelson.nix`). Before each backup it removes stale
locks, so a run that died can't block the next ones. After each backup it
keeps a week of daily snapshots, five weekly ones and twelve monthly ones,
deletes the rest, and reads a random hundredth of the repository back to check
it. A backup that fails shows a notice on the desktop.

No timer can prove that a restore works. Every few months, restore one folder
from each repository and compare it with the real one:

```shell
restic-mega snapshots   # what the repository holds
restic-mega restore latest --target /tmp/restore --include ~/Documents/Taxes
diff -r ~/Documents/Taxes /tmp/restore/home/nelson/Documents/Taxes && echo same
rm -rf /tmp/restore
```

Then do the same with `restic-mdrive` and `restic-tpshare`.

framework also backs up saved database queries hourly with `backup-dbclient`.
It commits new and changed files in `~/.dbclient/query` and pushes them to
the checkout's configured remote. If a push fails, the next run retries it
even when no queries have changed.

A timer whose hour passed while the laptop slept runs as it wakes, before
Wi-Fi is back. So every timer first waits for the network, for up to five
minutes, and fails if it never comes.

### What goes into a host entry

Each host in `config/hosts.nix` has these fields:

- **`system`** — like `x86_64-linux` or `aarch64-darwin`.
- **`platform`** — `"nixos"` or `"darwin"`. Leave it out for a standalone
  Home Manager host. On Linux, such a host also gets Home Manager's
  `targets.genericLinux`, so the other distro's desktop finds the apps, icons
  and graphics drivers that Nix installs.
- **`roles`** — what the host is for, like `[ "desktop" ]`. Optional.
- **`users`** — the users from `config/users.nix` that get a home config there.
- **`stateVersion`** — the release the host was first installed with, like
  `"26.05"`. Home Manager and NixOS keep that release's defaults for stateful
  things, so never bump it. A Mac also sets **`darwinStateVersion`**, the
  nix-darwin version it was first installed with. `bin/setup host` fills both
  in.

Modules get the whole entry as `host`, so a module can read a host fact
without knowing the host's name. An entry holds facts about the machine. What
one program needs per host is a setting of that program, set in the user file
(see [How modules work](#how-modules-work)).

### What goes into a user entry

Each user in `config/users.nix` has these fields:

- **`name`** — your full name. On NixOS it becomes the account's description.
- **`extraGroups`** — groups for the account on NixOS, like `wheel` or
  `docker`.

Modules get the whole entry as `user`. For a value of your own, add a setting
to the program (see [How modules work](#how-modules-work)).

Home Manager generates the Git config and sets up the Git LFS filters. If
an existing repository needs the LFS hooks, run `git lfs update` in it.

Git uses the name from `config/users.nix`. Set your email and override
individual Git settings in `home/users/<username>.nix`. Each key in
[`git.nix`](home/programs/git/git.nix) has its own default, so changing
`alias.st` keeps the other aliases.

```nix
dotfiles.programs.git = {
  email = "alice@example.com";
  emailByDirectory."~/Code/Work/" = "alice@work.example.com";
};
programs.git.settings.alias.st = "status --short";
```

Git picks the work email for repositories under `~/Code/Work/` and the
default email elsewhere. Use `valueFor` to set a default only on some hosts.
On hosts without a default, Git refuses to commit unless it finds an email
in a directory rule or another Git config.

Changes to Git settings in Nix take effect at the next Home Manager
activation. The ignore rules, attributes, allowed signers, and commit
template are live links to the checkout. A home built before Git moved to
Nix reads INI files that are no longer in the checkout, so it has no Git
config until you rebuild it. Rebuild right after you pull.

The SSH key that signs your commits is a setting of the git program. Set it in
your user file with `valueFor`, as the public key or the path of its file. A
key belongs to a machine, so name each host, not a role. A host you leave out
gets `null`, so a new host signs nothing until you add it:

```nix
# home/users/<username>.nix
dotfiles.programs.git.signingKey = valueFor {
  framework = "ssh-ed25519 AAAA…";
  temis = "~/.ssh/id_ed25519.pub";
};
```

`dotfiles.programs.git.signingProgram` is the program that signs with it, when
it isn't ssh-keygen (1Password's, for one). Set it the same way, per host.
Leave both out and commits aren't signed.

The git module also sets up shell shortcuts. `g-` goes to the repo root.
`grbma` and `grbfma` rebase on the main branch of `origin` and `fork`,
respectively. `grbdv` rebases on the development branch of `origin`. Each
fetches once and stops if the fetch fails.

### How the entries are checked

`lib/schema.nix` checks both files before any configuration is built. A
mistake stops every configuration, check and package, with the host or user
and the field in the message. The `bin/` scripts stop with that message too,
until you fix the file: `nix develop` reads the flake's packages on its way
to the dev shell. `bin/format` still works.

First, each field must exist, be there when required, and hold the right kind
of value. A misspelled field, a missing `stateVersion`, `platform = "nixoss"`,
a host with no users, or a user or role listed twice fails here, one mistake
per run:

```
error: The option `hosts.framework.rolse' does not exist. …
Did you mean `hosts.framework.roles', …?
```

Then the entries must fit together, and every broken rule is listed at once:

- every user a host lists is in `config/users.nix`;
- the `platform` and OS roles fit the `system`, and a Mac has `darwinStateVersion`;
- no role has the same name as a host;
- the files exist: `home/users/<username>.nix`, and for a host with a
  `platform`, `system/hosts/<hostname>.nix` (plus `hardware.nix` on NixOS).

```
error: config/hosts.nix: thinkpad.users has "nelsno", which is not in config/users.nix (known: nelson, nelson.estevao)
```

A role can be any word, so a misspelled role still passes.

### Using another flake

Packages from other flakes (Zen Browser, Claude Code, …) and `pkgs.unstable`
come in through the overlays in `config/overlays.nix`. Every NixOS, nix-darwin
and Home Manager configuration gets them. To use a new flake:

1. Add it to `inputs` in `flake.nix`.
2. Add its overlay to `config/overlays.nix`. It's in scope as
   `inputs.<name>`. If the overlay reuses the name of a nixpkgs package, give
   it a new name instead, like `orca-app` there. Otherwise it replaces that
   package on the systems too.
3. If it brings a module, import it where that kind of configuration is made:
   `lib/mkNixosConfig.nix`, `lib/mkDarwinConfig.nix` or `lib/mkHomeConfig.nix`.
   `inputs.<name>` is in scope there too, as vicinae's modules show.

### Custom packages

A few packages are built or changed here, because nixpkgs lacks them or has
an older version. Each one is a flake output, so you can build it alone:

```shell
nix build .#git-sim
nix flake show        # lists them for each system
```

There are two kinds:

- **A program's own package** is the `package.nix` next to its module, like
  `home/programs/git-sim/package.nix`. Every `package.nix` under
  `home/programs/` becomes an output named after its folder. The module
  installs it with `pkgs.callPackage ./package.nix { }`, so the output is the
  very package a home gets.
- **A package that `config/overlays.nix` changes**, like the patched Herdr,
  is listed by name in `lib/packages.nix`.

A package says where it runs with `meta.platforms`, and a system only gets
the ones that run on it.

**Overrides expire.** An override waits for a fix that nixpkgs or the
program's authors will ship one day. Each one is wrapped in
`pkgs.expiry.untilUpstreamHas` or `pkgs.expiry.expiresWhen`
(`lib/expiry.nix`). Once the fix is out, every `bin/check --eval`, build and
switch prints a warning that names what to delete:

```nix
# home/programs/git-sim/package.nix
pkgs.expiry.untilUpstreamHas git-sim.version pkgs.unstable.git-sim "Delete home/programs/git-sim/package.nix …" git-sim
```

```
evaluation warning: dotfiles: git-sim 0.4.0 is out. Delete home/programs/git-sim/package.nix …
```

`expiresWhen` takes any condition, for a change with no version to wait for.
The Herdr patch warns on any new Herdr version, because a snapshot between
releases may already have the fix. weasyprint's test override on the Mac has
no such check: it skips every test, so nothing can tell when it may go.

**To bump a package**, run `nix-update` from the dev shell. It edits the
version and the hash in place:

| Package | Command | Then, by hand |
| ------- | ------- | ------------- |
| git-sim | `nix-update --flake git-sim` | The skia-python wheels and git-dummy are pinned inside the file. |
| projectionist | `nix-update --flake projectionist --version=branch=globs-ordering-global-config --src-only` | Regenerate `Cargo.lock` with `cargo generate-lockfile` in a checkout of the new commit. |
| herdr-app | It comes from a flake input, so `bin/update` moves it. | |
| Material icons (Herdr's file tree) | Edit the version and `hash` in `home/programs/herdr-app/herdr-app.nix`. | Make `icons.js` again for the new version, in the `filetree` mod. |

Then run `bin/check --eval` and `nix build .#<name>`.

## 🧰 Scripts

Runnable helpers live in `bin/`; shared code lives in `scripts/`.
`scripts/common.xsh` gives every xonsh helper the same failure handling: a
failed command ends the helper with one plain line that says what failed and
what was left undone. It also keeps colours out of pipes and logs.
`scripts/scaffold.xsh` provides validation and file transactions for `bin/new`
and `bin/setup`. `scripts/spellbook.xsh` is not for `bin/`: it holds the
helpers of the xonsh scripts a program packages (`mode`'s and `herd`):
messages, prompts, running commands, and git. Their `package.nix` is a
`mkXonshPackage`, from `scripts/spellbook.nix`, which puts it next to them. Run any helper with `--help` for details. Run
them from inside the repo: each one starts in the flake's dev shell, so the
tools it needs come from `flake.lock`. With direnv, `cd` into the repo loads
that shell for you (`direnv allow` once).

| Script                         | What it does                                                         |
| ------------------------------ | -------------------------------------------------------------------- |
| `bin/rebuild [os\|home]`       | Builds the config and switches to it.                                |
| `bin/build [os\|home]`         | Builds the config and shows what would change, without switching.   |
| `bin/update`                   | Updates the flake inputs and lists what changed.                     |
| `bin/update --save`            | Same, then commits only `flake.lock`, with a note for each input.    |
| `bin/check`                    | Evaluates every config, then builds this machine's checks.           |
| `bin/check --eval`             | Evaluates every config and runs the Nix tests (about a minute).      |
| `bin/check --all-systems`      | Builds every system's checks. Needs a builder for the other OS.      |
| `bin/check --same [<rev>]`     | Shows which configs build a different derivation than `<rev>` did.   |
| `bin/check --list`             | Prints what every config builds, as JSON. CI decides from this list. |
| `bin/lint`                     | Checks the Nix, shell, xonsh, zsh, JavaScript and Lua files, the workflow and the docs' links, like CI. |
| `bin/format`                   | Formats the Nix, shell and Lua files (`nix fmt`).                    |
| `bin/test`                     | Tests the helper scripts, the mise prompt and the Herdr mods.        |
| `bin/autoclean [--dry-run]`    | Deletes old generations and frees space (asks for your password).    |
| `bin/doctor`                   | Checks what is set up by hand on this machine, and says what is missing. |
| `bin/setup user\|host <name>`  | Adds a user or host (see [Installing](#-installing)).                |
| `bin/new program <name>`       | Creates a Home Manager program in `home/programs/<name>/`.           |
| `bin/new module <name>`        | Creates a NixOS module in `system/modules/nixos/<name>/`.            |
| `bin/new module <name> --darwin` | Creates a nix-darwin module in `system/modules/darwin/<name>/`.    |
| `bin/new extension <name>`     | Creates a GNOME extension in `home/programs/gnome/extensions/<name>/`. |

`bin/new` and `bin/setup` stage the files they create with `git add`, so the
flake sees them right away. Existing configuration files retain their staged
contents; their new entries are left in the working tree for review.

`bin/check` has three depths. `bin/check --eval` evaluates every config on
every system and runs the Nix tests, in `tests/lib.nix` and `tests/docs.nix`.
The one thing it builds is this machine's `lib-tests` check, which runs those
tests. It reads the Mac config on Linux and the Linux ones on a Mac, but it
does not test that a config activates on the other OS. Plain `bin/check` does
that evaluation first, then builds the checks of this machine's system, which
is what each CI runner builds.
`bin/check --all-systems` builds the checks of every system and needs a
builder for the other OS.

`bin/check --same` proves that a change builds what was built before. It lists
the derivation of every config at a commit (`HEAD` unless you name another)
and in the working tree, and prints each one as `same` or `changed`. It exits
0 only when all are the same, so use it after a refactor. Add `--why` to see
what differs in each changed derivation:

```shell
bin/check --same             # what does my uncommitted work change?
bin/check --same main --why  # what changed since main, and why?
```

It evaluates both sides at the same time and shows the warnings Nix printed
for each. A commit never changes, so it keeps the commit's side in
`.git/check-same` and the next run only evaluates the working tree. If a
cache entry is broken, the command evaluates the commit again. A cache
write failure prints a warning and the comparison still runs.

For a `nixos-<host>` or `darwin-<host>` check, `--why` compares the system
derivations, since those checks only evaluate the system.

Flakes only see tracked files, so `git add` a new file first. The command
lists the untracked files it found, whatever their type.

`bin/lint` builds the flake check `lint`. A script in `bin/` or
`.github/scripts/` must be shell or xonsh:
[`lib/scriptKind.nix`](lib/scriptKind.nix) reads its first line, and a script
of neither kind stops `bin/lint` and `bin/check --eval` with its name. The
JavaScript of the Herdr mods is only parsed: a syntax error fails the check,
a style choice doesn't. The Nix, shell and Lua files must also be formatted
the way `bin/format` leaves them ([`lib/formatter.nix`](lib/formatter.nix)).

`bin/test` runs the tests for `bin/new`, `bin/setup`, `bin/check`, `bin/update`,
`bin/build`, `bin/rebuild` and CI's planning script, which work in throwaway
folders and touch nothing else, and for the prompt's mise segment
(`home/programs/zsh/prompt-mise.zsh`), with a stand-in mise. It also builds
and tests the packaged scripts. Pass unittest's arguments to narrow the run.
For example, `bin/test -k HomeShellTest` runs only the tests for the helpers
in `home/programs/scripts.nix`. With no arguments it also runs the Herdr
mods' own tests, the `*.test.mjs` files next to their code, even when the Python
tests fail. The command fails if either suite fails. Interrupting it stops
the run without starting another suite.

CI runs in two steps. A quick job lints, runs `bin/test` and the `lib-tests`
check, and reads through every config with `bin/check --list` and every
package built here. Then a build
job builds each system's home configs. A system whose home configs built
before, unchanged, gets no build job, and the quick job's summary says
"Already built". A weekly run builds everything anyway. [`.github/scripts/plan-builds`](.github/scripts/plan-builds)
makes that choice, and you can run it by hand on a saved list; its first lines
say how.

`tests/lib.nix` tests the helpers in `lib/` and `home/lib/` against the
made-up repository in `tests/fixtures/`.
[nix-unit](https://github.com/nix-community/nix-unit) runs its cases, which
the flake gives as `lib.tests`, in the flake check `lib-tests`, so
`bin/check --eval` runs them. A failure names its case and shows how the value
differs, and a case that expects an error checks the error's text. To run them
alone:

```shell
nix build --no-link ".#checks.$(nix config show system).lib-tests"
```

`tests/docs.nix` checks the docs' tables, as cases of the same run. Every
`bin/` script must be in the table above, and both hosts tables must match
`config/hosts.nix`. A failure lists what is wrong.

`bin/lint` checks the docs' links with [lychee](https://lychee.cli.rs). Every
link in README.md, AGENTS.md and ROADMAP.md must point to a file or folder git
tracks, and to a heading that exists. A Mac's disk ignores case, so a link
with the wrong case only fails on Linux, where CI runs.

Start contribution branches from `wip` and target `wip` with every pull
request. With the GitHub CLI, use `gh pr create --base wip`.

Coding agents get their rules from [`AGENTS.md`](AGENTS.md). For Claude Code,
[`.claude/settings.json`](.claude/settings.json) also makes it ask before it
runs `bin/rebuild`, `bin/autoclean`, `bin/update`, `sudo` or `git push`, and
lets it lint, test, check and build without asking.

Agent skills go in `~/.agents/skills`, which Codex and other agents read. Each
program links its own there: hc from herdr-core, orca-cli from orca, crit's
from crit, herd and herd-clean from herd, and the writing, scripting and dependency
upgrade skills from claude. `/herd-clean` runs `herd --clean` on every machine:
it removes merged branches with their worktrees and terminals, and ends agents
whose folder is gone and helpers that were done more than a day ago.
`~/.claude/skills` is a link to that folder, so Claude sees the same skills. On
the Mac, Herdr.app installs `hc` and Home Manager links its skill.
`~/.codex/AGENTS.md` links to [`AGENTS.md`](home/programs/codex/AGENTS.md), the
personal rule on agent credits and session links. `~/.codex/config.toml` links
to [`config.toml`](home/programs/codex/config.toml) in this repo, which turns on
auto-review: a second model answers Codex's approval requests. Its sandbox lets
commands write in the project and use the network, so only steps past that go
to the reviewer. Codex also saves the projects you trust there, so check the
diff for private paths before you commit it.

To stay up to date:

```shell
bin/update --save  # update the flake inputs and commit flake.lock
bin/rebuild        # switch to the new versions
```

To move to a new NixOS release, bump `26.11` in `flake.nix`. Then run
`bin/rebuild os --boot` and reboot, so services don't hang while they restart.

## 🍎 macOS / nix-darwin

macOS hosts are built with [nix-darwin] and behave a little differently from
NixOS:

- **Nix is managed by [Determinate Nix]**, so nix-darwin's own Nix management is
  turned off (`nix.enable = false`) to avoid conflicts — Determinate owns
  flakes, `nix-command`, and garbage collection.
- **Homebrew is driven declaratively** through the
  `dotfiles.modules.homebrew.enable` module, which reconciles casks/formulae via
  `brew bundle` on activation. A switch removes any Homebrew formula the module
  doesn't list, so it lists every one installed on this Mac. Run
  `brew bundle dump --file=-` to compare. nix-darwin does **not** install
  Homebrew itself — install it once, manually, first.
- **Home Manager runs the same modules** as on Linux; Linux/Wayland-only ones
  (GNOME, Hyprland, Vicinae) stay disabled and evaluate cleanly.

### Using the Homebrew module on your own Mac

My Mac is managed by [Workbrew] (MDM), and the Homebrew module is set up for
that. On a normal Mac, change these in
`system/modules/darwin/homebrew/homebrew.nix`:

- **`prefix = "/opt/workbrew";`** — delete this line. nix-darwin then uses the
  normal Homebrew prefix (`/opt/homebrew` on Apple Silicon).
- **The `fpath` line at the bottom** — delete it too. It hides folders that
  Workbrew owns from zsh. Without Workbrew, it only hides Homebrew's own zsh
  completions.
- **`taps`, `brews`, and `casks`** — these are my apps. Swap in your own.

[nix-darwin]: https://github.com/nix-darwin/nix-darwin
[Determinate Nix]: https://docs.determinate.systems/
[Workbrew]: https://www.workbrew.com/

## 📄 License

This repository is licensed under the [WTFNMFPL](LICENSE.txt).

<div align="center">
  <sub>Use your tools well or use better tools.</sub>
</div>
