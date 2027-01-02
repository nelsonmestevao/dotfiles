{
  disableFor,
  enableFor,
  pkgs,
  valueFor,
  ...
}:
{
  dotfiles.profiles.development = true;
  dotfiles.profiles.desktop = enableFor [ "desktop" ];

  # Desktop Environment
  dotfiles.programs.gnome.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.gnome.extensions = {
    accent-directories.enable = true;
    auto-move-windows.enable = true;
    blur-my-shell.enable = true;
    caffeine.enable = true;
    color-picker.enable = true;
    draw-on-gnome.enable = true;
    glocalsend.enable = true;
    just-perfection.enable = true;
    pop-shell.enable = true;
    printers.enable = true;
    smart-home.enable = true;
    space-bar.enable = true;
    top-bar-organizer.enable = true;
    vitals.enable = true;
    wake-on-lan.enable = true;
    wallpaper-slideshow.enable = true;
    wiggly.enable = true;
  };

  dotfiles.programs.hyprland.enable = false;

  # Shells
  dotfiles.programs.nushell.enable = true;
  dotfiles.programs.zsh.showHost = enableFor [ "server" ];

  # Desktop Launchers & App Switchers
  dotfiles.programs.vicinae.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];

  # Terminals
  dotfiles.programs.ghostty.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.wezterm.enable = false;

  # Editors & IDEs
  dotfiles.programs.jetbrains.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.tableplus.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];

  # Programming Languages
  dotfiles.programs.flutter.enable = disableFor [ "server" ];
  dotfiles.programs.golang.enable = true;
  dotfiles.programs.haskell.enable = disableFor [ "darwin" ];
  # Nix's OpenGL libraries for every program, for the ones built with
  # freeglut. Not on the server, nor on thinkpad's other distro.
  dotfiles.programs.haskell.openGL = enableFor [ "desktop" ];
  dotfiles.programs.nodejs.enable = true;
  dotfiles.programs.python.enable = true;
  dotfiles.programs.ruby.enable = true;
  dotfiles.programs.rust.enable = true;

  # Build Tools
  dotfiles.programs.autoconf.enable = true;
  dotfiles.programs.automake.enable = true;
  dotfiles.programs.clang-tools.enable = true;
  dotfiles.programs.gcc.enable = true;
  dotfiles.programs.gnumake.enable = true;
  dotfiles.programs.pkg-config.enable = true;

  # Dev Tools
  dotfiles.programs.ansible.enable = enableFor [ "framework" ];
  dotfiles.programs.bruno.enable = enableFor [ "desktop" ];
  dotfiles.programs.cached-nix-shell.enable = true;
  dotfiles.programs.claude.skills = true;
  dotfiles.programs.cloudflared.enable = true;
  dotfiles.programs.colima.enable = enableFor [ "darwin" ];
  dotfiles.programs.copilot.enable = true;
  dotfiles.programs.cursor.enable = false;
  dotfiles.programs.devcontainer.enable = true;
  dotfiles.programs.git = {
    email = "nelsonmestevao@proton.me";
    emailByDirectory = {
      "~/Code/UMinho/" = "d12733@di.uminho.pt";
      "~/Code/Marmela/" = "nelson@marmelasoft.com";
    };
    diffTools = disableFor [ "server" ];
    # The key that signs commits. A host that isn't named here signs nothing.
    signingKey = valueFor {
      framework = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINt6s4KNjVHcH0qA0CPKWYPyCTPXkbwXFlfljrToN8b6";
      thinkpad = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINt6s4KNjVHcH0qA0CPKWYPyCTPXkbwXFlfljrToN8b6";
      temis = "~/.ssh/id_ed25519.pub";
      macbook = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA3+WLVbxwqoD6EUyAHVmTRwBZql5vqtpUU941Lt0HZu";
    };
    # On the Mac, Bitwarden holds the key. ssh-keygen doesn't read IdentityAgent
    # from the SSH config, so this tells it where Bitwarden's agent is. Setting
    # SSH_AUTH_SOCK in zsh would miss the apps opened from the Dock.
    signingProgram = valueFor {
      macbook = toString (
        pkgs.writeShellScript "bitwarden-ssh-sign" ''
          export SSH_AUTH_SOCK="$HOME/.bitwarden-ssh-agent.sock"
          exec ${pkgs.openssh}/bin/ssh-keygen "$@"
        ''
      );
    };
  };
  dotfiles.programs.git-sim.enable = enableFor [ "framework" ];
  dotfiles.programs.gnupg.enable = disableFor [ "darwin" ];
  dotfiles.programs.herd.enable = enableFor [
    "desktop"
    "server"
  ];
  dotfiles.programs.herdr-core.enable = enableFor [
    "desktop"
    "server"
  ];
  dotfiles.programs.k6.enable = true;
  dotfiles.programs.kamal.enable = true;
  dotfiles.programs.lazysql.enable = true;
  dotfiles.programs.lftp.enable = true;
  dotfiles.programs.mysql.enable = false;
  dotfiles.programs.ngrok.enable = true;
  dotfiles.programs.nix-search-tv.enable = true;
  dotfiles.programs.opencode.enable = false;
  dotfiles.programs.orca.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.podman.enable = false;
  dotfiles.programs.rclone.enable = true;
  dotfiles.programs.restic.enable = true;
  dotfiles.programs.rex.enable = true;
  dotfiles.programs.silicon.enable = true;
  dotfiles.programs.sqlite.enable = true;
  dotfiles.programs.ssh.enable = true;
  dotfiles.programs.stripe-cli.enable = true;
  dotfiles.programs.terminaltexteffects.enable = true;
  dotfiles.programs.terraform.enable = enableFor [ "framework" ];
  dotfiles.programs.watchman.enable = true;
  dotfiles.programs.zellij.enable = false;

  # My Scripts
  dotfiles.programs.hm-diff.enable = true;
  # thinkpad isn't NixOS, so it has no system generations. No role means
  # "NixOS", so the host is named.
  dotfiles.programs.nixos-diff.enable = disableFor [ "thinkpad" ];
  dotfiles.programs.pkgversion.enable = true;
  dotfiles.programs.wake-hades.enable = true;

  # Media & Documents
  dotfiles.programs.exiftool.enable = disableFor [ "server" ];
  dotfiles.programs.ffmpeg.enable = disableFor [ "server" ];
  dotfiles.programs.fop.enable = true;
  dotfiles.programs.imagemagick.enable = disableFor [ "server" ];
  dotfiles.programs.libjxl.enable = disableFor [ "server" ];
  dotfiles.programs.pandoc.enable = disableFor [ "server" ];
  dotfiles.programs.poppler-utils.enable = true;

  # Typesetting
  dotfiles.programs.latex.enable = enableFor [ "framework" ];
  dotfiles.programs.typst.enable = disableFor [ "server" ];

  # Linux Desktop Support
  dotfiles.programs.appimage-run.enable = disableFor [
    "server"
    "darwin"
  ];
  dotfiles.programs.dconf2nix.enable = disableFor [ "server" ];
  dotfiles.programs.fuse.enable = disableFor [
    "server"
    "darwin"
  ];
  dotfiles.programs.gvfs.enable = disableFor [
    "server"
    "darwin"
  ];
  dotfiles.programs.libsecret.enable = disableFor [ "server" ];

  # Desktop Applications
  dotfiles.programs.beeper.enable = enableFor [ "framework" ];
  dotfiles.programs.bitwarden.enable = enableFor [ "desktop" ];
  dotfiles.programs.calibre.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.chrome.enable = enableFor [ "desktop" ];
  dotfiles.programs.digikam.enable = false;
  dotfiles.programs.discord.enable = enableFor [ "desktop" ];
  dotfiles.programs.espanso.enable = false;
  dotfiles.programs.gimp.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.impression.enable = disableFor [
    "server"
    "darwin"
  ];
  dotfiles.programs.inkscape.enable = enableFor [ "desktop" ];
  dotfiles.programs.kdenlive.enable = enableFor [ "framework" ];
  dotfiles.programs.libreoffice.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.localsend.enable = enableFor [ "desktop" ];
  dotfiles.programs.mpv.enable = disableFor [ "server" ];
  dotfiles.programs.obs.enable = enableFor [ "framework" ];
  dotfiles.programs.obsidian.enable = enableFor [ "desktop" ];
  dotfiles.programs.pdfmixtool.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.pinta.enable = false;
  dotfiles.programs.shotcut.enable = false;
  dotfiles.programs.slack.enable = enableFor [ "desktop" ];
  # The Mac gets it from Homebrew: nixpkgs downloads the Mac app from the
  # Internet Archive, which often refuses.
  dotfiles.programs.spotify.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.thunderbird.enable = enableFor [ "desktop" ];
  dotfiles.programs.typora.enable = enableFor [ "desktop" ];
  dotfiles.programs.vivaldi.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
  dotfiles.programs.vlc.enable = false;
  dotfiles.programs.wine.enable = false;
  dotfiles.programs.zeal.enable = false;
  dotfiles.programs.zen.enable = enableFor [ "desktop" ] && disableFor [ "darwin" ];
}
