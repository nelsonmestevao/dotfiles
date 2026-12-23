_: {
  dconf.settings = {
    "org/gnome/shell/extensions/blur-my-shell" = {
      # The version the extension itself is at. With an older number it migrates
      # old settings again at every login and overwrites the pipelines below.
      settings-version = 10;
    };

    "org/gnome/shell/extensions/blur-my-shell/applications" = {
      blur = true;
      # The panel's pipeline, so Ghostty gets the same frosted look as the top
      # bar. Its Night background is picked from screenshots to match the bar:
      # the panel's own tint, #1e1e21, comes out too light in Ghostty.
      pipeline = "pipeline_migrated_dynamic_blur";
      whitelist = [ "com.mitchellh.ghostty" ];
    };

    # Static blur clones the wallpaper at the wrong size on mixed-resolution
    # multi-monitor setups, leaving part of the panel without a background.
    "org/gnome/shell/extensions/blur-my-shell/panel" = {
      static-blur = false;
      pipeline = "pipeline_migrated_dynamic_blur";
    };
  };
}
