{
  config,
  lib,
  pkgs,
  mkSymlink,
  username,
  ...
}:
let
  inherit (config.dotfiles.programs.git) signingKey signingProgram diffTools;
  nonBlankStr = import ../../../lib/nonBlankStr.nix { inherit lib; };

  # The user's identity is profiles/<username>.ini, included when it exists.
  profile = "profiles/${username}.ini";

  include = file: { path = "${config.xdg.configHome}/git/${file}"; };
in
{
  # ── Settings ──────────────────────────────────────────────────────────
  # Keys differ per machine, so a user file picks one with `valueFor`.
  options.signingKey = lib.mkOption {
    type = lib.types.nullOr nonBlankStr;
    default = null;
    example = "~/.ssh/id_ed25519.pub";
    description = ''
      The SSH key that signs commits and tags: the public key, or the path of
      its file. Leave it out and nothing is signed.
    '';
  };

  options.signingProgram = lib.mkOption {
    type = lib.types.nullOr nonBlankStr;
    default = null;
    example = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
    description = ''
      The program that signs with the key, when it isn't ssh-keygen (1Password
      on a Mac).
    '';
  };

  # Off by default: the tools come to about 640 MB. A user file turns it on
  # for the hosts that should have them.
  options.diffTools = lib.mkEnableOption "readable diffs of pictures, documents and spreadsheets, with the tools they need (see diff-tools.ini)";

  # ── Packages ──────────────────────────────────────────────────────────
  programs.git = {
    enable = true;
    lfs.enable = true;

    includes = [
      (include "common.ini")
    ]
    ++ lib.optional diffTools (include "diff-tools.ini")
    ++ lib.optional (builtins.pathExists (./. + "/${profile}")) (include profile);

    signing = {
      # common.ini sets the SSH format. Let Git find ssh-keygen so
      # bin/doctor checks the key unless we name a custom signer.
      format = null;
      key = signingKey;
      signByDefault = lib.mkIf (signingKey != null) true;
    };
    settings.gpg.ssh.program = lib.mkIf (signingProgram != null) signingProgram;
  };

  home.packages =
    with pkgs;
    [
      betterleaks
      delta
      difftastic
      gh
      git-who
      lazygit
    ]
    # What the drivers in diff-tools.ini run.
    ++ lib.optionals diffTools [
      catdoc
      chafa
      exiftool
      pandoc
      xlsx2csv
    ];

  # betterleaks ships its own zsh completion, so nothing is set up for it here.
  home.shellAliases = {
    lg = "lazygit";

    # To the top folder of the repo.
    "g-" = ''cd -- "$(git rev-parse --show-toplevel || echo .)"'';
    # Back to the worktree picked from a list.
    wt = ''dir=$(git worktree-select) && [ -n "$dir" ] && cd "$dir"'';

    grw = "git-review";
    ght = "git-pick";

    # Rebase on the newest main or develop. git_main_branch and
    # git_develop_branch come from oh-my-zsh's git plugin.
    grbma = ''git fetch --prune origin && git rebase "origin/$(git_main_branch)"'';
    grbfma = ''git fetch --prune fork && git rebase "fork/$(git_main_branch)"'';
    grbdv = ''git fetch --prune origin && git rebase "origin/$(git_develop_branch)"'';

    # The TODO lines that I wrote.
    todo = ''git grep -l TODO | xargs -n1 git blame -f -n -w | grep "$(git config user.name)" | grep TODO | sed "s/.\{9\}//" | sed "s/(.*)[[:space:]]*//"'';
  };

  xdg.configFile = {
    # Home Manager writes git/config. The files it includes stay editable.
    "git/common.ini" = mkSymlink ./common.ini;
    # Included only where `diffTools` is on.
    "git/diff-tools.ini" = mkSymlink ./diff-tools.ini;
    "git/allowed_signers" = mkSymlink ./allowed_signers;
    "git/commit-template" = mkSymlink ./commit-template;
    "git/ignore" = mkSymlink ./ignore;
    "git/attributes" = mkSymlink ./attributes;
    # The whole folder, so a profile may include another and a new one needs
    # no rebuild. `force` lets the link replace the folder of per-file links
    # that earlier generations made.
    "git/profiles" = mkSymlink ./profiles // {
      force = true;
    };
  };
}
