{ lib, ... }:
let
  inherit (lib.hm.gvariant) mkDictionaryEntry mkVariant;

  # A dconf dictionary, and one whose values can each be of another type.
  dict = lib.mapAttrsToList (
    name: value:
    mkDictionaryEntry [
      name
      value
    ]
  );
  variants = attrs: dict (lib.mapAttrs (_: mkVariant) attrs);

  # A pipeline that only blurs, as the extension keeps it.
  blur =
    {
      name,
      id,
      radius,
      brightness,
    }:
    variants {
      inherit name;
      effects = [
        (mkVariant (variants {
          type = "dual_kawase_blur";
          inherit id;
          params = variants {
            unscaled_radius = radius;
            inherit brightness;
          };
        }))
      ];
    };
in
{
  dconf.settings = {
    "org/gnome/shell/extensions/blur-my-shell" = {
      # The version the extension itself is at. With an older number it migrates
      # old settings again at every login and overwrites the pipelines below.
      settings-version = 10;

      # Every pipeline there is: this key replaces the extension's own list.
      # It needs pipeline_default, and uses it for whatever names no other. The
      # second one has the name the extension gave it on framework, where the
      # app folders and the window list use it too.
      pipelines = dict {
        pipeline_default = blur {
          name = "Default";
          id = "effect_000000000000";
          radius = 30;
          brightness = 0.6;
        };
        pipeline_migrated_dynamic_blur = blur {
          name = "Frosted";
          id = "effect_migrated_dynamic_blur";
          radius = 60;
          brightness = 0.6;
        };
      };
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
