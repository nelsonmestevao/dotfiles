{
  config,
  pkgs,
  mkSymlink,
  ...
}:
{
  # Runs as a systemd user service under Wayland.
  platforms = [ "linux" ];

  # ── Packages ──────────────────────────────────────────────────────────
  home.packages = with pkgs; [
    playerctl
    pulseaudio
  ];

  # ── Services ──────────────────────────────────────────────────────────
  programs.vicinae = {
    enable = true;
    # Upstream leaves this null and picks a package itself; name ours (see
    # config/overlays.nix) so CI can find it.
    package = pkgs.vicinae;
    systemd = {
      enable = true;
      autoStart = true;
      environment = {
        USE_LAYER_SHELL = 1;
      };
    };
    # The settings are in settings.json, next to this file. vicinae reads
    # them on top of its own, so its settings window still works, and an
    # edit there needs a restart of vicinae, not a rebuild.
    settingOverrides = [ "${config.xdg.configHome}/vicinae/dotfiles.json" ];
  };

  xdg.configFile."vicinae/dotfiles.json" = mkSymlink ./settings.json;

  # ── GNOME Integration ────────────────────────────────────────────────
  # Both only do something where GNOME is on.
  dotfiles.programs.gnome.extensions.vicinae.enable = config.dotfiles.programs.gnome.enable;

  dotfiles.programs.gnome.shortcuts.vicinae = {
    name = "Vicinae";
    command = "vicinae toggle";
    binding = "<Alt>Space";
  };
}
