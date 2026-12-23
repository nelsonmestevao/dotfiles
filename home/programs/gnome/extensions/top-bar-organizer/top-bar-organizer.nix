{ pkgs, ... }:
{
  package = pkgs.callPackage ./package.nix { };

  dconf.settings."org/gnome/shell/extensions/top-bar-organizer" = {
    left-box-order = [
      "activities"
      "Space Bar"
    ];
    center-box-order = [ "dateMenu" ];
    right-box-order = [
      "freonMenu"
      "screenSharing"
      "system-monitor@gnome-shell-extensions.gcampax.github.com"
      "dwellClick"
      "vitalsMenu"
      "a11y"
      "color-picker@tuberry"
      "screenRecording"
      "wol@mnorlin.se"
      "keyboard"
      "pop-shell"
      "quickSettings"
    ];
  };
}
