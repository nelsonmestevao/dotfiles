{
  cfg,
  config,
  lib,
  pkgs,
  mkSymlink,
  user,
  ...
}:
let
  inherit (cfg)
    emailByDirectory
    signingKey
    signingProgram
    diffTools
    ;
  inherit (lib) getExe getExe';
  gitConfigDir = "${config.xdg.configHome}/git";
  nonBlankStr = import ../../../lib/nonBlankStr.nix { inherit lib; };

  shellCommand = script: "sh -c ${lib.escapeShellArg script}";
  diffDrivers = {
    pdf = shellCommand ''${getExe' pkgs.poppler-utils "pdftotext"} -layout -enc UTF-8 "$0" -'';
  }
  // lib.optionalAttrs diffTools {
    # Omit disk metadata that changes between versions of the same image.
    # If chafa can't draw it, keep the metadata and let the diff continue.
    image = shellCommand ''
      ${getExe pkgs.exiftool} -S --ExifToolVersion --Directory --FileName \
        --FileModifyDate --FileAccessDate --FileInodeChangeDate --FilePermissions "$0"
      ${getExe pkgs.chafa} --format symbols --colors none --animate off --size 48x14 "$0" 2>/dev/null || true
    '';
    document = "${getExe pkgs.pandoc} --to gfm";
    doc = getExe' pkgs.catdoc "catdoc";
    xlsx = "${getExe pkgs.xlsx2csv} --all";
    xls = getExe' pkgs.catdoc "xls2csv";
  };
in
{
  # ── Settings ──────────────────────────────────────────────────────────
  options.email = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "alice@example.com";
    description = "Default Git email. Leave it unset to omit user.email from the global config.";
  };

  options.emailByDirectory = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    default = { };
    example."~/Code/Work/" = "alice@example.com";
    description = "Git email by repository directory. End a directory with a slash to match repositories below it.";
  };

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
  options.diffTools = lib.mkEnableOption "readable diffs of pictures, documents and spreadsheets, with the tools they need";

  # ── Git config ────────────────────────────────────────────────────────
  programs.git = {
    enable = true;
    lfs = {
      enable = true;
      # Use the same filter commands git lfs install expects.
      package = null;
    };

    includes = lib.mapAttrsToList (directory: email: {
      condition = "gitdir:${directory}";
      contents.user.email = email;
    }) emailByDirectory;

    signing = {
      # Set the SSH format in settings so Git finds ssh-keygen itself.
      # bin/doctor checks the key when no custom signer is set.
      format = null;
      key = signingKey;
      signByDefault = lib.mkIf (signingKey != null) true;
    };

    # A user can override one key and keep the rest of the section.
    settings = lib.mapAttrsRecursive (_: lib.mkDefault) {
      user = {
        inherit (user) name;
        useConfigOnly = true;
      }
      // lib.optionalAttrs (cfg.email != null) { inherit (cfg) email; };
      gpg = {
        format = "ssh";
        ssh = {
          allowedSignersFile = "${gitConfigDir}/allowed_signers";
        }
        // lib.optionalAttrs (signingProgram != null) {
          program = signingProgram;
        };
      };
      commit = {
        verbose = true;
        template = "${gitConfigDir}/commit-template";
      };
      core = {
        autocrlf = "input";
        editor = "nvim";
        pager = getExe pkgs.delta;
      };
      init.defaultBranch = "main";
      interactive.diffFilter = "${getExe pkgs.delta} --color-only";
      delta = {
        # n and N jump from one file to the next in a long diff.
        navigate = true;
        whitespace-error-style = "22 reverse";
      };
      alias = {
        a = "add";
        b = "branch";
        c = "commit";
        cl = "clone";
        co = "checkout";
        h = "pick";
        l = "pull";
        p = "push";
        ht = "pick";
        rb = "rebase";
        rw = "review";
        st = "status";

        undo = "reset --mixed HEAD~1";
        co-pr = "!sh -c 'git fetch origin pull/$1/head:pr/$1 && git checkout pr/$1' -";
        find = "log --pretty=format:'%C(yellow)%h %Cblue%ad %Creset%s' --decorate --date=short --all -S";
        patch = "!git --no-pager diff";
        standup = "!git log --oneline --graph --all --no-merges --author=$USER --since '9am last week'";

        dft = "-c diff.external=${getExe pkgs.difftastic} diff";
        dshow = "-c diff.external=${getExe pkgs.difftastic} show --ext-diff";
        dlog = "-c diff.external=${getExe pkgs.difftastic} log -p --ext-diff";
      };

      # Run alongside the repo's own hooks. Skip once with
      # git -c hook.betterleaks.enabled=false commit …
      hook.betterleaks = {
        event = "pre-commit";
        command = "${getExe pkgs.betterleaks} git --pre-commit --staged --redact --verbose --no-banner --log-level warn";
      };
      branch.autoSetupRebase = "always";
      log.date = "auto:human";
      diff = {
        algorithm = "histogram";
        renames = "copies";
        mnemonicPrefix = true;
      }
      // lib.mapAttrs (_: textconv: {
        inherit textconv;
        cacheTextconv = true;
      }) diffDrivers;
      merge = {
        log = true;
        conflictStyle = "zdiff3";
      };
      fetch.prune = true;
      push = {
        default = "simple";
        autoSetupRemote = true;
      };
      pull.rebase = true;
      color.ui = true;
      url = {
        "git@github.com:nelsonmestevao/".insteadOf = "gh:";
        "git@github.com:".insteadOf = "ghx:";
        "git@gitlab.com:nelsonmestevao/".insteadOf = "gl:";
        "git@gitlab.com:".insteadOf = "glx:";
        "git@bitbucket.org:".insteadOf = "https://bitbucket.org/";
      };
    };
  };

  home.packages =
    with pkgs;
    [
      betterleaks
      delta
      difftastic
      gh
      git-lfs
      git-who
      lazygit
    ]
    # Keep the optional diff tools available at the command line too.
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
    "git/allowed_signers" = mkSymlink ./allowed_signers;
    "git/commit-template" = mkSymlink ./commit-template;
    "git/ignore" = mkSymlink ./ignore;
    "git/attributes" = mkSymlink ./attributes;
  };
}
