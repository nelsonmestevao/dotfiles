{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (config.dotfiles.programs.gnome) shortcuts;

  # Where dconf keeps the shortcut called `name`.
  shortcutPath = name: "org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/${name}";

  # The photos from Unsplash, at full size. The bare images.unsplash.com
  # link with no query serves the whole photo, but its CDN encodes it again
  # now and then, so the bytes and these hashes can change while the picture
  # stays the same.
  # Desktop: https://unsplash.com/photos/3zVJxLelo_M by Christoph Richter.
  desktop = pkgs.fetchurl {
    name = "desktop.jpg";
    url = "https://images.unsplash.com/photo-1533759233673-2d30c9bc1e93";
    hash = "sha256-+NzNOkXiP7W6zMCagmx+uAS1wqcT0fg7Pk0iLMAZ7pk=";
  };
  # Lock screen: https://unsplash.com/photos/v6V-hfxjboI by Xuan Nguyen.
  lockscreen = pkgs.fetchurl {
    name = "lockscreen.jpg";
    url = "https://images.unsplash.com/photo-1530027644375-9c83053d392e";
    hash = "sha256-EnSKQQa/FBRzfzmHS+/A+hAnFT57QqY4E1v5fw1nnyU=";
  };
in
with lib.hm.gvariant;
{
  platforms = [ "linux" ];

  # These two are not settings. Each enabled extension adds itself to them
  # (see mkGnomeExtensionModule), and this module reads them below. User
  # files leave them alone, hence `internal`.
  options.enabledExtensions = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    internal = true;
    description = "UUIDs of the enabled GNOME extensions.";
  };

  options.extensionSchemaDirs = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    internal = true;
    description = "GSettings schema folders of the enabled GNOME extensions.";
  };

  # Keyboard shortcuts that run a command. A program adds its own by name,
  # like dotfiles.programs.gnome.shortcuts.terminal in ghostty.nix, and this
  # module writes them all to dconf below.
  options.shortcuts = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = lib.genAttrs [ "name" "command" "binding" ] (_: lib.mkOption { type = lib.types.str; });
      }
    );
    default = { };
    example.terminal = {
      name = "Terminal";
      command = "ghostty";
      binding = "<Super>Return";
    };
    description = "Keyboard shortcuts that run a command, by name.";
  };

  home.packages = with pkgs; [
    wmctrl
    gnome-tweaks
    wl-clipboard
    adwaita-icon-theme
  ];

  # dconf write /org/gnome/desktop/input-sources/xkb-options "['caps:ctrl_modifier']"
  # gsettings get org.gnome.desktop.interface color-scheme
  # gsettings set org.gnome.desktop.background picture-uri-dark file:///home/nelson/Pictures/desktop.jpg
  # gsettings set org.gnome.desktop.background picture-uri file:///home/nelson/Pictures/login.jpg

  home.sessionVariables = {
    GSETTINGS_SCHEMA_DIR = builtins.concatStringsSep ":" config.dotfiles.programs.gnome.extensionSchemaDirs;
  };

  dconf.settings = {
    "org/gnome/shell" = {
      disable-user-extensions = false;
      enabled-extensions = config.dotfiles.programs.gnome.enabledExtensions;
      favorite-apps = [ ];
    };

    "org/gnome/settings-daemon/plugins/color" = {
      night-light-enabled = true;
      night-light-schedule-automatic = true;
      night-light-temperature = mkUint32 2700;
    };

    "org/gnome/settings-daemon/plugins/media-keys" = {
      control-center = [ "<Super>i" ];
      home = [ "<Super>e" ];
      screensaver = [ "<Super>Escape" ];
      custom-keybindings = map (name: "/${shortcutPath name}/") (lib.attrNames shortcuts);
    };

    "org/gnome/settings-daemon/plugins/power" = {
      power-button-action = "interactive";
    };

    "org/gnome/mutter" = {
      dynamic-workspaces = false;
      workspaces-only-on-primary = true;
      center-new-windows = true;
    };

    "org/gnome/desktop/interface" = {
      clock-format = "24h";
      clock-show-seconds = false;
      clock-show-weekday = true;
      color-scheme = "prefer-dark";
      enable-hot-corners = false;
      gtk-enable-primary-paste = false;
      gtk-key-theme = "Default";
      gtk-theme = "Adwaita";
      icon-theme = "Adwaita";
      cursor-theme = "Adwaita";
      show-battery-percentage = true;
      toolkit-accessibility = false;
    };

    "org/gnome/desktop/media-handling" = {
      autorun-never = false;
    };

    "org/gnome/desktop/wm/preferences" = {
      button-layout = "close,minimize,maximize:appmenu";
      num-workspaces = 10;
      focus-mode = "sloppy";
    };

    "org/gnome/shell/keybindings" = {
      toggle-overview = [ ];
      toggle-application-view = [ "<Super>a" ];
      toggle-message-tray = [ "<Super>m" ];
      toggle-quick-settings = [ "<Super>s" ];
      show-screen-ui = [ "Print" ];
      show-screen-recording-ui = [ "<Control>Print" ];
      screenshot = [ "<Super>Print" ];
      screenshot-window = [ "<Alt>Print" ];
    }
    # Super+1 to Super+0 switch workspaces (see below), so the shortcuts
    # that open the dock's apps with the same keys are turned off.
    // lib.genAttrs (map (n: "switch-to-application-${toString n}") (lib.range 1 10)) (_: [ ]);

    "org/gnome/desktop/wm/keybindings" = {
      switch-input-source = [ "<Super>Space" ];
      switch-input-source-backward = [ "<Shift><Super>Space" ];
      close = [ "<Super>q" ];
      move-to-monitor-down = [ ];
      move-to-monitor-left = [ ];
      move-to-monitor-right = [ ];
      move-to-monitor-up = [ ];
      move-to-workspace-down = [ ];
      move-to-workspace-up = [ ];
      switch-to-workspace-down = [ ];
      switch-to-workspace-left = [ ];
      switch-to-workspace-right = [ ];
      switch-to-workspace-up = [ ];
      activate-window-menu = [ ];
      panel-main-menu = [ ];
      panel-run-dialog = [ ];
      raise = [ ];
      raise-or-lower = [ ];
      lower = [ ];
      maximize = [ ];
      maximize-horizontally = [ ];
      maximize-vertically = [ ];
      minimize = [ ];
      set-spew-mark = [ ];
      show-desktop = [ ];
      switch-windows = [ ];
      switch-windows-backward = [ ];
      move-to-workspace-1 = [ "<Super><Shift>1" ];
      move-to-workspace-2 = [ "<Super><Shift>2" ];
      move-to-workspace-3 = [ "<Super><Shift>3" ];
      move-to-workspace-4 = [ "<Super><Shift>4" ];
      move-to-workspace-5 = [ "<Super><Shift>5" ];
      move-to-workspace-6 = [ "<Super><Shift>6" ];
      move-to-workspace-7 = [ "<Super><Shift>7" ];
      move-to-workspace-8 = [ "<Super><Shift>8" ];
      move-to-workspace-9 = [ "<Super><Shift>9" ];
      move-to-workspace-10 = [ "<Super><Shift>0" ];
      switch-to-workspace-1 = [ "<Super>1" ];
      switch-to-workspace-2 = [ "<Super>2" ];
      switch-to-workspace-3 = [ "<Super>3" ];
      switch-to-workspace-4 = [ "<Super>4" ];
      switch-to-workspace-5 = [ "<Super>5" ];
      switch-to-workspace-6 = [ "<Super>6" ];
      switch-to-workspace-7 = [ "<Super>7" ];
      switch-to-workspace-8 = [ "<Super>8" ];
      switch-to-workspace-9 = [ "<Super>9" ];
      switch-to-workspace-10 = [ "<Super>0" ];
      switch-to-workspace-11 = [ ];
      switch-to-workspace-12 = [ ];
      toggle-above = [ ];
      toggle-fullscreen = [ ];
      toggle-on-all-workspaces = [ ];
      toggle-maximized = [ "<Super>f" ];
      unmaximize = [ ];
    };

    "org/gnome/mutter/wayland/keybindings" = {
      restore-shortcuts = [ ];
      switch-to-session-1 = [ "<Primary><Alt>F1" ];
      switch-to-session-2 = [ "<Primary><Alt>F2" ];
      switch-to-session-3 = [ "<Primary><Alt>F3" ];
      switch-to-session-4 = [ "<Primary><Alt>F4" ];
      switch-to-session-5 = [ "<Primary><Alt>F5" ];
      switch-to-session-6 = [ "<Primary><Alt>F6" ];
      switch-to-session-7 = [ "<Primary><Alt>F7" ];
      switch-to-session-8 = [ "<Primary><Alt>F8" ];
      switch-to-session-9 = [ "<Primary><Alt>F9" ];
      switch-to-session-10 = [ "<Primary><Alt>F10" ];
      switch-to-session-11 = [ "<Primary><Alt>F11" ];
      switch-to-session-12 = [ "<Primary><Alt>F12" ];
    };

    "org/gnome/desktop/screensaver" = {
      picture-uri = "file://${lockscreen}";
      picture-uri-dark = "file://${lockscreen}";
    };

    "org/gnome/desktop/background" = {
      picture-uri = "file://${desktop}";
      picture-uri-dark = "file://${desktop}";
    };

    "org/gnome/desktop/input-sources" = {
      sources = [
        (mkTuple [
          "xkb"
          "pt"
        ])
        (mkTuple [
          "xkb"
          "us"
        ])
      ];
      xkb-options = [ "caps:ctrl_modifier" ];
    };

    "org/gnome/desktop/peripherals/mouse" = {
      accel-profile = "default";
      natural-scroll = false;
    };

    "org/gnome/desktop/peripherals/touchpad" = {
      send-events = "enabled";
      natural-scroll = true;
      tap-to-click = true;
      two-finger-scrolling-enabled = true;
      disable-while-typing = true;
    };
  }
  # One dconf entry for each shortcut, with its name, command and binding.
  // lib.mapAttrs' (name: shortcut: lib.nameValuePair (shortcutPath name) shortcut) shortcuts;
}
